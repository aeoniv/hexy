extends RefCounted
## (b205a3, owner: "show one line only, the newest") the floating room keeps the newest n plain Hexy
## lines (newest = the latest to arrive, then the latest in order); a card, a chip row and a person's
## line are not Hexy's words and stay. Loaded lazily by chat_room.gd.


static func pick(items: Array[Dictionary], seen: Dictionary, n: int) -> Array[Dictionary]:
	var plain_at: Array = []  # [arrived ms, index]
	for i in range(items.size()):
		var b: Dictionary = items[i].bubble
		if String(b.get("side", "")) == "hexy" and not bool(b.get("them", false)) and String(b.get("text", "")) != "" 				and not bool(b.get("fold", false)) and not String(b.get("id", "")).begins_with("card:"):
			plain_at.append([int(seen.get(String(b.get("id", "")), 0)), i])
	if plain_at.size() <= n:
		return items
	plain_at.sort_custom(func(x, y): return x[0] > y[0] or (x[0] == y[0] and x[1] > y[1]))
	var drop: Dictionary = {}
	for k in range(n, plain_at.size()):
		drop[int(plain_at[k][1])] = true
	var out: Array[Dictionary] = []
	for i in range(items.size()):
		if not drop.has(i):
			out.append(items[i])
	return out
