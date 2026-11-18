---
type: "query"
date: "2026-10-11T01:43:00.188834+00:00"
question: "How does the I Ching 64-hexagram mapping on Q6 work, and how do the six biological lines project into Hexy's figures and oracle states?"
contributor: "graphify"
outcome: "useful"
source_nodes: ["Q6", "IxMnn", "Q6 Connectome State & Figure Engine"]
---

# Q: How does the I Ching 64-hexagram mapping on Q6 work, and how do the six biological lines project into Hexy's figures and oracle states?

## Answer

Expanded from original query via vocab: ['hexagram', 'oracle', 'figure', 'anchor', 'argmax', 'neighbour', 'fwht', 'popcount', 'prior', 'line', 'lines', 'state', 'judge', 'best'].

Traversal of Q6 core (android_plugin/ixmnn/src/main/cpp/q6/q6.hpp, q6.cpp) and IxMnn bridges:
1. 6-Cube Topology (Q6): The 6 biological lines (reward, seeking, arousal, calm, heading, company) map to the 6 orthogonal axes of a 6-dimensional Boolean hypercube (Q6, 2^6 = 64 vertices, representing the 64 I Ching hexagrams / figures).
2. FWHT Spectral Engine: q6.cpp executes a Fast Walsh-Hadamard Transform (fwht) to evaluate hypercube Fourier spectra across all 64 states in O(n 2^n) time, computing the probability distribution p over the 64 figures.
3. Injection & Line Sign: .inject() receives analog inputs from the six lines, and lineSign() converts them into dimensional potentials across the cube.
4. Argmax, Tension & Best Neighbour:
   - .argmax() extracts the dominant vertex (the active hexagram figure).
   - .bestNeighbour() finds the 1-bit Hamming neighbor (popcount == 1) with highest probability gradient (the mutating line / moving line).
   - .tension() measures dynamic strain between sensory inputs and current figure equilibrium.
   - .anchor() identifies the long-term stable attractor.

## Outcome

- Signal: useful

## Source Nodes

- Q6
- IxMnn
- Q6 Connectome State & Figure Engine