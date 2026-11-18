---
type: "query"
date: "2026-10-11T01:40:51.033942+00:00"
question: "How do the six biological lines (D31) work in FlyWire connectome, and how do PAM/PPL1 dopamine clusters separate reward from punishment in FlySkillMemory?"
contributor: "graphify"
outcome: "useful"
source_nodes: ["FlyWire Six Sensory/Readout Lines (D31)", "ffbrain-flywire-v2 Brain Pack", "Ellipsoid Body Azimuth Wedge Mapping"]
---

# Q: How do the six biological lines (D31) work in FlyWire connectome, and how do PAM/PPL1 dopamine clusters separate reward from punishment in FlySkillMemory?

## Answer

Expanded from original query via vocab: ['line', 'lines', 'heading', 'stimulus', 'readout', 'memory', 'skill', 'connectome', 'level'].

Traversal of tools/flywire/README.md and line_probe.py reveals the biological architecture of the Six Lines (D31, bottom to top):
1. Line 1: Reward (Dopamine, 323 cells) - Encompasses 307 PAM (appetitive) and 16 PPL1 (aversive) DAN cells. In the connectome pack, the raw reward line reads pooled dopaminergic activity. Driving punishment (PPL1) raises the raw line by +0.0991. Signed valence (Valence = PAM - PPL1) is calculated independently in FlySkillMemory.
2. Line 2: Seeking (NPF, 31 cells) - 31 hDeltaK cells simulated as acetylcholine based on Wolff et al. 2024 EASI-FISH.
3. Line 3: Arousal (Octopamine, 64 cells) - EL and OA-ASM cells acting as modulators.
4. Line 4: Calm (Serotonin, 83 cells) - 5-HT/CSD serotonergic neurons.
5. Line 5: Heading (Acetylcholine, 51 cells) - The EPG central complex compass ring across 8 azimuth wedges.
6. Line 6: Company (Fruitless, 44 cells) - Antennal lobe projection neurons for pheromone glomeruli (cVA, Or47b, Or88a).
7. LINE_TO_BASE Guard: The 4 new sensory lines act as readouts only (LINE_TO_BASE = False), preserving the stability of the core brain.

## Outcome

- Signal: useful

## Source Nodes

- FlyWire Six Sensory/Readout Lines (D31)
- ffbrain-flywire-v2 Brain Pack
- Ellipsoid Body Azimuth Wedge Mapping