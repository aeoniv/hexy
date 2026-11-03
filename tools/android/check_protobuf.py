#!/usr/bin/env python3
"""check_protobuf.py -- ONE PROTOBUF, AND EVERY LIVE CALL INTO IT RESOLVES (gd6, build 756).

Build 756 died on both phones at Live:

    NoSuchMethodError: No virtual method build()Lcom/google/protobuf/Any;
      in class Lcom/google/protobuf/Any$Builder
      at HolisticLandmarker$HolisticLandmarkerOptions.convertToAnyProto

tasks-vision 0.10.26 was compiled against full-protobuf signatures while it
declares protobuf-javalite 4.26.1, whose Any$Builder only has the erased
build()Lcom/google/protobuf/GeneratedMessageLite;. The APK held one lite
protobuf; the call simply had no target. Gradle and D8 say nothing about it.

Two checks over every classes*.dex in the APK:

  1. FLAVOUR: com.google.protobuf comes from protobuf-javalite only. A class
     defined twice, or a full-runtime marker (Descriptors, GeneratedMessageV3,
     GeneratedMessage, DynamicMessage), is a FAIL.
  2. LINKAGE: every invoke whose target class is a com.google.protobuf class
     defined in the APK must find that method in the class or its supertypes,
     IF the calling method is reachable from the app's own code
     (com/ix64/...). Unreachable broken calls are listed as notes: tasks-core
     0.10.26's CalculatorProto Builder setters taking an Any.Builder carry the
     same broken call and nothing calls them.

Exit 0 = pass, 1 = fail, 2 = could not read.

    python tools/android/check_protobuf.py APK
"""
import struct
import sys
import zipfile

FULL_MARKERS = (
	"Lcom/google/protobuf/Descriptors;",
	"Lcom/google/protobuf/GeneratedMessageV3;",
	"Lcom/google/protobuf/GeneratedMessage;",
	"Lcom/google/protobuf/DynamicMessage;",
)
PB = "Lcom/google/protobuf/"
# java.lang.Object is outside the APK yet every chain ends there; anything
# else outside (android.*, java.util.*) is taken on trust.
OBJECT = {"hashCode", "equals", "toString", "getClass", "clone", "finalize",
	"notify", "notifyAll", "wait"}
ROOT = "Lcom/ix64/"

# Code-unit width of each opcode (dex format); payloads handled at nop.
W = [1] * 256
for o, w in ((0x02, 2), (0x03, 3), (0x05, 2), (0x06, 3), (0x08, 2), (0x09, 3), (0x13, 2),
		(0x14, 3), (0x15, 2), (0x16, 2), (0x17, 3), (0x18, 5), (0x19, 2), (0x1a, 2), (0x1b, 3),
		(0x1c, 2), (0x1f, 2), (0x20, 2), (0x22, 2), (0x23, 2), (0x24, 3), (0x25, 3), (0x26, 3),
		(0x29, 2), (0x2a, 3), (0xfa, 4), (0xfb, 4), (0xfc, 3), (0xfd, 3), (0xfe, 2), (0xff, 2)):
	W[o] = w
for r, w in (((0x2b, 0x2c), 3), ((0x2d, 0x3d), 2), ((0x44, 0x6d), 2), ((0x6e, 0x72), 3),
		((0x74, 0x78), 3), ((0x90, 0xaf), 2), ((0xd0, 0xe2), 2)):
	for o in range(r[0], r[1] + 1):
		W[o] = w
INVOKE = set(range(0x6e, 0x73)) | set(range(0x74, 0x79))
# invoke-virtual / -interface (and /range): dispatched on the receiver's class.
VIRTUAL = {0x6e, 0x72, 0x74, 0x78}
NEW_INSTANCE = 0x22


def uleb(b, o):
	v = 0
	s = 0
	while True:
		x = b[o]
		o += 1
		v |= (x & 0x7f) << s
		if x < 0x80:
			return v, o
		s += 7


class Dex:
	def __init__(self, b):
		self.b = b
		u = lambda o: struct.unpack_from("<I", b, o)[0]
		n_str, o_str = u(0x38), u(0x3c)
		n_typ, o_typ = u(0x40), u(0x44)
		o_pro = u(0x4c)
		n_mth, o_mth = u(0x58), u(0x5c)
		n_cls, o_cls = u(0x60), u(0x64)
		self._s = {}
		self.str_off = [u(o_str + 4 * i) for i in range(n_str)]
		self.types = [self.s(u(o_typ + 4 * i)) for i in range(n_typ)]
		self.o_pro = o_pro
		self._p = {}
		self.methods = []
		for i in range(n_mth):
			c, p, n = struct.unpack_from("<HHI", b, o_mth + 8 * i)
			self.methods.append((self.types[c], self.s(n), p))
		self.classes = []
		for i in range(n_cls):
			c, _a, sup, ifs, _src, _ann, data, _sv = struct.unpack_from("<8I", b, o_cls + 32 * i)
			self.classes.append((self.types[c], None if sup == 0xffffffff else self.types[sup],
				self.tlist(ifs), data))

	def s(self, i):
		if i not in self._s:
			o = self.str_off[i]
			_, o = uleb(self.b, o)
			e = self.b.index(b"\0", o)
			self._s[i] = self.b[o:e].decode("utf8", "replace")
		return self._s[i]

	def tlist(self, off):
		if not off:
			return []
		n = struct.unpack_from("<I", self.b, off)[0]
		return [self.types[x] for x in struct.unpack_from("<%dH" % n, self.b, off + 4)]

	def proto(self, i):
		if i not in self._p:
			_sh, ret, par = struct.unpack_from("<III", self.b, self.o_pro + 12 * i)
			self._p[i] = "(" + "".join(self.tlist(par)) + ")" + self.types[ret]
		return self._p[i]

	def mref(self, i):
		c, n, p = self.methods[i]
		return (c, n, self.proto(p))

	def class_methods(self, data):
		"""(method key, code_off) for each defined method."""
		if not data:
			return
		b = self.b
		o = data
		sf, o = uleb(b, o)
		inf, o = uleb(b, o)
		dm, o = uleb(b, o)
		vm, o = uleb(b, o)
		for _ in range(sf + inf):
			_, o = uleb(b, o)
			_, o = uleb(b, o)
		for cnt in (dm, vm):
			idx = 0
			for _ in range(cnt):
				d, o = uleb(b, o)
				_, o = uleb(b, o)
				code, o = uleb(b, o)
				idx += d
				yield self.mref(idx), code

	def invokes(self, code):
		if not code:
			return
		b = self.b
		n = struct.unpack_from("<I", b, code + 12)[0]
		base = code + 16
		pc = 0
		while pc < n:
			unit = struct.unpack_from("<H", b, base + 2 * pc)[0]
			op = unit & 0xff
			if op == 0 and unit in (0x100, 0x200, 0x300):
				size = struct.unpack_from("<H", b, base + 2 * pc + 2)[0]
				if unit == 0x100:
					pc += size * 2 + 4
				elif unit == 0x200:
					pc += size * 4 + 2
				else:
					sz = struct.unpack_from("<I", b, base + 2 * pc + 4)[0]
					pc += (size * sz + 1) // 2 + 4
				continue
			if op in INVOKE:
				yield (op in VIRTUAL, self.mref(struct.unpack_from("<H", b, base + 2 * pc + 2)[0]))
			elif op == NEW_INSTANCE:
				yield (None, self.types[struct.unpack_from("<H", b, base + 2 * pc + 2)[0]])
			pc += W[op]


def scan(apk):
	z = zipfile.ZipFile(apk)
	dexes = [Dex(z.read(n)) for n in sorted(z.namelist())
		if n.startswith("classes") and n.endswith(".dex")]
	sup = {}
	ifs = {}
	defined = {}
	calls = {}
	twice = []
	for d in dexes:
		for cls, s, i, data in d.classes:
			if cls in sup:
				twice.append(cls)
			sup[cls] = s
			ifs[cls] = i
			for key, code in d.class_methods(data):
				defined.setdefault(cls, set()).add(key[1:])
				calls[key] = list(d.invokes(code))
	return sup, ifs, defined, calls, twice


def resolves(c, nm, sup, ifs, defined, seen=None):
	"""True when (name, proto) is defined on c or a supertype, or the chain leaves the APK."""
	seen = seen if seen is not None else set()
	if c in seen:
		return False
	seen.add(c)
	if c == "Ljava/lang/Object;":
		return nm[0] in OBJECT
	if c not in sup:
		# A framework type (Cloneable, Serializable, ...) cannot declare a
		# method whose signature names a protobuf type.
		return PB not in nm[1]
	if nm in defined.get(c, ()):
		return True
	for t in ([sup[c]] if sup[c] else []) + ifs.get(c, []):
		if resolves(t, nm, sup, ifs, defined, seen):
			return True
	return False


def main(argv):
	if len(argv) != 2:
		print(__doc__.strip().splitlines()[-1].strip())
		return 2
	try:
		sup, ifs, defined, calls, twice = scan(argv[1])
	except (OSError, zipfile.BadZipFile, struct.error, ValueError) as e:
		print("check_protobuf: cannot read %s: %s" % (argv[1], e))
		return 2
	fails = []
	pb = [c for c in sup if c.startswith(PB)]
	if not pb:
		print("check_protobuf: no com.google.protobuf in the APK")
	for c in twice:
		if c.startswith(PB):
			fails.append("defined twice: %s" % c)
	for m in FULL_MARKERS:
		if m in sup:
			fails.append("full protobuf-java in the APK (%s); only protobuf-javalite may ship" % m)
	# Reachability from the app's own code; virtual calls reach the same
	# (name, proto) on every subtype of the named class.
	# RAPID TYPE ANALYSIS from the app's own code: a static or direct call
	# reaches the method it names (or the supertype that defines it); a
	# virtual call reaches an override only on a class some reachable code
	# instantiates. Without the second rule every TaskOptions subclass would
	# look live, HolisticLandmarkerOptions with them, once nothing builds it.
	by_np = {}
	for k in calls:
		by_np.setdefault((k[1], k[2]), []).append(k[0])
	anc = {}

	def ancestors(c):
		if c not in anc:
			anc[c] = {c}
			for t in ([sup[c]] if sup.get(c) else []) + ifs.get(c, []):
				anc[c] |= ancestors(t)
		return anc[c]

	sys.setrecursionlimit(20000)
	live = set()        # instantiated classes and every supertype of one
	reach = set()
	virt = {}           # (n, p) -> named receiver classes seen
	stack = [k for k in calls if k[0].startswith(ROOT)]
	for c in sup:
		if c.startswith(ROOT):
			live |= ancestors(c)

	def enter(k):
		if k in calls and k not in reach:
			stack.append(k)

	def exact(c, n, p):
		x = c
		while x:
			if (x, n, p) in calls:
				return enter((x, n, p))
			x = sup.get(x)

	while True:
		while stack:
			k = stack.pop()
			if k in reach:
				continue
			reach.add(k)
			enter((k[0], "<clinit>", "()V"))
			for v, t in calls.get(k, ()):
				if v is None:
					if t in sup and t not in live:
						live |= ancestors(t)
					enter((t, "<clinit>", "()V"))
					continue
				c, n, p = t
				enter((c, "<clinit>", "()V"))
				if not v:
					exact(c, n, p)
				else:
					virt.setdefault((n, p), set()).add(c)
		# Dispatch every virtual call onto the instantiated classes; repeat
		# until no new method is reached.
		for (n, p), named in virt.items():
			for x in by_np.get((n, p), ()):
				if (x, n, p) in reach or x not in live:
					continue
				mine = ancestors(x)
				if any(c in mine or x in ancestors(c) for c in named):
					stack.append((x, n, p))
		if not stack:
			break
	broken = 0
	for k, ts in calls.items():
		for v, t in ts:
			if v is None:
				continue
			c, n, p = t
			if not c.startswith(PB) or c not in sup:
				continue
			if resolves(c, (n, p), sup, ifs, defined):
				continue
			line = "%s->%s%s called from %s->%s%s" % (c, n, p, k[0], k[1], k[2])
			if k in reach:
				fails.append("no such method: " + line)
			else:
				broken += 1
				print("check_protobuf: note (unreachable) " + line)
	print("check_protobuf: %d protobuf classes, %d methods reachable from %s, %d unreachable broken calls"
		% (len(pb), len(reach), ROOT, broken))
	for f in fails:
		print("check_protobuf: FAIL " + f)
	if fails:
		return 1
	print("check_protobuf: PASS one protobuf-javalite, every reachable call into it resolves")
	return 0


if __name__ == "__main__":
	sys.exit(main(sys.argv))
