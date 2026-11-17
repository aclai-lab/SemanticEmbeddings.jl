# Accelerating Spartacus at the phase transition of random modal 3-CNF

Status on 2026-11-16. Paused to look at the TANCS-2000 benchmarks; resume from "Next steps".

## Where we are

The pipeline (pipeline v2, `driver/run_pipeline_v2.sh`, run `experiments/2026-11-11_22-15-31_v2`):

1. Pool of 30000 random modal 3-CNF formulae: N = 4 letters, L/N in {2, 4, 8, 12, 16}, modal depth 1 or 2, pprop 0 or 0.5.
2. Pool of 30000 models: the 16 one-world models plus random trees (`tree_model`: depth 2 in K/T, 2-3 in K4/S4, at most 64 worlds, 0-6 children per world with distinct valuations among siblings, closed for the logic).
3. Model checking of the whole pool with the bitset checker.
4. Isolation into sigma-separated bases (pmcosine, formulae first, alternating until stable), one per sigma in {0.6, 0.7, 0.8, 0.9, 0.95, 0.99}.
5. Ordering: min(16, n/2) one-world models first, then farthest-first.
6. Errors (sat, equivalence, entailment) at L/N 4-16 against Spartacus, versus 5 random model sets, exact McNemar test.
7. Race base scan vs Spartacus at L/N 2-64 (never slower; 10-100x on easy formulae, nothing at the transition).
8. Race on random non-CNF formulae (height, modal depth, alternation): base misses <= 2.3% of satisfiable ones.

All results are in `~/Desktop/AAAI2027/aaai2026_v2_results.tex` (24 pages, with the Probes section).

## What the probes showed (`driver/run_transition_probes.sh`, results/transition/probes)

- At the transition Spartacus's time goes to the satisfiable formulae (10-100x the unsatisfiable ones): model finding is the bottleneck.
- Satisfying models of hard formulae are specific to each formula: Spartacus's model for one formula almost never satisfies another of the same level. No fixed or growing set of models covers the hard band.
- The best base model satisfies 94-98% of the clauses of a hard formula: good starting points.
- Spartacus's own strategies: default best; virtual best of four configurations <= 1.83x; 1-2 more formulae decided per level.
- Untuned local search (WalkSAT-like over trees <= 64 worlds, 2 s, seeded by the best base models): finds models for most satisfiable formulae up to L/N 32, often ~10x faster than Spartacus in K4/S4, and found models for 11 formulae Spartacus could not decide in 60 s nor in 600 s with "diamond last". Race 1.0-3.6x per level. Misses by 1-2 clauses.
- Complete depth-1 base (2^20 models as literal bitsets): exact SAT/UNSAT, agrees with Spartacus on all 3200 formulae, about as fast as Spartacus's own time, minimal models 2-9 worlds.

## Decisions taken

- Keep the original Spartacus program (MLton) as the prover and the timing reference. Spartacus.jl was tried on 2026-11-16: identical answers, branches and rules, thread safe, but 2.5-7x slower except in S4, so it was reverted; it is not ready to be offered to the community. If start-up time matters, subtract it rather than switch prover.
- In K4 and S4, the model Spartacus prints with lazy branching can be incomplete (also in the original program); with `--lazy=off` it is a correct model. Model sizes from the anatomy probe in K4/S4 are approximate.

## Next steps

1. Improve the local search (`src/studies/local_witness_search.jl`):
   - clause-directed moves: pick an unsatisfied clause and edit only where it can become true (letter literal: flip at the root; false box C: fix or remove a child where C fails; false diamond: add or change a child that satisfies it);
   - wider trees: up to 16 children per world (Spartacus's models are very wide);
   - budget 10 s for the measurements.
   Measure on the sweep's timeouts and on L/N 24-48: formulae settled, time against Spartacus, race total.
2. Keep the strategy portfolio as a cheap addition to the race.
3. Known gap in K4: transitive trees have no cycles, so no pool model satisfies formulae like `◊⊤ ∧ □◊⊤`. Option: add K4 trees whose leaves see themselves.
4. Option: formulae of modal depth 3 with depth-3 trees (requires rebuilding the pools, about 9 hours on the server).
5. The complete depth-1 base: a short remark in the paper on when a representation base becomes exact.

## Warning: random models collapse in K4 and S4 (measured 2026-11-17)

The random-graph generator of pipeline A (`randmodel`: n uniform in 1..15, e uniform in n-1..n(n-1), reachability, closure) produces dense graphs. After closure, 74.5% of K4 models and 80.8% of S4 models are a single cluster where every world sees every world; there the truth of a modal formula depends only on the root's letters and the set of letter combinations present, so many pool models are equivalent and formulae like ◊(p ∧ □¬p) have no witness. In K the models are dense and shallow (root sees 51% of the worlds, median depth 2). Treat the model generator (max worlds, edge density, graph vs tree/DAG closed afterwards) as an experimental parameter and state this bias whenever random models are used.

## Default model generator for category A (captain, 2026-11-17)

Mixed generator: half random graphs (as now) and half "cluster trees" (random trees of depth 1-4, at most 6 children per node, where each node becomes a cluster with probability 0.3: a self-loop, and half the time a twin world that sees and is seen by the node and sees its children), closed for the logic, plus the 32 one-world models. Measured on 3000 random formulae per logic (satisfiable formulae missed by raw random sets of 1024 models): K 1.0, K4 2.7, T 1.0, S4 0.3, against graphs only 1.0, 3.3, 1.0, 1.3 and plain trees 2.3, 10.3, 3.0, 8.3. Open: the share of small bases taken by one-world models.

Decision (captain, 2026-11-17): category A uses half random graphs (n uniform in 1..15, e uniform in n-1..n(n-1), reachability, closure) and half cluster trees (depth 1-4, 0-6 children per node, at least one at the root, distinct sibling valuations, cluster probability 0.3 with a twin world half the time, at most 64 worlds, closure), each letter true with probability 1/2, plus the 32 one-world models; the random baselines use the same mixed generator. Open: the share of small bases given to one-world models (now min(32, n/2)).
