class_name Spine
extends RefCounted
## One vocabulary for the six faces and core. Constants only; every layer may read it.

## Owner order; home and map are shells, never faces.
const FACES: Dictionary = {
	"live": {"state": 2, "name": "Live"},
	"connect": {"state": 5, "name": "Connect"},
	"teach": {"state": 3, "name": "Teach"},
	"learn": {"state": 4, "name": "Learn"},
	"share": {"state": 6, "name": "Share"},
	"reflect": {"state": 7, "name": "Reflect"},
}
const FACE_KEYS: PackedStringArray = ["live", "connect", "teach", "learn", "share", "reflect"]
const FACE_LIVE: String = "live"
const FACE_CONNECT: String = "connect"
const FACE_TEACH: String = "teach"
const FACE_LEARN: String = "learn"
const FACE_SHARE: String = "share"
const FACE_REFLECT: String = "reflect"
const FACE_RING: Array[int] = [FACES.live.state, FACES.connect.state, FACES.teach.state, FACES.learn.state, FACES.share.state, FACES.reflect.state]
const SHELLS: Dictionary = {"home": 1, "map": 8}
## State slots preserve the existing drawings and saved navigation.
const STATE_FACE_KEYS: PackedStringArray = ["live", "teach", "learn", "connect", "share", "reflect"]
const STATE_FACE_NAMES: PackedStringArray = ["Live", "Teach", "Learn", "Connect", "Share", "Reflect"]
const STATES: Array[Dictionary] = [
	{"n": 1, "key": "hexy", "name": "Hexy", "jump": "01 Hexy", "line": "one thing today",
		"how": "Loop step: tick → needs decay → moving line k → I Ching (X, k) → Qwen ask → act sensed by add-on → need_k restored → line flips → d recomputed → journal event.",
		"card": {"kind": "ask", "accept": "Do it", "dismiss": "Later"}},
	{"n": 2, "key": "live", "name": "Live · Add-ons", "jump": "02 Live", "line": "the six ways to move a line",
		"how": "Live = the six add-ons: each tick every granted add-on samples once (addons.gd → Senses.sample), the signal is compared with θ_i to give human line i (H); a tile shows the real reading and the need it serves; an ungranted add-on is dashed and its line reads absent, never yin by default; Allow all lives on 01; a denied tile reads 'denied: open Settings'; an empty line offers + install from a Hexy near (06).",
		"card": {"kind": "hold", "accept": "Keep going", "dismiss": "Stop"}},
	{"n": 3, "key": "teach", "name": "Teach", "jump": "03 Teach", "line": "a recorded way to restore a line (bring its need back above 0.5)",
		"how": "Teach = replay a skill that closes a line: FlySkillMemory holds the KC code per step; live window embedded the same way; s = PAM − PPL1; step passes at s ≥ 0.7 for 2 s. No skill for this line → 'nothing taught yet' with a jump to Learn. No pack → UNAVAILABLE.",
		"card": {"kind": "step", "accept": "Done", "dismiss": "Skip"}},
	{"n": 4, "key": "learn", "name": "Learn", "jump": "04 Learn", "line": "show me a way to restore a line",
		"how": "Learn = record a way to restore a line: pick the need, do it, pauses cut steps, Save projects each step into a KC code, names it, rewards it (PAM). The skill is tagged with the need it serves.",
		"card": {"kind": "name", "accept": "Save", "dismiss": "Discard"}},
	{"n": 5, "key": "connect", "name": "Connect", "jump": "05 Connect", "line": "Hexys near, on Q6",
		"how": "The calcium radar: the ring attractor of Hexy's brain model gives the heading (bump on 8 rim wedges + needle). Peers heard on the mesh are blips at their bearing and proximity ring (touch 0.30 / room 0.56 / far 0.82).",
		"card": {"kind": "person", "accept": "", "dismiss": "×"}},
	{"n": 6, "key": "share", "name": "Share", "jump": "06 Share", "line": "give a way to restore a line",
		"how": "Share = one record or add-on over one link. Pick item + Hexy, Send signs an event (journal), mesh carries it, pending → delivered on receipt.",
		"card": {"kind": "offer", "accept": "Send", "dismiss": "Keep"}},
	{"n": 7, "key": "reflect", "name": "Reflect · I Ching", "jump": "07 Reflect", "line": "explore Q6",
		"how": " Reflect shows the hexagram and its changing lines. The person can tell Hexy what a moment meant; the reading is stored on the event and travels when shared.",
		"card": {"kind": "why", "accept": "Tell", "dismiss": "×"}},
	{"n": 8, "key": "out", "name": "Out · Config", "jump": "08 Out", "line": "alignment",
		"how": "Leave with something. Config: switches, export a record, close.",
		"card": {"kind": "choice", "accept": "Keep", "dismiss": "Reset"}},
]

## Empty permission means no single Android runtime permission; people uses the mesh grants.
const SENSES: Dictionary = {
	"sight": {"permission": "android.permission.CAMERA", "consent": "vision"},
	"sound": {"permission": "android.permission.RECORD_AUDIO", "consent": "voice"},
	"body": {"permission": "", "consent": "body"},
	"place": {"permission": "android.permission.ACCESS_COARSE_LOCATION", "consent": "place"},
	"people": {"permission": "", "consent": "agent"},
	"prompt": {"permission": "", "consent": "agent"},
}
const SENSE_KEYS: PackedStringArray = ["sight", "sound", "body", "place", "people", "prompt"]
const SENSE_SIGHT: String = "sight"
const SENSE_SOUND: String = "sound"
const SENSE_BODY: String = "body"
const SENSE_PLACE: String = "place"
const SENSE_PEOPLE: String = "people"
const SENSE_PROMPT: String = "prompt"
## Activity doors and the sense each needs. No built-in add-on gate.
const DOORS: Dictionary = {
	"chat": {"face": "connect", "sense": "prompt"},
	"match": {"face": "connect", "sense": "people"},
	"pay": {"face": "share", "sense": "people"},
	"rhythm": {"face": "share", "sense": "body"},
	"song": {"face": "share", "sense": "sound"},
	"shot": {"face": "share", "sense": "sight"},
}
const DOOR_KEYS: PackedStringArray = ["chat", "match", "pay", "rhythm", "song", "shot"]
const DOOR_CHAT: String = "chat"
const DOOR_MATCH: String = "match"
const DOOR_PAY: String = "pay"
const DOOR_RHYTHM: String = "rhythm"
const DOOR_SONG: String = "song"
const DOOR_SHOT: String = "shot"
const TOGETHER: PackedStringArray = ["rhythm", "song", "shot"]
## Two direct phones are enough to share time in a room.
const ROOM_MIN_MEMBERS: int = 2
## A company gathering still needs three phones; a pair alone is a link.
const GATHER_MIN_MEMBERS: int = 3
## Hardware ports behind the unchanged pattern honeycomb, distinct from activity doors.
const PATTERN_PORTS: PackedStringArray = ["chat", "audio", "vision", "movement", "payment", "people"]
const PATTERN_SOURCE: Dictionary = {"chat": "prompt", "audio": "sound", "vision": "sight", "movement": "body", "payment": "", "people": "people"}
const SENSE_PORT: Dictionary = {"sound": "audio", "body": "movement", "sight": "vision", "prompt": "chat", "people": "people"}
const PORTS: Dictionary = {"eye": "sight", "barometer": "place", "gps": "place", "mesh": "people", "peer_bearing": "people", "wifi_csi": "people", "wifi": "people"}
const PORT_PERMISSION: Dictionary = {"eye": "sight", "gps": "place", "mesh": "people"}

## A line has one id, a human label and a chemical.
## body_chemical preserves the existing Body wire slots, including its older calm/heading mapping.
const LINES: Array[Dictionary] = [
	{"key": "reward", "body_chemical": "dopamine", "label": "body", "title": "Body", "need": "reward", "chemical": "DA", "chemistry": "dopamine", "act": "practise a skill, or learn a new one", "sources": ["body", "sound"]},
	{"key": "seeking", "body_chemical": "npf", "label": "food", "title": "Food", "need": "seeking", "chemical": "NPF", "chemistry": "NPF", "act": "go somewhere new", "sources": ["place"]},
	{"key": "arousal", "body_chemical": "octopamine", "label": "breath", "title": "Breath", "need": "arousal", "chemical": "OA", "chemistry": "octopamine", "act": "move", "sources": ["body"]},
	{"key": "calm", "body_chemical": "gaba", "label": "rest", "title": "Rest", "need": "calm", "chemical": "5-HT", "chemistry": "serotonin", "act": "rest", "sources": ["body"]},
	{"key": "heading", "body_chemical": "serotonin", "label": "focus", "title": "Focus", "need": "heading", "chemical": "ACh", "chemistry": "acetylcholine", "act": "keep one direction for a while", "sources": ["body"]},
	{"key": "company", "body_chemical": "fruitless", "label": "connection", "title": "Connection", "need": "company", "chemical": "Fru", "chemistry": "fruitless", "act": "meet a Hexy, or teach one", "sources": ["people"]},
]
const LINE_IDS: Array[String] = [LINES[0]["key"], LINES[1]["key"], LINES[2]["key"], LINES[3]["key"], LINES[4]["key"], LINES[5]["key"]]
const LINE_LABELS: Array[String] = [LINES[0]["label"], LINES[1]["label"], LINES[2]["label"], LINES[3]["label"], LINES[4]["label"], LINES[5]["label"]]
const LINE_TITLES: Array[String] = [LINES[0]["title"], LINES[1]["title"], LINES[2]["title"], LINES[3]["title"], LINES[4]["title"], LINES[5]["title"]]
const CHEMISTRY: PackedStringArray = [LINES[0]["chemical"], LINES[1]["chemical"], LINES[2]["chemical"], LINES[3]["chemical"], LINES[4]["chemical"], LINES[5]["chemical"]]
const LINE_REWARD: String = "reward"
const LINE_SEEKING: String = "seeking"
const LINE_AROUSAL: String = "arousal"
const LINE_CALM: String = "calm"
const LINE_HEADING: String = "heading"
const LINE_COMPANY: String = "company"
const LABEL_BODY: String = "body"
const LABEL_FOOD: String = "food"
const LABEL_BREATH: String = "breath"
const LABEL_REST: String = "rest"
const LABEL_FOCUS: String = "focus"
const LABEL_CONNECTION: String = "connection"

## Every public action has exactly one owner.
const ACTS: Dictionary = {
	"skill_request": "share",
	"skill_confirm": "share",
	"skill_refuse": "share",
	"skill_retry": "share",
	"allow_all": "core",
	"learn_record_start": "learn",
	"learn_record_pause": "learn",
	"learn_record_resume": "learn",
	"learn_record_finish": "learn",
	"learn_record_save": "learn",
	"learn_record_discard": "learn",
	"teach_practice_start": "teach",
	"teach_practice_done": "teach",
	"teach_practice_skip": "teach",
	"match_tap": "connect",
	"share_send": "share",
	"share_keep": "share",
	"share_refuse": "share",
	"download": "live",
	"setting_set": "core",
	"prompt": "core",
	"map_close": "core",
	"open_settings": "core",
	"cast": "reflect",
	"birth_set": "learn",
	"act_start": "share",
	"act_join": "share",
	"act_leave": "share",
	"act_stop": "share",
	"song_pause": "share",
	"song_resume": "share",
	"addon_install_file": "live",
	"addon_request": "live",
	"addon_install_accept": "live",
	"together_chat": "connect",
	"chat_leave": "connect",
	"range_retry": "connect",
	"body_sense": "live",
	"skill_bind": "learn",
	"skill_answer": "learn",
	"quiet_set": "learn",
	"learn_try": "learn",
	"skill_toggle": "learn",
	"skill_forget": "learn",
	"social_save": "learn",
	"social_answer": "learn",
	"place_precise": "learn",
}
const ACT_IDS: PackedStringArray = ["skill_request", "skill_confirm", "skill_refuse", "skill_retry", "allow_all", "learn_record_start", "learn_record_pause", "learn_record_resume", "learn_record_finish", "learn_record_save", "learn_record_discard", "teach_practice_start", "teach_practice_done", "teach_practice_skip", "match_tap", "share_send", "share_keep", "share_refuse", "download", "setting_set", "prompt", "map_close", "open_settings", "cast", "birth_set", "act_start", "act_join", "act_leave", "act_stop", "song_pause", "song_resume", "addon_install_file", "addon_request", "addon_install_accept", "together_chat", "chat_leave", "range_retry", "body_sense", "skill_bind", "skill_answer", "quiet_set", "learn_try", "skill_toggle", "skill_forget", "social_save", "social_answer", "place_precise"]
const ACT_SKILL_REQUEST: String = "skill_request"
const ACT_SKILL_CONFIRM: String = "skill_confirm"
const ACT_SKILL_REFUSE: String = "skill_refuse"
const ACT_SKILL_RETRY: String = "skill_retry"
const ACT_ALLOW_ALL: String = "allow_all"
const ACT_LEARN_RECORD_START: String = "learn_record_start"
const ACT_LEARN_RECORD_PAUSE: String = "learn_record_pause"
const ACT_LEARN_RECORD_RESUME: String = "learn_record_resume"
const ACT_LEARN_RECORD_FINISH: String = "learn_record_finish"
const ACT_LEARN_RECORD_SAVE: String = "learn_record_save"
const ACT_LEARN_RECORD_DISCARD: String = "learn_record_discard"
const ACT_TEACH_PRACTICE_START: String = "teach_practice_start"
const ACT_TEACH_PRACTICE_DONE: String = "teach_practice_done"
const ACT_TEACH_PRACTICE_SKIP: String = "teach_practice_skip"
const ACT_MATCH_TAP: String = "match_tap"
const ACT_SHARE_SEND: String = "share_send"
const ACT_SHARE_KEEP: String = "share_keep"
const ACT_SHARE_REFUSE: String = "share_refuse"
const ACT_DOWNLOAD: String = "download"
const ACT_SETTING_SET: String = "setting_set"
const ACT_PROMPT: String = "prompt"
const ACT_MAP_CLOSE: String = "map_close"
const ACT_OPEN_SETTINGS: String = "open_settings"
const ACT_CAST: String = "cast"
const ACT_BIRTH_SET: String = "birth_set"
const ACT_ACT_START: String = "act_start"
const ACT_ACT_JOIN: String = "act_join"
const ACT_ACT_LEAVE: String = "act_leave"
const ACT_ACT_STOP: String = "act_stop"
const ACT_SONG_PAUSE: String = "song_pause"
const ACT_SONG_RESUME: String = "song_resume"
const ACT_ADDON_INSTALL_FILE: String = "addon_install_file"
const ACT_ADDON_REQUEST: String = "addon_request"
const ACT_ADDON_INSTALL_ACCEPT: String = "addon_install_accept"
const ACT_TOGETHER_CHAT: String = "together_chat"
const ACT_CHAT_LEAVE: String = "chat_leave"
## (connect refactor, build 114) the meeting's distance asked again ("too noisy, retry").
const ACT_RANGE_RETRY: String = "range_retry"
## (lb1) Live: the front-camera body sense, on or off (one handle).
const ACT_BODY_SENSE: String = "body_sense"
## (gd3) what a saved skill triggers when Hexy sees it, and the person's yes / no to "Wave? -> rhythm".
const ACT_SKILL_BIND: String = "skill_bind"
const ACT_SKILL_ANSWER: String = "skill_answer"
## (gd4) Hexy quiet: on (a skill bound to quiet, its state) or off (its exit, [loud], again).
const ACT_QUIET_SET: String = "quiet_set"
## (gd5) the sense card's rule builder: one try armed, a rule on / off, a rule forgotten.
const ACT_LEARN_TRY: String = "learn_try"
const ACT_SKILL_TOGGLE: String = "skill_toggle"
const ACT_SKILL_FORGET: String = "skill_forget"
const ACT_SOCIAL_SAVE: String = "social_save"
const ACT_SOCIAL_ANSWER: String = "social_answer"
const ACT_PLACE_PRECISE: String = "place_precise"
const OUTS: Array[String] = ["speaker", "screen", "haptic", "radio"]
const OUT_SPEAKER: String = "speaker"
const OUT_SCREEN: String = "screen"
const OUT_HAPTIC: String = "haptic"
const OUT_RADIO: String = "radio"

## Wire discriminators and topics keep their bytes.
const RADIO: Dictionary = {
	"topic_act": "/act",
	"rhythm": "rhythm",
	"song": "song",
	"shot": "shot",
	"addon_agree": "addon_agree",
	"addon": "addon",
	"chat": "chat",
	"duet_session": "duet_session",
	"match_wish": "match_wish",
	"match_challenge": "match_challenge",
	"match_figure": "match_figure",
	"match_birth_missing": "match_birth_missing",
	"k6": "k6",
	"mesh_link": "mesh_link",
	"topic_sense": "/sense",
	"topic_body": "/body",
	"topic_phase": "/phase",
	"track_offer": "track_offer",
	"track_want": "track_want",
	"track_chunk": "track_chunk",
	"wmn6": "wmn6",
	"wmn6skill": "wmn6skill",
	"wmn6hist": "wmn6hist",
	"wmn6wallet": "wmn6wallet",
	"wmn6chat": "wmn6chat",
	"sense": "sense",
	"body": "body",
	"phase": "phase",
	"act": "act",
	"wmn_room_clock_1": "wmn-room-clock/1",
	"coin": "coin",
	"skill": "skill",
	"match": "match",
	"piece": "piece",
	"hist": "hist",
	"mesh": "mesh",
	"act_start": "act_start",
	"act_join": "act_join",
	"act_leave": "act_leave",
	"act_stop": "act_stop",
	"ack": "ack",
	"act_report": "act_report",
	"end": "end",
	"give": "give",
	"skill_ask": "skill_ask",
	"skill_meta": "skill_meta",
	"skill_piece": "skill_piece",
	"skill_piece_ask": "skill_piece_ask",
	"skill_recognised": "skill_recognised",
	"skill_recognised_ack": "skill_recognised_ack",
	"skill_refused": "skill_refused",
	"skill_refused_ack": "skill_refused_ack",
	"song_cue": "song_cue",
	"song_flip": "song_flip",
	"song_ready": "song_ready",
	"song_fail": "song_fail",
	"sum": "sum",
	"wallet_give": "wallet_give",
	"wallet_sum": "wallet_sum",
	"wallet_want": "wallet_want",
	"want": "want",
	## (lb1) Live's body summary to a linked near Hexy: two words, a confidence, the instant.
	"body_read": "body_read",
	## (gd6) one recognition told to a linked near Hexy: the together coin's match.
	"together_seen": "together_seen",
}
