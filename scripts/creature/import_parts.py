"""Decode original compact ArrayMesh positions for CPU-readable Godot resources.
Run from the worktree: python scripts/creature/import_parts.py
The original files stay byte-identical; Godot imports these Resources for export.
"""
from pathlib import Path
import base64
import hashlib
import re
import struct

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / "assets/creature/parts"
DEST.mkdir(parents=True, exist_ok=True)
for source in sorted((ROOT / "scenes/creature/parts").glob("*.tres")):
    text = source.read_text(encoding="utf-8")
    bounds = [float(v) for v in re.search(r"AABB\((.*?)\)", text)[1].split(",")]
    def packed(key):
        return base64.b64decode(re.search('"' + key + r'": PackedByteArray\("(.*?)"\)', text)[1])
    vertex_data = packed("vertex_data")
    index_data = packed("index_data")
    assert len(vertex_data) == 14 * 8 and len(index_data) == 72 * 2
    vertices = []
    for offset in range(0, len(vertex_data), 8):
        raw = struct.unpack_from("<4H", vertex_data, offset)
        vertices.extend(bounds[i] + raw[i] / 65535 * bounds[i + 3] for i in range(3))
    indices = struct.unpack("<72H", index_data)
    result = '[gd_resource type="Resource" load_steps=2 format=3]\n\n'
    result += '[ext_resource type="Script" path="res://scripts/creature/cell_data.gd" id="1"]\n\n'
    result += '[resource]\nscript = ExtResource("1")\n'
    result += 'vertices = PackedVector3Array(' + ', '.join(format(v, '.12g') for v in vertices) + ')\n'
    result += 'indices = PackedInt32Array(' + ', '.join(map(str, indices)) + ')\n'
    result += 'source_sha256 = "' + hashlib.sha256(source.read_bytes()).hexdigest() + '"\n'
    (DEST / source.name).write_text(result, encoding="utf-8")
