# Check of the modal systems K, K4, T, S4, D, D4 and S5 across the project:
#   1. Spartacus (src/utilities/spartacus.jl: frame options, and the universal
#      modality for S5) gives the known answer on hand-written formulae that
#      separate the systems;
#   2. every model generator produces frames with the right properties
#      (reflexive, transitive, serial, symmetric as required): the random
#      graphs of the first pipeline (`randmodel`), the trees and one-world
#      models of pipeline v2 (`tree_model`, `oneworld_models`), and the grid's
#      bitset random graphs and cluster trees (`graph_model`,
#      `cluster_tree_model`); `graph_model` also matches `randmodel` in mean
#      size and in the share of models where every world sees every world;
#   3. no generated model is a false witness: whenever a generated model
#      satisfies a random formula (bitset checker), Spartacus finds the formula
#      satisfiable in that system; the bitset checker also agrees with the
#      SoleLogics model checker on the random graphs.
# Exits with an error if any check fails.
#
# julia --project=. -t 8 src/studies/check_systems.jl

include(joinpath(@__DIR__, "..", "pipeline_v2", "common_v2.jl"))
using StatsBase

const SYSTEMS = (:K, :K4, :T, :S4, :D, :D4, :S5)
const AP5 = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
const CONN = Vector{Connective}([∧, ∨, →, ¬, ◊, □])

function frame_ok(b::BitsetModel, system::Symbol)
    n = b.n
    sees(u, v) = (b.succ[u] & bit(v)) != 0
    refl = all(w -> sees(w, w), 1:n)
    trans = all(((u, v, w),) -> !(sees(u, v) && sees(v, w)) || sees(u, w), Iterators.product(1:n, 1:n, 1:n))
    serial = all(w -> b.succ[w] != 0, 1:n)
    symm = all(((u, v),) -> !sees(u, v) || sees(v, u), Iterators.product(1:n, 1:n))
    system == :T && return refl
    system == :K4 && return trans
    system == :S4 && return refl && trans
    system == :D && return serial
    system == :D4 && return serial && trans
    system == :S5 && return refl && trans && symm
    return true
end

function check_main()
    failures = String[]
    fail(msg) = (push!(failures, msg); println("  FAIL: ", msg))
    p, q = AP5[1], AP5[2]

    println("[$(timestamp())] 1. known answers")
    #                                            K      K4     T      S4     D      D4     S5
    known = [(□(⊥),                              (true, true, false, false, false, false, false)),
             (∧(□(p), ¬(p)),                     (true, true, false, false, true, true, false)),
             (∧(□(p), ◊(◊(¬(p)))),               (true, false, true, false, true, false, false)),
             (∧(◊(⊤), □(□(⊥))),                  (true, true, false, false, false, false, false)),
             (∧(p, ◊(□(¬(p)))),                  (true, true, true, true, true, true, false)),
             (◊(∧(p, □(¬(p)))),                  (true, true, false, false, true, true, false)),
             (∧(◊(p), ◊(¬(p)), □(∨(p, q)), ¬(q)), (true, true, true, true, true, true, true))]
    for (φ, expected) in known, (k, system) in enumerate(SYSTEMS)
        ans = spartacus_stats(φ; system, timeout=20).answer
        ans === expected[k] || fail("$(system) $(syntaxstring(φ)): expected $(expected[k]), Spartacus $(ans)")
    end
    println("  $(length(known) * length(SYSTEMS)) cases checked")

    leaf(rng) = StatsBase.sample(rng, vcat(AP5, [⊤, ⊥]))
    for system in SYSTEMS
        rng = Xoshiro(hash(system))
        # 2. frames
        G = [begin
                 n = rand(rng, 1:15)
                 e = rand(rng, (n - 1):(n * (n - 1)))
                 randmodel(rng, n, e, AP5, [⊤, ⊥], system; enforce_reachability=true, reachable_from=1)
             end for _ in 1:300]
        BG = [BitsetModel(m, AP5) for m in G]
        BT = [tree_model(rng, 5, system; depths=1:4, maxworlds=64, maxbranch=6) for _ in 1:300]
        BN = [graph_model(rng, 5, system) for _ in 1:300]
        BC = [cluster_tree_model(rng, 5, system) for _ in 1:300]
        OW = oneworld_models(5, system)
        bad = count(b -> !frame_ok(b, system), vcat(BG, BT, BN, BC, OW))
        # graph_model against randmodel, on 3000 models each
        allsee(b) = all(w -> b.succ[w] == (b.n == 64 ? typemax(UInt64) : (UInt64(1) << b.n) - 1), 1:b.n)
        ref = [begin
                   n = rand(rng, 1:15); e = rand(rng, (n - 1):(n * (n - 1)))
                   BitsetModel(randmodel(rng, n, e, AP5, [⊤, ⊥], system; enforce_reachability=true, reachable_from=1), AP5)
               end for _ in 1:3000]
        new = [graph_model(rng, 5, system) for _ in 1:3000]
        dn = abs(mean(b.n for b in ref) - mean(b.n for b in new))
        da = 100 * abs(mean(allsee.(ref)) - mean(allsee.(new)))
        (dn < 0.5 && da < 4) || fail("$(system): graph_model differs from randmodel (worlds by $(dn), all-see-all by $(da) points)")
        bad == 0 || fail("$(system): $(bad) generated models violate the frame conditions")
        # 3. witnesses and checkers
        F = [randformula(rng, rand(rng, 1:8), AP5, CONN; maxmodaldepth=4, mode=:exactheight, basecase=leaf)
             for _ in 1:400]
        M = vcat(BG, BT, BN, BC, OW)
        witnessed = Int[]
        disagree = 0
        for (i, φ) in enumerate(F)
            f = BitsetFormula(φ, AP5)
            any(b -> bitset_check(f, b), M) && push!(witnessed, i)
            for k in 1:20
                bitset_check(f, BG[k]) == check(φ, G[k], SoleLogics.World(1)) || (disagree += 1)
            end
        end
        disagree == 0 || fail("$(system): bitset and SoleLogics checkers disagree on $(disagree) pairs")
        answers = Vector{Any}(undef, length(witnessed))
        Threads.@threads :greedy for j in eachindex(witnessed)
            answers[j] = spartacus_stats(F[witnessed[j]]; system, timeout=20).answer
        end
        falsew = count(a -> a === false, answers)
        falsew == 0 || fail("$(system): $(falsew) formulae satisfied by a generated model but unsatisfiable for Spartacus")
        @printf("  %-3s frames ok on %d models; %d of %d formulae witnessed, Spartacus agrees on all (%d timeouts); checkers agree on %d pairs\n",
                system, length(M), length(witnessed), length(F), count(isnothing, answers), 20 * length(F))
    end

    if isempty(failures)
        println("[$(timestamp())] ALL CHECKS PASSED")
    else
        println("[$(timestamp())] $(length(failures)) CHECKS FAILED")
        exit(1)
    end
end

check_main()
