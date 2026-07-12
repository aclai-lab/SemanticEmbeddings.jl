using BenchmarkTools
using Random
using StatsBase

include(joinpath("..", "src", "utilities", "lazy_check.jl"))
include(joinpath("..", "src", "utilities", "spartacus.jl"))

### PARAMETERS ###
nms = 100  # Embedding cardinality
minh = 1
maxh = 25
nφ = 1000
##################

ROOT_WORLD=SoleLogics.World(1)

# function sat(φ::SyntaxTree, e::Vector{KripkeStructure})
#     any(map(m -> check(LazyCheckAlgorithm(), φ, m, ROOT_WORLD), e))
# end

function sat(φ::SyntaxTree, e::Vector{KripkeStructure})
    for m in e
        check(LazyCheckAlgorithm(), φ, m, ROOT_WORLD) && return true
    end
    return false
end

rng = Xoshiro(666)
Σ = Atom.(["p", "q", "r", "s", "t"])
os = Vector{Connective}([∧, ∨, →, ¬, ◊, □])

aot = vcat(Σ, [⊤, ⊥])
aotpicker = (rng)->StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

ms = Vector{KripkeStructure}()
for i in 1:nms
    push!(ms, randmodel(rng, 30, rand((1:870)), Σ, [⊤, ⊥]))
end

tot_tp = 0
tot_fp = 0
tot_tn = 0
tot_fn = 0
tot_te = 0
tot_ts = 0
tot_te = zeros(Float64, maxh-minh+1)
tot_ts = zeros(Float64, maxh-minh+1)
for h in minh:maxh
    println("Height: $h")
    tp = 0
    fp = 0
    tn = 0
    fn = 0
    te = 0
    ts = 0
    for i in 1:nφ
        φ = randformula(
            rng,
            h,
            Σ,
            os;
            opweights=StatsBase.uweights(length(os)),
            basecase=aotpicker,
            mode=:exactheight,
        )
        t0 = time_ns()
        re = sat(φ, ms)
        te += time_ns() - t0
        t0 = time_ns()
        rs = ssat(φ)
        ts += time_ns() - t0
        if rs
            if re
                tp += 1
            else
                fn += 1
            end
        else
            if re
                fp += 1
            else
                tn += 1
            end
        end
    end
    global tot_tp += tp
    global tot_fp += fp
    global tot_tn += tn
    global tot_fn += fn
    global tot_te[h - minh + 1] += te
    global tot_ts[h - minh + 1] += ts
    println("TP: $tp\tFP: $fp\tTN: $tn\tFN: $fn")
    println("Embdegging avg. time: $(te/nφ) ns")
    println("Spartacus avg. time: $(ts/nφ) ns")
    tot_te[h - minh + 1] = te/nφ
    tot_ts[h - minh + 1] = ts/nφ
end
println("\nRESULTS:")
println("TP: $tot_tp\tFP: $tot_fp\tTN: $tot_tn\tFN: $tot_fn")
println("Embdegging avg. time: $(tot_te/((maxh-minh+1)*nφ)) ns")
println("Spartacus avg. time: $(tot_ts/((maxh-minh+1)*nφ)) ns")
println("LATEX: ")
println("\nEmbedding:")
for i in 1:length(tot_te)
    print("($(i+minh-1),$(tot_te[i]))")
end
println("\nSpartacus:")
for i in 1:length(tot_ts)
    print("($(i+minh-1),$(tot_ts[i]))")
end
println("\n\n")
