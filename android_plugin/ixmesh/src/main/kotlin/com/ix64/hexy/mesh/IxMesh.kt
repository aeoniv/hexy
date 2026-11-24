package com.ix64.hexy.mesh

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import com.google.android.gms.nearby.Nearby
import com.google.android.gms.nearby.connection.*
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.concurrent.ConcurrentHashMap

/**
 * THE VERSION THIS AAR ANSWERS TO. Bump the number with ANY change to the seam
 * this plugin presents to GDScript — a new @UsedByGodot method, a changed
 * signature, a new or renamed signal — and bump the matching `NEEDS` in every
 * GDScript seam that binds it (`scripts/seam.gd` lists them).
 *
 * WHY IT EXISTS. The AARs are gitignored build output staged by
 * `./gradlew exportAllAars`. A forgotten stage ships an OLD plugin under a NEW
 * script, and the failure is silent: the call lands on a method that is not
 * there, or worse, on one that still is and means something else. The handshake
 * turns that into one loud line at attach and a degrade to the mock.
 *
 * `./gradlew exportAllAars` copies this string into addons/ixmesh/bin/VERSION,
 * which IS tracked — so what was staged is readable in a diff.
 */
const val PLUGIN_VERSION = "ixmesh/13"

/**
 * Mesh backend for MeshPeer (scripts/logic/mesh/mesh_peer.gd) over Google
 * Nearby Connections, P2P_CLUSTER: every phone both advertises and discovers,
 * so a room of phones forms a cluster with no host, Bluetooth and the Wi-Fi
 * radio directly between phones. Events are JSON strings, never frames.
 *
 * ixmesh/2 (build-order step B6):
 *  - it never asks the OS for a permission. The one requester is the app's
 *    Allow all tap (scripts/integration/actions.gd). start() with the grant
 *    missing waits ("waiting"), and Nearby starts by itself on the grant's
 *    result or on the resume after the dialog: the mesh starts with the app.
 *  - Android 10 and 11: Nearby rides on precise location there, as in the
 *    original (requiredPermissions). ACCESS_FINE_LOCATION is declared with
 *    maxSdkVersion 30, so a phone on Android 12 or newer never holds it; it is
 *    for linking only: no place is read from it (coarse place keeps its own
 *    path, ixloc).
 *
 * ixmesh/3 (b6w): needs(), the permissions Nearby needs on THIS phone, so the
 * one requester (Allow all) asks exactly those and a tile never reads
 * "denied" for one this Android version has no dialog for.
 *  - the endpoint name is the one GDScript hands in (hexy- and the first 8 of
 *    the Hexy's id, the SHA-256 of its key); no device id is read.
 *  - no distance word: peer_proximity is gone (D2). bandwidth_changed stays,
 *    a fact about the link's speed for the step that sends songs.
 *  - mesh_state(state, why): "on", "waiting", "off" or "absent", and why.
 *
 * ixmesh/8 (gd6, build 768): every disconnect restarts the radios and relinks the
 * known Hexy (the relink section, "mesh_relink_ms=").
 * ixmesh/9 (gd6, build 770): the plain options of the original (ix64-hexy):
 * setStrategy(P2P_CLUSTER) only (ixmesh/8's hidden medium lists were refused by
 * Play services). The seam is unchanged.
 * ixmesh/10 (b186, standing rule: phones link directly, never through a shared router):
 * on b185 both phones ran on ENCRYPTED_WIFI_LAN. Nearby's public options name no medium
 * list, so the one public way to keep the router out is LOW POWER on advertising,
 * discovery and every connection: Bluetooth and BLE only, no bandwidth upgrade at all,
 * so never WIFI_LAN. One "mesh_medium" line per connection says so.
 */
class IxMesh(godot: Godot) : GodotPlugin(godot) {
	private val failedSignals = ConcurrentHashMap.newKeySet<String>()

	/** Nearby can deliver a callback while Godot is registering or leaving. */
	private fun safeEmit(name: String, vararg args: Any) {
		try {
			emitSignal(name, *args)
		} catch (e: IllegalArgumentException) {
			if (failedSignals.add(name)) Log.w(TAG, "signal $name is not registered", e)
		}
	}

	private val serviceId = "ix64.hexy.mesh"
	private val strategy = Strategy.P2P_CLUSTER
	private var client: ConnectionsClient? = null
	private var myName = "hexy"
	/**
	 * ENDPOINT ID -> NAME, AND WHY IT IS CONCURRENT.
	 *
	 * This map is WRITTEN on Nearby's own callback thread ([connectionCallback])
	 * and READ, whole, on Godot's thread — [broadcast] iterates its keys every
	 * time an event goes out, [connected_peers] joins them for the panel, and
	 * [start] walks it to re-announce. A plain HashMap resized under an iterator
	 * does not throw politely across that boundary; it corrupts, spins, or hands
	 * back a peer that disconnected, and it does it on the phone with the most
	 * peers in the room, which is the one demo you cannot repeat. Every map in
	 * this class that Nearby writes to is concurrent for the same reason.
	 */
	private val peers = ConcurrentHashMap<String, String>() // endpointId -> name
	/**
	 * ENDPOINT ID -> THE LINK'S TOKEN (fix round 1): Nearby's authentication
	 * token for that connection, the same bytes on both phones of one link and
	 * different on every other link. GDScript's hello signs it, so a phone
	 * proves it is the one on THIS link (MeshFabric); a relay cannot.
	 */
	private val tokens = ConcurrentHashMap<String, String>()
	/** Which start the success and failure callbacks belong to. */
	@Volatile private var startGeneration = 0
	/**
	 * (gd6, build 756) When this start asked Nearby to discover, and when each
	 * endpoint was found, on [android.os.SystemClock.elapsedRealtime]: the
	 * radio's own wait is logged plainly (`mesh_discovery_ms`, `mesh_connect_ms`)
	 * rather than read as the app being slow. The options already match the
	 * original (P2P_CLUSTER, low power off, both started together, no restart
	 * loop), so what is left of that wait is the OS's.
	 */
	@Volatile private var discoverySinceMs = 0L
	private val foundAtMs = java.util.concurrent.ConcurrentHashMap<String, Long>()
	@Volatile private var advertisingUp = false
	@Volatile private var discoveryUp = false
	private var pendingStart = false
	private var running = false
	/**
	 * WAS THE MESH UP WHEN WE WENT AWAY, so a resume can put it back. Same shape,
	 * and the same reason, as ixloc's location half: `running` says the radios
	 * are advertising NOW, this says somebody still wants them to be.
	 */
	private var resumeMesh = false
	/**
	 * (B13 slice 2) THE KEEP SERVICE HOLDS THE RADIOS. While Hexy's keep service
	 * runs (the shell sets this at a run's first beat and clears it when the run
	 * stops) the pause teardown is never armed and an armed one is cancelled.
	 * Off, the pause behaves exactly as before. [paused]: the activity is away
	 * now, so a release while away arms the grace as a pause would have.
	 */
	@Volatile private var keepRadios = false
	@Volatile private var paused = false
	/**
	 * (cu1) THE KEEP INBOX. While the keep service holds the radios and the
	 * activity is away, the engine's loop is stopped and a signal would wait
	 * unordered in its queue: a received payload is kept here instead, with its
	 * instant on the boot clock, and handed over on return by
	 * [keep_inbox_drain]. Bounded at INBOX_CAP; the oldest is dropped.
	 */
	private val inbox = ArrayDeque<org.json.JSONObject>()

	companion object {
		private const val TAG = "IxMesh"
		/** How long the app must be truly away before the radios go down. A
		 * dialog or a fold blink is milliseconds; a pocket is minutes. */
		private const val PAUSE_GRACE_MS = 60_000L
		/** (cu1) The keep inbox's bound, in payloads. */
		private const val INBOX_CAP = 2_000
		/** (ixmesh/7) The radio heartbeat's period and its payload. */
		private const val ALIVE_MS = 2_000L
		private const val ALIVE_TEXT = "{\"alive\":1}"
		/** (ixmesh/8) How often the relink watch looks, while a known Hexy is missing. */
		private const val RELINK_TICK_MS = 1_000L
		/** (ixmesh/8) The first re-restart of the radios while a known Hexy is still missing; doubles up to RELINK_RESTART_MAX_MS. */
		private const val RELINK_RESTART_MS = 6_000L
		private const val RELINK_RESTART_MAX_MS = 30_000L
		/** (ixmesh/8) A known Hexy found but not asked for by the lower name within this: this side asks too. */
		private const val ASK_ANYWAY_MS = 3_000L
		/** (ixmesh/8) A known Hexy missing this long is not chased any more (a new sighting still links). */
		private const val RELINK_GIVE_UP_MS = 600_000L
	}

	/**
	 * THE OPTIONS (ixmesh/9, owner 2026-11-05: Hexy runs offline, the phones are tested with
	 * Wi-Fi off): the plain options of the original (ix64-hexy), setStrategy(P2P_CLUSTER) only,
	 * for advertising and discovery; a connection with Nearby's default options. ixmesh/8 set
	 * Nearby's unexported medium lists, and Play services refused them on both phones (build 770).
	 */
	/*
	 * (ixmesh/12, owner: "a WMN with Wi-Fi and no internet", no third-party device) the link may
	 * leave the access point and move to the phones' own Wi-Fi (hotspot or Direct, phone to phone):
	 * DISRUPTIVE, low power off. A link Nearby puts on the router (WIFI_LAN) is refused: see
	 * guardMedium(). ixmesh/10-11 kept every link on Bluetooth/BLE (too slow: 40-100 s queues).
	 */
	private fun advertisingOptions(): AdvertisingOptions = AdvertisingOptions.Builder().setStrategy(strategy).setLowPower(LOW_POWER).build()

	private fun discoveryOptions(): DiscoveryOptions = DiscoveryOptions.Builder().setStrategy(strategy).setLowPower(LOW_POWER).build()

	private fun connectionOptions(): ConnectionOptions = ConnectionOptions.Builder().setLowPower(LOW_POWER).build()

	/*
	 * (ixmesh/13, owner: the phones' own Wi-Fi, no router, no slow BLE mesh) Nearby only finds and
	 * authenticates a Hexy (BLE, low power, no upgrade: never the router) and stays the backup
	 * link; the traffic goes over a Wi-Fi Direct group between the phones (P2pLink).
	 */
	private var p2p: P2pLink? = null

	private fun p2pStart() {
		val ctx = activity?.applicationContext ?: return
		if (p2p != null) return
		p2p = P2pLink(ctx, TAG,
			endpointOf = { name -> peers.entries.firstOrNull { it.value == name }?.key },
			onFrame = { ep, text -> deliverText(ep, text) },
			onUp = { ep, iface -> Log.i(TAG, "mesh_medium endpoint=$ep medium=WIFI_DIRECT iface=$iface") },
			onDown = { ep -> Log.i(TAG, "mesh_medium endpoint=$ep medium=BLE (the direct link is down; Nearby carries it)") })
	}

	/** The smaller name owns the group: it makes it and tells the other phone how to join. */
	private fun p2pOffer(endpointId: String, name: String) {
		val link = p2p ?: return
		if (myName >= name) return
		link.ensureGroup(myName) {
			val ctl = org.json.JSONObject().put("p2p", org.json.JSONObject().put("ssid", link.ssid).put("pass", link.pass)).toString()
			client?.sendPayload(endpointId, Payload.fromBytes(ctl.toByteArray(Charsets.UTF_8)))
			Log.i(TAG, "p2p: offered ${link.ssid} to $endpointId")
		}
	}

	/** A mesh text from a link (Nearby bytes or the direct socket): to GDScript. */
	private fun deliverText(endpointId: String, text: String) {
		if (text == ALIVE_TEXT) {
			if (!paused) safeEmit("peer_alive", endpointId)
			return
		}
		safeEmit("event_received", endpointId, text)
	}

	/** One text to a Hexy: the direct Wi-Fi socket when it is up, else Nearby. */
	private fun sendTo(endpointId: String, json: String, payload: Payload) {
		if (p2p?.send(endpointId, json) == true) return
		client?.sendPayload(endpointId, payload)
	}

	/** (ixmesh/10) Bluetooth and BLE only: no upgrade, so never the router's WIFI_LAN. */
	private val LOW_POWER = true

	/**
	 * (ixmesh/12) THE ROUTER GUARD. Nearby 19.x does not publish a link's medium (BandwidthInfo
	 * holds the quality only), so the medium is read from what this phone's Wi-Fi is doing when a
	 * link turns fast: still joined to an access point (not a DIRECT- group) means the fast link
	 * rides the router (WIFI_LAN); otherwise it is the phones' own Wi-Fi (hotspot / Direct).
	 * A slow link is Bluetooth / BLE. A WIFI_LAN link is cut and asked for again, disruptive.
	 */
	private fun apJoined(): Boolean {
		return try {
			val wm = activity?.applicationContext?.getSystemService(android.content.Context.WIFI_SERVICE) as? android.net.wifi.WifiManager ?: return false
			@Suppress("DEPRECATION") val info = wm.connectionInfo ?: return false
			@Suppress("DEPRECATION") val ssid = (info.ssid ?: "").trim('"')
			info.networkId != -1 && !ssid.startsWith("DIRECT-")
		} catch (t: Throwable) { false }
	}

	private fun guardMedium(endpointId: String, quality: Int) {
		val fast = quality == BandwidthInfo.Quality.HIGH || quality == BandwidthInfo.Quality.MEDIUM
		if (!fast) {
			Log.i(TAG, "mesh_medium endpoint=$endpointId medium=BLE quality=${qualityName(quality)}")
			return
		}
		if (apJoined()) {
			Log.w(TAG, "mesh_medium endpoint=$endpointId REJECTED wifi_lan quality=${qualityName(quality)} (the phone is on a router)")
			val name: String? = peers[endpointId] ?: foundNames[endpointId]
			// (ixmesh/12) never on the router: this Hexy is linked again on BLE only while the
			// phones share a router (off the router, the next link may take hotspot / Direct)
			client?.disconnectFromEndpoint(endpointId)
			if (name != null) {
				lostAtMs[name] = now()
				armRelinkWatch()
			}
			return
		}
		Log.i(TAG, "mesh_medium endpoint=$endpointId medium=WIFI_P2P quality=${qualityName(quality)} (hotspot or Direct)")
	}

	override fun getPluginName() = "IxMesh"

	/**
	 * THE HANDSHAKE. Asked once by the GDScript seam at attach, compared with
	 * its own `NEEDS`, and a mismatch degrades that seam to its mock rather
	 * than letting a stale AAR answer new questions. See [PLUGIN_VERSION].
	 */
	@UsedByGodot
	fun plugin_version(): String = PLUGIN_VERSION

	override fun getPluginSignals() = setOf(
		SignalInfo("peer_found", String::class.java, String::class.java),
		SignalInfo("peer_lost", String::class.java),
		SignalInfo("event_received", String::class.java, String::class.java),
		// (ixmesh/7) a linked endpoint's own radio heartbeat: it is there
		SignalInfo("peer_alive", String::class.java),
		// The mesh's state and why: "on", "waiting", "off", "absent" (B6).
		SignalInfo("mesh_state", String::class.java, String::class.java),
		// The raw bandwidth class, unmapped: a fact about the link's speed for
		// the Wi-Fi-upgrade probe, never a distance (D2).
		SignalInfo("bandwidth_changed", String::class.java, String::class.java),
		// endpoint, direction ("sent"/"received"), bytes, seconds.
		// javaObjectType, NOT ::class.java: a primitive double in a SignalInfo
		// makes emitSignal fail silently and the signal never arrives.
		SignalInfo(
			"probe_done", String::class.java, String::class.java,
			Double::class.javaObjectType, Double::class.javaObjectType
		),
	)

	/**
	 * WHAT NEARBY GIVES, AND WHAT HEXY TAKES OF IT (B6, D2). There is no RSSI in
	 * this API and no distance: the one link fact that varies is the bandwidth
	 * class in [onBandwidthChanged]. The original spent it on a distance word
	 * ("room" / "far"); that is gone. It is passed on as what it is, the link's
	 * speed, for the step that sends songs over the Wi-Fi radio.
	 */
	/** The quality constant's own name, for the log and for `bandwidth_changed`. */
	private fun qualityName(quality: Int): String = when (quality) {
		BandwidthInfo.Quality.HIGH -> "HIGH"
		BandwidthInfo.Quality.MEDIUM -> "MEDIUM"
		BandwidthInfo.Quality.LOW -> "LOW"
		else -> "UNKNOWN"
	}

	/**
	 * Last bandwidth quality name per endpoint, kept for two reasons: a repeat
	 * callback is not a transition, and [start] re-announces it. An emit before
	 * GDScript connected is destroyed, not delayed — the same trap ixloc paid
	 * for with the heading.
	 */
	private val bandwidth = ConcurrentHashMap<String, String>()

	private fun emitBandwidth(endpointId: String, name: String) {
		if (bandwidth[endpointId] == name) return
		bandwidth[endpointId] = name
		Log.i(TAG, "bandwidth_changed $endpointId $name at ${System.currentTimeMillis()}")
		safeEmit("bandwidth_changed", endpointId, name)
	}

	/** The last state said (a relink restart does not say "on" again). */
	@Volatile private var lastState = ""

	/** The mesh's state, said once per change. */
	private fun emitState(state: String, why: String) {
		lastState = state
		Log.i(TAG, "mesh_state $state $why")
		safeEmit("mesh_state", state, why)
	}

	/**
	 * WHAT NEARBY NEEDS, BY ANDROID VERSION (the original's requiredPermissions,
	 * unchanged). Each is declared once, in addons/ixmesh/export_plugin.gd, and
	 * named with its reason in tests/android/test_android_manifest.gd:
	 *   Android 12 and up (S, API 31+): BLUETOOTH_ADVERTISE, BLUETOOTH_CONNECT,
	 *     BLUETOOTH_SCAN (neverForLocation): the "Nearby devices" group, one
	 *     dialog;
	 *   Android 13 and up (TIRAMISU, API 33+): and NEARBY_WIFI_DEVICES
	 *     (neverForLocation), the same group, for the Wi-Fi radio between phones;
	 *   Android 10 and 11 (minSdk 29, API 29-30): ACCESS_FINE_LOCATION, which
	 *     Nearby rides on there (declared with maxSdkVersion 30; the legacy
	 *     BLUETOOTH and BLUETOOTH_ADMIN beside it raise no dialog).
	 */
	private fun requiredPermissions(): Array<String> {
		val needed = ArrayList<String>()
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
			needed += Manifest.permission.BLUETOOTH_ADVERTISE
			needed += Manifest.permission.BLUETOOTH_CONNECT
			needed += Manifest.permission.BLUETOOTH_SCAN
		} else {
			needed += Manifest.permission.ACCESS_FINE_LOCATION
		}
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
			needed += Manifest.permission.NEARBY_WIFI_DEVICES
		return needed.toTypedArray()
	}

	/**
	 * The permissions Nearby needs on this phone, comma-joined: what the one
	 * requester (Allow all) asks for the mesh, and what a tile reads.
	 */
	@UsedByGodot
	fun needs(): String = requiredPermissions().joinToString(",")

	/** What is not granted yet, in the words a person reads. */
	private fun missingWords(): String =
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) "Nearby devices" else "precise location (Nearby on Android 10 and 11)"

	private fun missingPermissions(): Array<String> {
		val ctx = activity ?: return emptyArray()
		return requiredPermissions().filter {
			ContextCompat.checkSelfPermission(ctx, it) != PackageManager.PERMISSION_GRANTED
		}.toTypedArray()
	}

	/**
	 * Joins the mesh as [endpointName], with no dialog: with the grant missing it
	 * waits, and starts by itself when Android grants it (the Allow all tap's
	 * dialog: [onMainRequestPermissionsResult], or the resume after it).
	 */
	@UsedByGodot
	fun start(endpointName: String) {
		activity ?: return
		// start() is the one moment the plugin knows a listener exists, so say
		// again everything already known. A signal emitted before GDScript
		// connected is destroyed, not delayed — see ixloc's heading.
		for ((endpointId, name) in peers) {
			safeEmit("peer_found", endpointId, name)
			bandwidth[endpointId]?.let { safeEmit("bandwidth_changed", endpointId, it) }
		}
		// The name GDScript hands in is already unique per install (the first 8
		// of the Hexy's id): the discovery tiebreak below compares it.
		myName = endpointName
		val missing = missingPermissions()
		if (missing.isNotEmpty()) {
			Log.i(TAG, "waiting for ${missing.size} permission(s): ${missing.joinToString()}")
			pendingStart = true
			emitState("waiting", "${missingWords()} is not granted yet")
			return
		}
		startNearby()
	}

	/**
	 * (ixmesh/7, gd6 build 754: a Hexy lying beside the A22 went dim, then gone, heard about once
	 * a minute) THE RADIO'S OWN HEARTBEAT. The engine's figure heartbeat stops whenever the app
	 * is paused (the Fold folded, the screen off: Godot's loop stops), so the other phone saw a
	 * linked Hexy fall silent. Every ALIVE_MS, while the radios are up, each connected endpoint
	 * gets a tiny unsigned "alive" payload from here, whatever the engine does; the other side
	 * hands it to its engine as peer_alive(endpoint), which only refreshes the presence of a
	 * Hexy its fabric already proved on that link (nothing else is read from it).
	 */
	private val aliveExec = java.util.concurrent.Executors.newSingleThreadScheduledExecutor()
	@Volatile private var aliveTask: java.util.concurrent.ScheduledFuture<*>? = null
	private fun armAlive() {
		if (aliveTask != null) return
		aliveTask = aliveExec.scheduleAtFixedRate({
			if (!running) return@scheduleAtFixedRate
			val payload = Payload.fromBytes(ALIVE_TEXT.toByteArray(Charsets.UTF_8))
			for (endpointId in peers.keys) client?.sendPayload(endpointId, payload)
		}, ALIVE_MS, ALIVE_MS, java.util.concurrent.TimeUnit.MILLISECONDS)
	}

	private fun startNearby() {
		val activity = activity ?: return
		pendingStart = false
		if (running) return
		running = true
		p2pStart()
		armAlive()
		Log.i(TAG, "permissions granted; starting advertising + discovery as $myName")
		val generation = ++startGeneration
		advertisingUp = false
		discoveryUp = false
		client = Nearby.getConnectionsClient(activity)
		beginRadios(generation, restart = false)
	}

	/** Advertising and discovery, with the options [advertisingOptions] and [discoveryOptions] give now. */
	private fun beginRadios(generation: Int, restart: Boolean) {
		discoverySinceMs = android.os.SystemClock.elapsedRealtime()
		foundAtMs.clear()
		foundNames.clear()
		val adv = advertisingOptions()
		val disc = discoveryOptions()
		Log.i(TAG, "mesh_media low_power")
		client?.startAdvertising(myName, serviceId, connectionCallback, adv)
			?.addOnSuccessListener { started(generation, advertising = true) }
			?.addOnFailureListener { failed(generation, "advertising", it, restart) }
		client?.startDiscovery(serviceId, discoveryCallback, disc)
			?.addOnSuccessListener { started(generation, advertising = false) }
			?.addOnFailureListener { failed(generation, "discovery", it, restart) }
	}

	/** "on" only once BOTH advertising and discovery have started; said once, not again on a relink restart. */
	@Synchronized
	private fun started(generation: Int, advertising: Boolean) {
		if (generation != startGeneration || !running) return
		if (advertising) advertisingUp = true else discoveryUp = true
		if (advertisingUp && discoveryUp && lastState != "on") emitState("on", "")
	}

	/**
	 * A start Nearby refused, said aloud. Both halves are put down (the one that
	 * did start must not run on alone) and the next resume tries again.
	 * (ixmesh/8) A relink restart that is refused leaves the links that are up alone: the
	 * watch tries again ([relinkWatch]). "Already advertising / discovering" is a start.
	 */
	@Synchronized
	private fun failed(generation: Int, what: String, e: Exception, restart: Boolean = false) {
		if (generation != startGeneration || !running) return
		val code = (e as? com.google.android.gms.common.api.ApiException)?.statusCode
		if (code == ConnectionsStatusCodes.STATUS_ALREADY_ADVERTISING || code == ConnectionsStatusCodes.STATUS_ALREADY_DISCOVERING) {
			started(generation, advertising = what == "advertising")
			return
		}
		if (restart) {
			Log.w(TAG, "relink restart: $what failed; the watch tries again", e)
			armRelinkWatch()
			return
		}
		Log.w(TAG, "start $what failed", e)
		startGeneration++
		teardownNearby()
		running = false
		resumeMesh = true
		emitState("absent", "Nearby refused $what: ${e.message ?: e.javaClass.simpleName}")
	}

	/**
	 * ANY grant's result, not only one this plugin asked for: the Allow all tap
	 * asks (the one requester), and the mesh starts the moment Nearby devices
	 * is granted. Denied, it keeps waiting; a later grant in Settings is read on
	 * the next resume.
	 */
	override fun onMainRequestPermissionsResult(
		requestCode: Int, permissions: Array<out String>?, grantResults: IntArray?
	) {
		if (!pendingStart) return
		val denied = missingPermissions()
		if (denied.isEmpty()) {
			startNearby()
		} else {
			Log.w(TAG, "still not granted: ${denied.joinToString()}; the mesh waits")
			emitState("waiting", "${missingWords()} is not granted")
		}
	}

	/** Safety net: if the dialog was answered while Godot was paused, retry on resume. */
	override fun onMainResume() {
		paused = false
		// A resume inside the grace window is a blink, not a return: the armed
		// teardown is disarmed and the radios never noticed anything happened.
		pauseTask?.cancel(false)
		pauseTask = null
		if (pendingStart && missingPermissions().isEmpty()) startNearby()
		// …and the other half of [onMainPause]: whatever was up when we went away
		// comes back up, under the name this session already chose.
		if (resumeMesh && missingPermissions().isEmpty()) {
			resumeMesh = false
			Log.i(TAG, "resume — restarting advertising and discovery")
			startNearby()
		}
	}

	/**
	 * (B13 slice 2) KEEP THE RADIOS: on while Hexy's keep service runs, off when
	 * the run stops. On cancels an armed pause teardown and arms none; off while
	 * the app is away arms the usual grace. Setting the same value again changes
	 * nothing, so a reader may call it with the value it holds. Answers the
	 * radios now: "advertising=0|1 discovery=0|1 peers=<n>".
	 */
	@UsedByGodot
	fun keep_radios(on: Boolean): String {
		val was = keepRadios
		keepRadios = on
		if (on) {
			pauseTask?.cancel(false)
			pauseTask = null
		} else if (was && paused) {
			armPauseTeardown()
		}
		return "advertising=${if (advertisingUp) 1 else 0} discovery=${if (discoveryUp) 1 else 0} peers=${peers.size}"
	}

	/**
	 * (cu1) Every payload kept while away, oldest first, as a JSON array
	 * [{endpoint, text, mono_ms, age_ms}] (age_ms = elapsedRealtime now -
	 * mono_ms), and the inbox cleared.
	 */
	@UsedByGodot
	fun keep_inbox_drain(): String {
		val now = android.os.SystemClock.elapsedRealtime()
		val out = org.json.JSONArray()
		synchronized(inbox) {
			for (item in inbox) out.put(org.json.JSONObject(item.toString())
				.put("age_ms", (now - item.getLong("mono_ms")).coerceAtLeast(0L)))
			inbox.clear()
		}
		return out.toString()
	}

	@UsedByGodot
	fun stop() {
		teardownNearby()
		running = false
		pendingStart = false
		// An explicit stop is a decision, not an interruption: a later resume must
		// not undo it.
		resumeMesh = false
		emitState("off", "")
	}

	/**
	 * PUT THE RADIOS DOWN AND FORGET WHO WAS THERE.
	 *
	 * The forgetting is the half that was missing. `stop()` used to clear [peers]
	 * and leave [bandwidth] behind, so the next `start()` — whose
	 * whole job is to re-announce what is already known to a listener that has
	 * only just connected — walked a map of peers that had been disconnected
	 * minutes ago and told the radar about phones that were no longer in the
	 * building. A stale peer drawn on a dial is worse than an empty dial: it is
	 * the app being confidently wrong about who is near you, which is the one
	 * thing this whole lane exists to be right about.
	 *
	 * `stopAllEndpoints` also fires no `onDisconnected` we can rely on, so the
	 * clearing has to be done here rather than waited for.
	 */
	private fun teardownNearby() {
		p2p?.stop()
		p2p = null
		try {
			client?.stopAllEndpoints()
			client?.stopAdvertising()
			client?.stopDiscovery()
		} catch (t: Throwable) {
			Log.w(TAG, "nearby teardown", t)
		}
		peers.clear()
		tokens.clear()
		foundNames.clear()
		asking.clear()
		lostAtMs.clear()
		relinkArmed = false
		mainHandler.removeCallbacks(relinkWatch)
		advertisingUp = false
		discoveryUp = false
		bandwidth.clear()
		sending.clear()
		receiving.clear()
		chunkRun = null
	}

	/**
	 * A TRIP TO THE HOME SCREEN PUTS THE RADIOS DOWN — AFTER A GRACE PERIOD.
	 *
	 * Advertising and discovery are a Bluetooth scan and a Wi-Fi negotiation that
	 * run until told otherwise; nothing about the Activity going away stops them,
	 * so a phone in a pocket kept announcing itself to a gym floor for the rest of
	 * the session. That is the battery law and the presence promise failing in the
	 * same breath — a peer the radar shows as "here" is a phone whose owner left.
	 *
	 * BUT GODOT PAUSES FOR A BLINK, CONSTANTLY (field, 2026-08-26): a permission
	 * dialog, the shade, a fold posture change — each fired onMainPause/onMainResume
	 * milliseconds apart, and a teardown on every blink made the OTHER phone watch
	 * this one leave and re-arrive every few seconds. So the pause arms a timer and
	 * the resume disarms it: the radios go down only when the app has really been
	 * away for [PAUSE_GRACE_MS], which a pocket satisfies and a dialog never does.
	 */
	override fun onMainPause() {
		paused = true
		armPauseTeardown()
	}

	/** Arm the grace teardown, unless the radios are not up or the keep service holds them. */
	private fun armPauseTeardown() {
		if (!running || keepRadios) return
		pauseTask?.cancel(false)
		pauseTask = rxIdle.schedule({
			activity?.runOnUiThread {
				if (!running || keepRadios) return@runOnUiThread
				Log.i(TAG, "paused ${PAUSE_GRACE_MS}ms — stopping advertising and discovery")
				teardownNearby()
				running = false
				resumeMesh = true
			}
		}, PAUSE_GRACE_MS, java.util.concurrent.TimeUnit.MILLISECONDS)
	}

	/**
	 * THE PROCESS IS GOING. Nearby holds registrations in a system service that
	 * outlives this plugin, so a destroy that left them up would leave callbacks
	 * pointing into a dead object — and, on Godot's restart-in-place path, a
	 * second advertiser under the same service id.
	 */
	override fun onMainDestroy() {
		stop()
		client = null
		rxIdle.shutdownNow()
		aliveExec.shutdownNow()
	}

	@UsedByGodot
	fun broadcast(json: String) {
		val payload = Payload.fromBytes(json.toByteArray(Charsets.UTF_8))
		for (endpointId in peers.keys) sendTo(endpointId, json, payload)
	}

	/** (ixmesh/12) [broadcast] to every link but [exceptId]: a relay never goes back on its own link. */
	@UsedByGodot
	fun broadcast_except(json: String, exceptId: String) {
		val payload = Payload.fromBytes(json.toByteArray(Charsets.UTF_8))
		for (endpointId in peers.keys) if (endpointId != exceptId) sendTo(endpointId, json, payload)
	}

	/** Comma-separated endpoint ids we are connected to. "" when alone. */
	@UsedByGodot
	fun connected_peers(): String = peers.keys.joinToString(",")

	/** The token of the link to [endpointId], "" when unknown (see [tokens]). */
	@UsedByGodot
	fun link_token(endpointId: String): String = tokens[endpointId] ?: ""

	// ---------------------------------------------------------------- the probe
	//
	// WHY A STREAM AND NOT CHUNKED BYTES. Nearby's BYTES payload is capped at
	// 32 KiB (`ConnectionsClient.MAX_BYTES_DATA_SIZE`), so five megabytes is
	// either 160 separate payloads or one stream. Chunking would measure our own
	// framing as much as the link: 160 sends, 160 receive callbacks, and a
	// request/response rhythm the transport can never pipeline through. A STREAM
	// payload is one call, Nearby pulls from it as fast as the negotiated medium
	// allows, and the number that comes out is the medium's number rather than
	// ours. That is the honest measurement, and it is also the simplest.
	//
	// The bytes are generated, never allocated: a 5 MiB ByteArray on the A22's
	// 4 GB is avoidable and the pattern is deterministic either way, so both
	// phones can say what they should have received.

	/** Deterministic filler: byte i is (i % 251), a prime so no 256-run aliases. */
	private class ProbeStream(private val total: Long) : java.io.InputStream() {
		private var sent = 0L
		override fun read(): Int {
			if (sent >= total) return -1
			return ((sent++ % 251L).toInt()) and 0xFF
		}

		override fun read(b: ByteArray, off: Int, len: Int): Int {
			if (sent >= total) return -1
			val n = minOf(len.toLong(), total - sent).toInt()
			for (i in 0 until n) b[off + i] = ((sent + i) % 251L).toByte()
			sent += n
			return n
		}
	}

	/** payloadId -> (endpoint, start ms) for transfers we started. Written from
	 * Godot's thread in [probe_send] and from Nearby's in the transfer updates —
	 * see the note on [peers] for why that means concurrent. */
	private val sending = ConcurrentHashMap<Long, Pair<String, Long>>()
	/** payloadId -> start ms for transfers arriving at us. Written on Nearby's
	 * callback thread and cleared on the drain thread this class starts. */
	private val receiving = ConcurrentHashMap<Long, Long>()

	/**
	 * Send [totalBytes] of filler to [endpointId] and time it. Returns false if
	 * we are not connected to that endpoint — the caller gets a no, not silence.
	 *
	 * Both ends report: the sender from its transfer updates, the receiver from
	 * the clock around its own read loop. The receiver's number is the honest
	 * one; the sender's SUCCESS can land when the last byte was handed to the
	 * transport rather than when it arrived.
	 */
	@UsedByGodot
	fun probe_send(endpointId: String, totalBytes: Int): Boolean {
		val c = client ?: return false
		if (!peers.containsKey(endpointId)) {
			Log.w(TAG, "probe_send: not connected to $endpointId")
			return false
		}
		val payload = Payload.fromStream(ProbeStream(totalBytes.toLong()))
		sending[payload.id] = Pair(endpointId, System.currentTimeMillis())
		Log.i(TAG, "probe: sending $totalBytes B to $endpointId " +
			"payload=${payload.id} quality=${bandwidth[endpointId]} " +
			"at ${System.currentTimeMillis()}")
		c.sendPayload(endpointId, payload)
			.addOnFailureListener { Log.w(TAG, "probe: sendPayload failed", it) }
		return true
	}

	/**
	 * A run of capped BYTES payloads, and the reason it exists next to the
	 * stream above.
	 *
	 * A STREAM payload's sender-side SUCCESS means "Nearby drained the pipe",
	 * not "the peer holds the bytes" — on device it returned 5 MiB in 147 ms,
	 * a local buffer measured, not a link. A BYTES payload is acknowledged by
	 * the receiving Nearby, so the last SUCCESS in a run of them is the closest
	 * thing to a delivery receipt this API offers. It costs 160 framings on
	 * 5 MiB and undercounts the link by that much: the number it gives is a
	 * FLOOR, which is the honest direction for a number to be wrong in.
	 *
	 * It also survives a peer running an older build, which a stream does not —
	 * that peer's `onPayloadReceived` drops anything `asBytes()` cannot answer,
	 * so nothing ever drains the stream and the sender measures its own RAM.
	 */
	private class ChunkRun(
		val endpointId: String, @Volatile var startedAt: Long, val total: Long
	) {
		val outstanding = HashSet<Long>()
		var acked = 0L
	}

	/**
	 * @Volatile because the run is PUBLISHED from Godot's thread in
	 * [probe_send_chunks] and read — and cleared — from Nearby's, inside
	 * `onPayloadTransferUpdate`. Without it the callback thread may keep reading
	 * a stale null and never close a run that has finished, which is a probe
	 * that reports nothing rather than a probe that reports badly.
	 */
	@Volatile private var chunkRun: ChunkRun? = null

	@UsedByGodot
	fun probe_send_chunks(endpointId: String, totalBytes: Int, chunkBytes: Int): Boolean {
		val c = client ?: return false
		if (!peers.containsKey(endpointId)) {
			Log.w(TAG, "probe_send_chunks: not connected to $endpointId")
			return false
		}
		if (chunkRun != null) {
			Log.w(TAG, "probe_send_chunks: a run is already in flight")
			return false
		}
		val cap = chunkBytes.coerceIn(1024, 32 * 1024)
		val run = ChunkRun(endpointId, System.currentTimeMillis(), totalBytes.toLong())
		Log.i(TAG, "probe: chunk run $totalBytes B in ${cap} B payloads to " +
			"$endpointId quality=${bandwidth[endpointId]} at ${run.startedAt}")
		// BUILD EVERY PAYLOAD FIRST, SEND SECOND. Nearby delivers transfer
		// updates on the main thread while this method runs on Godot's, so
		// interleaving the two lets chunk 1's SUCCESS empty `outstanding`
		// before chunk 3 has been added — and the run closes after 64 KB,
		// reporting a 38 ms number for a five megabyte transfer. Measured on a
		// Fold 4 before this loop was split in two.
		val payloads = ArrayList<Payload>()
		var left = totalBytes.toLong()
		while (left > 0) {
			val n = minOf(left, cap.toLong()).toInt()
			// Valid JSON, so a peer on an older build parses it, fails the
			// envelope check and drops it — rather than logging a parse error
			// 160 times. The filler is a cheap deterministic pattern.
			// `{"probe":"` is 10 bytes and `"}` is 2, so the filler is n-12 and
			// the payload is exactly n. Off by two per chunk is 320 bytes over
			// a 5 MiB run, which reads in the log as loss that never happened.
			val filler = StringBuilder(n)
			for (i in 0 until maxOf(0, n - 12)) filler.append(('a' + (i % 26)))
			val p = Payload.fromBytes("{\"probe\":\"$filler\"}".toByteArray(Charsets.UTF_8))
			payloads.add(p)
			left -= n
		}
		synchronized(run) { for (p in payloads) run.outstanding.add(p.id) }
		// Published only once every id it will ever wait for is in it: an
		// update for a payload the run has not heard of is somebody else's.
		run.startedAt = System.currentTimeMillis()
		chunkRun = run
		for (p in payloads)
			c.sendPayload(endpointId, p)
				.addOnFailureListener { Log.w(TAG, "probe: chunk send failed", it) }
		return true
	}

	/**
	 * The receiving half of a chunk run. Nobody announces how many chunks are
	 * coming, so the run ends the only way it can: by going quiet. 750 ms of
	 * silence closes it, and the elapsed time reported is first chunk to last —
	 * the idle wait is not counted as transfer time.
	 */
	private val rxIdle = java.util.concurrent.Executors.newSingleThreadScheduledExecutor()
	/** The armed pause-teardown, if the app is currently away. See [onMainPause]. */
	@Volatile private var pauseTask: java.util.concurrent.ScheduledFuture<*>? = null
	private var rxBytes = 0L
	private var rxStart = 0L
	private var rxLast = 0L
	private var rxTask: java.util.concurrent.ScheduledFuture<*>? = null

	@Synchronized
	private fun noteProbeChunk(endpointId: String, n: Long) {
		val now = System.currentTimeMillis()
		if (rxBytes == 0L) {
			rxStart = now
			Log.i(TAG, "probe: incoming chunks from $endpointId " +
				"quality=${bandwidth[endpointId]} at $now")
		}
		rxBytes += n
		rxLast = now
		rxTask?.cancel(false)
		rxTask = rxIdle.schedule(
			{ closeProbeRx(endpointId) }, 750L, java.util.concurrent.TimeUnit.MILLISECONDS
		)
	}

	@Synchronized
	private fun closeProbeRx(endpointId: String) {
		if (rxBytes == 0L) return
		val bytes = rxBytes
		val ms = rxLast - rxStart
		rxBytes = 0L
		probeDone(endpointId, "received-chunked", bytes, ms)
	}

	private fun probeDone(endpointId: String, dir: String, bytes: Long, ms: Long) {
		val seconds = ms / 1000.0
		val rate = if (seconds > 0.0) bytes / seconds else 0.0
		Log.i(TAG, "probe: $dir $bytes B in ${"%.3f".format(seconds)} s = " +
			"${"%.0f".format(rate)} B/s (${"%.1f".format(rate / 1024.0)} KiB/s) " +
			"peer=$endpointId quality=${bandwidth[endpointId]}")
		// closeProbeRx (and the rxIdle-scheduled paths above it) call this off
		// the main thread, unlike the other signals in this file that already
		// originate on it. Hop over the same way onMainPause's teardown does,
		// so probe_done reaches GDScript on the Godot/main thread like every
		// other signal here.
		activity?.runOnUiThread {
			safeEmit("probe_done", endpointId, dir, bytes.toDouble(), seconds)
		}
	}

	// ---------------------------------------------------------------- the relink
	//
	// (ixmesh/8, build 768: the link dropped and 50 s later there was still none) AFTER ANY
	// DISCONNECT the radios restart at once: Nearby does not report an endpoint it already
	// reported, so a Hexy that dropped is found again only by a new discovery (and seen only
	// through a new advertising). The Hexy that dropped is a KNOWN PEER, by its endpoint name
	// (the endpoint id changes on every link): found again, it is asked for at once, by the lower
	// name as always, and by this side too when the lower name has not asked within
	// ASK_ANYWAY_MS. A watch looks every RELINK_TICK_MS while a known Hexy is missing and restarts
	// the radios again (RELINK_RESTART_MS, doubling to RELINK_RESTART_MAX_MS) while no request is
	// in flight. The link back is said once: "mesh_relink_ms=<ms> endpoint=<id> name=<name>".

	/** Endpoint name -> elapsedRealtime of the drop, for every known Hexy not linked again yet. */
	private val lostAtMs = ConcurrentHashMap<String, Long>()
	/** Endpoint id -> endpoint name, for every endpoint this discovery found. */
	private val foundNames = ConcurrentHashMap<String, String>()
	/** Endpoint ids with a request or a handshake in flight. */
	private val asking = ConcurrentHashMap.newKeySet<String>()
	private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())
	@Volatile private var relinkArmed = false
	@Volatile private var lastRestartMs = 0L
	@Volatile private var restartGapMs = RELINK_RESTART_MS

	private fun now(): Long = android.os.SystemClock.elapsedRealtime()

	/** Advertising and discovery again, on the main thread, the links that are up left alone. */
	private fun restartRadios(why: String) {
		val c = client ?: return
		if (!running) return
		// (ixmesh/11, b190: the BLE-only link dropped 1-3 s after it came up, ~9 times) over BLE
		// a link rides the advertising and discovery that found it: stopping them while any Hexy
		// is linked tore the link down, and the other phone's restart tore down ours. The radios
		// restart only while no Hexy is linked; a missing Hexy is still found by the running scan.
		if (peers.isNotEmpty()) {
			Log.i(TAG, "mesh_restart skipped why=$why linked=${peers.size}")
			armRelinkWatch()
			return
		}
		lastRestartMs = now()
		Log.i(TAG, "mesh_restart why=$why known=${lostAtMs.keys.joinToString(",")}")
		try {
			c.stopAdvertising()
			c.stopDiscovery()
		} catch (t: Throwable) {
			Log.w(TAG, "relink: stopping the radios", t)
		}
		advertisingUp = false
		discoveryUp = false
		val generation = synchronized(this) { ++startGeneration }
		beginRadios(generation, restart = true)
		armRelinkWatch()
	}

	private fun armRelinkWatch() {
		if (relinkArmed) return
		relinkArmed = true
		mainHandler.postDelayed(relinkWatch, RELINK_TICK_MS)
	}

	private val relinkWatch: Runnable = object : Runnable {
		override fun run() {
			relinkArmed = false
			if (!running || lostAtMs.isEmpty()) {
				restartGapMs = RELINK_RESTART_MS
				return
			}
			val t = now()
			for ((name, at) in lostAtMs.entries.toList()) {
				if (t - at > RELINK_GIVE_UP_MS) {
					lostAtMs.remove(name)
					Log.i(TAG, "mesh_relink gave_up name=$name after_ms=${t - at}")
				}
			}
			if (lostAtMs.isEmpty()) return
			// A known Hexy found and not asked for by the lower name: this side asks.
			for ((endpointId, name) in foundNames.entries.toList()) {
				val found = foundAtMs[endpointId] ?: continue
				if (lostAtMs.containsKey(name) && !peers.containsKey(endpointId) && !asking.contains(endpointId)
					&& t - found >= ASK_ANYWAY_MS) ask(endpointId, name, "known peer, not asked")
			}
			if (asking.isEmpty() && t - lastRestartMs >= restartGapMs) {
				restartGapMs = minOf(restartGapMs * 2, RELINK_RESTART_MAX_MS)
				restartRadios("relink")
				return
			}
			armRelinkWatch()
		}
	}

	/** Ask Nearby for a connection to [endpointId]. */
	private fun ask(endpointId: String, name: String, why: String) {
		val c = client ?: return
		val options = connectionOptions()
		asking.add(endpointId)
		Log.i(TAG, "mesh_ask endpoint=$endpointId name=$name why=$why")
		c.requestConnection(myName, endpointId, connectionCallback, options)
			.addOnFailureListener {
				asking.remove(endpointId)
				val code = (it as? com.google.android.gms.common.api.ApiException)?.statusCode
				if (code == ConnectionsStatusCodes.STATUS_ALREADY_CONNECTED_TO_ENDPOINT) return@addOnFailureListener
				Log.w(TAG, "requestConnection failed endpoint=$endpointId", it)
				// (b199 Fold: 8007 STATUS_RADIO_ERROR on the first ask, then silence for minutes)
				// a first link that failed is asked again by the relink watch, like a lost one
				if (!peers.containsKey(endpointId)) lostAtMs.putIfAbsent(name, now())
				armRelinkWatch()
			}
	}

	private val discoveryCallback = object : EndpointDiscoveryCallback() {
		override fun onEndpointFound(endpointId: String, info: DiscoveredEndpointInfo) {
			Log.i(TAG, "endpoint found: ${info.endpointName} ($endpointId)")
			val nowMs = now()
			foundAtMs[endpointId] = nowMs
			Log.i(TAG, "mesh_discovery_ms=${nowMs - discoverySinceMs} endpoint=$endpointId")
			// A force-killed previous process can leave ghost endpoints behind; a
			// phone must never mesh with its own advertised name.
			if (info.endpointName == myName) {
				Log.i(TAG, "ignoring self endpoint: ${info.endpointName} ($endpointId)")
				return
			}
			foundNames[endpointId] = info.endpointName
			if (peers.containsKey(endpointId) || asking.contains(endpointId)) return
			// Lexicographic tiebreak so exactly one side requests the connection.
			// The phone whose name sorts lower asks; both accept. (ixmesh/8) A known Hexy
			// the lower name does not ask for within ASK_ANYWAY_MS is asked for by the watch.
			if (myName < info.endpointName)
				ask(endpointId, info.endpointName, if (lostAtMs.containsKey(info.endpointName)) "known peer" else "found")
			else if (lostAtMs.containsKey(info.endpointName))
				armRelinkWatch()
		}

		override fun onEndpointLost(endpointId: String) {
			foundNames.remove(endpointId)
		}
	}

	private val connectionCallback = object : ConnectionLifecycleCallback() {
		private val names = HashMap<String, String>()

		override fun onConnectionInitiated(endpointId: String, info: ConnectionInfo) {
			if (info.endpointName == myName) {
				Log.i(TAG, "rejecting self endpoint: ${info.endpointName} ($endpointId)")
				client?.rejectConnection(endpointId)
				return
			}
			names[endpointId] = info.endpointName
			asking.add(endpointId)
			val raw = info.rawAuthenticationToken
			tokens[endpointId] = if (raw != null && raw.isNotEmpty())
				raw.joinToString("") { "%02x".format(it) } else (info.authenticationToken ?: "")
			client?.acceptConnection(endpointId, payloadCallback)
		}

		override fun onConnectionResult(endpointId: String, result: ConnectionResolution) {
			asking.remove(endpointId)
			if (result.status.isSuccess) {
				val name = names[endpointId] ?: "?"
				peers[endpointId] = name
				val found = foundAtMs[endpointId]
				Log.i(TAG, "mesh_connect_ms=${if (found != null) now() - found else -1} endpoint=$endpointId")
				Log.i(TAG, "mesh_medium endpoint=$endpointId medium=BLE (finding; the direct Wi-Fi link follows)")
				p2pOffer(endpointId, name)
				val lost = lostAtMs.remove(name)
				if (lost != null) {
					Log.i(TAG, "mesh_relink_ms=${now() - lost} endpoint=$endpointId name=$name")
					if (lostAtMs.isEmpty()) restartGapMs = RELINK_RESTART_MS
				}
				safeEmit("peer_found", endpointId, name)
				// A baseline with a timestamp on it: whatever the link is at the
				// moment it comes up, before any bulk traffic asks it to be more.
				emitBandwidth(endpointId, "UNKNOWN")
			} else {
				val name = names[endpointId]
				Log.w(TAG, "connection to $endpointId refused: ${result.status.statusCode}")
				if (name != null && lostAtMs.containsKey(name)) armRelinkWatch()
			}
		}

		/**
		 * The one link fact Nearby offers: its speed class, passed on as that
		 * and never read as a distance (D2).
		 */
		override fun onBandwidthChanged(endpointId: String, info: BandwidthInfo) {
			Log.i(TAG, "bandwidth $endpointId quality=${info.quality} " +
				"(${qualityName(info.quality)})")
			emitBandwidth(endpointId, qualityName(info.quality))
			guardMedium(endpointId, info.quality)
		}

		override fun onDisconnected(endpointId: String) {
			p2p?.drop(endpointId)
			val name = peers.remove(endpointId) ?: names[endpointId]
			bandwidth.remove(endpointId)
			tokens.remove(endpointId)
			asking.remove(endpointId)
			foundNames.remove(endpointId)
			safeEmit("peer_lost", endpointId)
			// (ixmesh/8) the Hexy that left is a known peer: the radios restart now.
			if (running && name != null && name != "?") {
				lostAtMs[name] = now()
				Log.i(TAG, "mesh_lost endpoint=$endpointId name=$name; relinking")
				restartGapMs = RELINK_RESTART_MS
				restartRadios("disconnect")
			}
		}
	}

	private val payloadCallback = object : PayloadCallback() {
		override fun onPayloadReceived(endpointId: String, payload: Payload) {
			// A STREAM payload is the probe and nothing else: the mesh itself only
			// ever sends BYTES. Drain it on a thread of our own — Nearby hands over
			// the pipe the moment the first byte lands, so the read loop's own
			// clock IS the transfer time.
			if (payload.type == Payload.Type.STREAM) {
				val stream = payload.asStream()?.asInputStream() ?: return
				receiving[payload.id] = System.currentTimeMillis()
				Log.i(TAG, "probe: incoming stream from $endpointId " +
					"payload=${payload.id} quality=${bandwidth[endpointId]} " +
					"at ${System.currentTimeMillis()}")
				Thread {
					val t0 = System.currentTimeMillis()
					var total = 0L
					val buf = ByteArray(32 * 1024)
					try {
						while (true) {
							val n = stream.read(buf)
							if (n < 0) break
							total += n
						}
					} catch (e: Exception) {
						Log.w(TAG, "probe: read failed after $total B", e)
					} finally {
						try { stream.close() } catch (_: Exception) {}
					}
					receiving.remove(payload.id)
					probeDone(endpointId, "received", total, System.currentTimeMillis() - t0)
				}.start()
				return
			}
			val bytes = payload.asBytes() ?: return
			val text = String(bytes, Charsets.UTF_8)
			// A chunk of somebody's probe. Counted here rather than in GDScript
			// because the fabric would drop it (it is not an envelope) and the
			// receiving end's own clock is the number that matters.
			if (text.startsWith("{\"probe\":\"")) {
				noteProbeChunk(endpointId, bytes.size.toLong())
				return
			}
			if (text.startsWith(P2pLink.CONTROL_PREFIX)) {
				try {
					val o = org.json.JSONObject(text).getJSONObject("p2p")
					p2p?.join(endpointId, myName, o.getString("ssid"), o.getString("pass"))
					Log.i(TAG, "p2p: joining ${o.getString("ssid")} for $endpointId")
				} catch (e: Exception) { Log.w(TAG, "p2p: bad offer", e) }
				return
			}
			if (text == ALIVE_TEXT) {
				if (!paused) safeEmit("peer_alive", endpointId)
				return
			}
			if (keepRadios && paused) {
				val item = org.json.JSONObject().put("endpoint", endpointId).put("text", text)
					.put("mono_ms", android.os.SystemClock.elapsedRealtime())
				synchronized(inbox) {
					while (inbox.size >= INBOX_CAP) inbox.removeFirst()
					inbox.addLast(item)
				}
				return
			}
			safeEmit("event_received", endpointId, text)
		}

		override fun onPayloadTransferUpdate(endpointId: String, update: PayloadTransferUpdate) {
			val run = chunkRun
			if (run != null) {
				var mine = false
				var finished = false
				synchronized(run) {
					mine = run.outstanding.contains(update.payloadId)
					if (mine && update.status != PayloadTransferUpdate.Status.IN_PROGRESS) {
						run.outstanding.remove(update.payloadId)
						if (update.status == PayloadTransferUpdate.Status.SUCCESS)
							run.acked += update.totalBytes
						finished = run.outstanding.isEmpty()
					}
				}
				if (finished) {
					chunkRun = null
					val ms = System.currentTimeMillis() - run.startedAt
					Log.i(TAG, "probe: chunk run done, ${run.acked}/${run.total} B acked")
					probeDone(run.endpointId, "chunked", run.acked, ms)
				}
				if (mine) return
			}
			val started = sending[update.payloadId] ?: return
			when (update.status) {
				PayloadTransferUpdate.Status.SUCCESS -> {
					sending.remove(update.payloadId)
					probeDone(endpointId, "sent", update.bytesTransferred,
						System.currentTimeMillis() - started.second)
				}
				PayloadTransferUpdate.Status.FAILURE,
				PayloadTransferUpdate.Status.CANCELED -> {
					sending.remove(update.payloadId)
					Log.w(TAG, "probe: transfer to $endpointId ended status=" +
						"${update.status} after ${update.bytesTransferred} B")
					probeDone(endpointId, "failed", update.bytesTransferred,
						System.currentTimeMillis() - started.second)
				}
				else -> {
					// One line per megabyte, so a five-minute transfer is five
					// lines and a stalled one is visibly a stalled one.
					val mb = update.bytesTransferred / (1024 * 1024)
					if (mb != lastLoggedMb) {
						lastLoggedMb = mb
						Log.i(TAG, "probe: ${update.bytesTransferred} B out to " +
							"$endpointId after ${System.currentTimeMillis() - started.second} ms " +
							"quality=${bandwidth[endpointId]}")
					}
				}
			}
		}

		private var lastLoggedMb = -1L
	}
}
