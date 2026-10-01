extends RefCounted
## TEST SUPPORT ONLY -- never under scripts/. A stand-in name embedder: a
## stable vector seeded from the name's own bytes, a hash, not an embedding,
## and never called a meaning. It is the generator the frozen SkillLesson
## carried as `synthetic_name_vector` and fell back to when no embedder was
## attached; the ported lesson keeps a name under NO vector instead
## (MnnRuntime.embed() answers empty off device), so the tests that relied on
## the hash vectors hand this in through `attach_embedder()`.

const NAME_VECTOR_DIM := 768  # SkillLesson.NAME_VECTOR_DIM


static func synthetic_name_vector(name: String, dim: int = NAME_VECTOR_DIM) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name.to_lower().strip_edges())
	var v := PackedFloat32Array()
	v.resize(dim)
	for i in range(dim):
		v[i] = rng.randfn(0.0, 1.0)
	return v


func embed(text: String) -> PackedFloat32Array:
	return synthetic_name_vector(text)
