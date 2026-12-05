# Code for checking that the bitset checker agrees with the project's lazy checker
# and that spartacus is called properly.
#
# julia --project=. -t 8 experimental/race/check.jl

using Random, Serialization, StatsBase, SoleLogics
include(joinpath(@__DIR__, "bitset_check.jl"))
include(joinpath(@__DIR__, "spartacus_timed.jl"))
include(joinpath(@__DIR__, "..", "..", "src", "utilities", "lazy_check.jl"))
include(joinpath(@__DIR__, "..", "..", "src", "utilities", "alternating_formulas.jl"))

const AP = Atom.(["p", "q", "r", "s", "t"])
const OPS = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
leaves = vcat(AP, [⊤, ⊥])
leaf = r -> StatsBase.sample(r, leaves, StatsBase.uweights(length(leaves)))

println("1. bitset against lazy check (2000 pairs per logic, heights 1..20)")
for system in (:K, :K4, :T, :S4)
    file = joinpath("data", "transformation_base",
                    "adv_emb_system_$(system)_n_1100_smeasure_cosine_similarity_sthreshold_600.jls")
    isfile(file) || (println("   $(system): no base file, skipped"); continue)
    models = deserialize(file)
    rng = Xoshiro(17)
    mismatches = 0
    for _ in 1:2000
        φ = rand(rng, Bool) ? randformula(rng, rand(rng, 1:20), AP, OPS; mode=:exactheight, basecase=leaf) :
            randalternatingformula(rng, rand(rng, 1:20), AP, OPS; basecase=leaf)
        m = rand(rng, models)
        f = BitsetFormula(φ, AP)
        b = bitset_check(f, BitsetModel(m, AP), Vector{UInt64}(undef, f.depth))
        b == check(ShortestLazyCheckAlgorithm(), φ, m, SoleLogics.World(1)) || (mismatches += 1)
    end
    println("   $(system): $(mismatches) mismatches")
end

println("2. Spartacus per logic (valid formulae have an unsatisfiable negation)")
p = Atom("p")
cases = [(□(p) → p, (:T, :S4)), (□(p) → □(□(p)), (:K4, :S4)), (□(p) → ◊(p), (:T, :S4))]
for (φ, validin) in cases, system in (:K, :K4, :T, :S4)
    valid = spartacus_run(¬φ; system, timeout=10).answer === false
    expected = system in validin
    println("   $(rpad(syntaxstring(φ), 14)) in $(rpad(system, 3)): $(valid ? "valid  " : "invalid")",
            valid == expected ? "" : "   <-- WRONG")
end
