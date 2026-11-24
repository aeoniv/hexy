package com.ix64.hexy.mesh

import android.annotation.SuppressLint
import android.content.Context
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Looper
import android.util.Log
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap

/**
 * (ixmesh/13, owner: "a WMN with Wi-Fi and no internet") THE PHONES' OWN WI-FI LINK.
 *
 * Nearby (BLE, no upgrade) finds and authenticates a Hexy and stays as the backup link. Then the
 * smaller name makes a Wi-Fi Direct group (createGroup with a known name and passphrase: no system
 * dialog), tells the other phone the group's name and passphrase over Nearby, and the other phone
 * joins it. All mesh frames then go over a TCP socket between the two p2p interfaces: the group
 * owner listens on 192.168.49.1 (an address only the p2p interface holds), the client binds its
 * socket to its own p2p address. Nothing ever goes over the router's interface.
 *
 * A frame is a 4-byte big-endian length and that many UTF-8 bytes (Frames). The first frame a
 * client sends is its Nearby name, so the owner maps the socket to the Nearby endpoint it knows.
 */
object Frames {
	const val MAX = 4 * 1024 * 1024

	fun write(out: DataOutputStream, text: String) {
		val b = text.toByteArray(Charsets.UTF_8)
		require(b.size <= MAX) { "frame too large: ${b.size}" }
		out.writeInt(b.size)
		out.write(b)
		out.flush()
	}

	/** One frame, or null at the end of the stream. */
	fun read(input: DataInputStream): String? {
		val n = try { input.readInt() } catch (e: java.io.EOFException) { return null }
		if (n < 0 || n > MAX) throw IOException("bad frame length $n")
		val b = ByteArray(n)
		input.readFully(b)
		return String(b, Charsets.UTF_8)
	}
}

class P2pLink(
	private val ctx: Context,
	private val tag: String,
	/** The Nearby endpoint id of a Hexy by its name, null when not linked by Nearby. */
	private val endpointOf: (String) -> String?,
	private val onFrame: (String, String) -> Unit,
	private val onUp: (String, String) -> Unit,
	private val onDown: (String) -> Unit,
) {
	companion object {
		const val PORT = 47613
		const val OWNER_IP = "192.168.49.1"
		/** The Nearby control text the owner sends the client: {"p2p":{"ssid":..,"pass":..}} */
		const val CONTROL_PREFIX = "{\"p2p\":"
	}

	private val manager: WifiP2pManager? = ctx.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
	private val channel: WifiP2pManager.Channel? = manager?.initialize(ctx, Looper.getMainLooper(), null)
	private val sockets = ConcurrentHashMap<String, Socket>()   // endpointId -> socket
	private val outs = ConcurrentHashMap<String, DataOutputStream>()
	@Volatile private var server: ServerSocket? = null
	@Volatile private var groupUp = false
	@Volatile var ssid: String = ""
		private set
	@Volatile var pass: String = ""
		private set
	@Volatile private var stopped = false

	fun available(): Boolean = manager != null && channel != null && Build.VERSION.SDK_INT >= 29

	fun has(endpointId: String): Boolean = outs.containsKey(endpointId)

	/** The group owner: make the group once (a name the clients are told), then listen. */
	@SuppressLint("MissingPermission")
	private val GROUP_TRIES = 6
	private val GROUP_RETRY_MS = 1500L

	fun ensureGroup(myName: String, then: () -> Unit) {
		if (!available()) { Log.w(tag, "p2p: not available on this phone"); return }
		if (groupUp) { then(); return }
		ssid = "DIRECT-hx-" + myName.takeLast(8)
		pass = "hexy-" + java.util.UUID.randomUUID().toString().replace("-", "").take(16)
		val cfg = WifiP2pConfig.Builder().setNetworkName(ssid).setPassphrase(pass).enablePersistentMode(false).build()
		manager!!.removeGroup(channel!!, object : WifiP2pManager.ActionListener {
			override fun onSuccess() { create(cfg, then) }
			override fun onFailure(reason: Int) { create(cfg, then) }
		})
	}

	@SuppressLint("MissingPermission")
	private fun create(cfg: WifiP2pConfig, then: () -> Unit, tries: Int = 0) {
		manager!!.createGroup(channel!!, cfg, object : WifiP2pManager.ActionListener {
			override fun onSuccess() {
				groupUp = true
				Log.i(tag, "p2p: group $ssid made (owner)")
				listen()
				then()
			}
			override fun onFailure(reason: Int) {
				// (b197 Fold: reason=2 BUSY on a fresh start, the link stayed on BLE) the framework
				// was still tearing the last group down: remove it again and retry, never give up silently
				Log.w(tag, "p2p: createGroup failed reason=$reason try=${tries + 1}")
				if (stopped || tries + 1 >= GROUP_TRIES) return
				Thread {
					Thread.sleep(GROUP_RETRY_MS)
					manager!!.removeGroup(channel!!, object : WifiP2pManager.ActionListener {
						override fun onSuccess() { create(cfg, then, tries + 1) }
						override fun onFailure(r: Int) { create(cfg, then, tries + 1) }
					})
				}.start()
			}
		})
	}

	/** The owner's listener on 192.168.49.1 only (the p2p interface's address). */
	private fun listen() {
		if (server != null) return
		Thread {
			var s: ServerSocket? = null
			for (i in 0 until 40) {
				try { s = ServerSocket(PORT, 8, InetAddress.getByName(OWNER_IP)); break } catch (e: IOException) { Thread.sleep(250) }
			}
			if (s == null) { Log.w(tag, "p2p: cannot listen on $OWNER_IP:$PORT"); return@Thread }
			server = s
			Log.i(tag, "p2p: listening on $OWNER_IP:$PORT iface=${ifaceOf(OWNER_IP)}")
			while (!stopped) {
				val c = try { s.accept() } catch (e: IOException) { break }
				Thread {
					try {
						val input = DataInputStream(c.getInputStream().buffered())
						val name = Frames.read(input) ?: return@Thread
						val ep = endpointOf(name)
						if (ep == null) { Log.w(tag, "p2p: a client not linked by Nearby ($name): closed"); c.close(); return@Thread }
						adopt(ep, c, input, ifaceOf(OWNER_IP))
					} catch (e: IOException) { try { c.close() } catch (_: IOException) {} }
				}.start()
			}
		}.start()
	}

	/** The client: join the owner's group, then connect from the p2p interface's own address. */
	@SuppressLint("MissingPermission")
	fun join(endpointId: String, myName: String, groupSsid: String, groupPass: String) {
		if (!available() || has(endpointId)) return
		val cfg = WifiP2pConfig.Builder().setNetworkName(groupSsid).setPassphrase(groupPass).build()
		manager!!.connect(channel!!, cfg, object : WifiP2pManager.ActionListener {
			override fun onSuccess() { connectSocket(endpointId, myName) }
			override fun onFailure(reason: Int) { Log.w(tag, "p2p: join $groupSsid failed reason=$reason") }
		})
	}

	private fun connectSocket(endpointId: String, myName: String) {
		Thread {
			for (i in 0 until 60) {
				if (stopped) return@Thread
				val local = p2pAddress()
				if (local != null) {
					try {
						val c = Socket()
						c.bind(InetSocketAddress(local, 0))  // never the router's interface
						c.connect(InetSocketAddress(OWNER_IP, PORT), 4000)
						val out = DataOutputStream(c.getOutputStream().buffered())
						Frames.write(out, myName)
						adopt(endpointId, c, DataInputStream(c.getInputStream().buffered()), ifaceOf(local.hostAddress ?: ""), out)
						return@Thread
					} catch (e: IOException) { /* the group's address may not be up yet */ }
				}
				Thread.sleep(500)
			}
			Log.w(tag, "p2p: no socket to the owner for $endpointId")
		}.start()
	}

	private fun adopt(endpointId: String, c: Socket, input: DataInputStream, iface: String, out0: DataOutputStream? = null) {
		val out = out0 ?: DataOutputStream(c.getOutputStream().buffered())
		sockets.put(endpointId, c)?.let { try { it.close() } catch (_: IOException) {} }
		outs[endpointId] = out
		onUp(endpointId, iface)
		Thread {
			try {
				while (!stopped) {
					val text = Frames.read(input) ?: break
					onFrame(endpointId, text)
				}
			} catch (e: IOException) { }
			drop(endpointId)
		}.start()
	}

	/** One frame to a Hexy over its socket; false when there is none (Nearby carries it). */
	fun send(endpointId: String, text: String): Boolean {
		val out = outs[endpointId] ?: return false
		return try { synchronized(out) { Frames.write(out, text) }; true } catch (e: Exception) { drop(endpointId); false }
	}

	fun drop(endpointId: String) {
		outs.remove(endpointId) ?: return
		sockets.remove(endpointId)?.let { try { it.close() } catch (_: IOException) {} }
		onDown(endpointId)
	}

	@SuppressLint("MissingPermission")
	fun stop() {
		stopped = true
		for (ep in outs.keys.toList()) drop(ep)
		try { server?.close() } catch (_: IOException) {}
		server = null
		if (groupUp && channel != null) manager?.removeGroup(channel, null)
		groupUp = false
	}

	/** The IPv4 address of this phone's p2p interface (p2p-*), null while there is none. */
	private fun p2pAddress(): Inet4Address? {
		for (ni in NetworkInterface.getNetworkInterfaces() ?: return null) {
			if (!ni.name.startsWith("p2p")) continue
			for (a in ni.inetAddresses) if (a is Inet4Address) return a
		}
		return null
	}

	private fun ifaceOf(ip: String): String {
		for (ni in NetworkInterface.getNetworkInterfaces() ?: return "?") {
			for (a in ni.inetAddresses) if (a.hostAddress == ip) return ni.name
		}
		return "?"
	}
}
