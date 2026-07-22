using Base.Threads
using BenchmarkTools
using Random
using StatsBase

include(joinpath("..", "src", "utilities", "lazy_check.jl"))
include(joinpath("..", "src", "utilities", "spartacus.jl"))

### PARAMETERS ###
nms = 64   # Embedding cardinality
minh = 0
maxh = 50
# mind = 1
# maxd = 20
nφ = 1000
##################

ROOT_WORLD=SoleLogics.World(1)

# function sat(φ::SyntaxTree, e::Vector{KripkeStructure})
#     any(map(m -> check(LazyCheckAlgorithm(), φ, m, ROOT_WORLD), e))
# end

# function sat(φ::SyntaxTree, e::Vector{KripkeStructure})
#     for m in e
#         check(ShortestLazyCheckAlgorithm(), φ, m, ROOT_WORLD) && return true
#     end
#     return false
# end

function embed(φ::SyntaxTree, e::Vector{KripkeStructure})
    answers = zeros(Bool, length(e))

    @threads for i in eachindex(e)
        answers[i] = check(ShortestLazyCheckAlgorithm(), φ, e[i], ROOT_WORLD)
    end
    
    return answers
end

sat(φ::SyntaxTree, e::Vector{KripkeStructure}) = any(embed(φ, e))

hsat(φ::SyntaxTree, e::Vector{KripkeStructure}) = sat(φ, e) ? true : ssat(φ)

# function ent(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
#     for m in e
#         if check(ShortestLazyCheckAlgorithm(), φ1, m, ROOT_WORLD) &&
#             !check(ShortestLazyCheckAlgorithm(), φ2, m, ROOT_WORLD)
#             return false
#         end
#     end
#     return true
# end

function ent(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
    temp = embed(φ1, e)
    return (temp .& embed(φ2, e)) == temp
end

function hent(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
    return ent(φ1, φ2, e) ? sent(φ1, φ2) : false
end

# function eqv(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
#     for m in e
#         if check(ShortestLazyCheckAlgorithm(), φ1, m, ROOT_WORLD) !=
#             check(ShortestLazyCheckAlgorithm(), φ2, m, ROOT_WORLD)
#             return false
#         end
#     end
#     return true
# end

function eqv(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
    return embed(φ1, e) == embed(φ2, e)
end

function heqv(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
    return eqv(φ1, φ2, e) ? seqv(φ1, φ2) : false
end

function height_of_property(
    φ::SyntaxTree;
    contribution_logic = token -> token == DIAMOND || token == BOX
)::Int
    ch = SoleLogics.children(φ)
    current_token = SoleLogics.token(φ)
    contribution = contribution_logic(current_token) == true ? 1 : 0

    if isempty(ch)
        return 0
    else
        return contribution + maximum(
            height_of_property.(ch; contribution_logic=contribution_logic)
        )
    end
end

modal_height(φ) = height_of_property(φ)

rng = Xoshiro(666)
Σ = Atom.(["a", "b", "c", "d", "e"])
os = Vector{Connective}([∧, ∨, →, ¬, ◊, □])

aot = vcat(Σ, [⊤, ⊥])
aotpicker = (rng)->StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

ms = Vector{KripkeStructure}()
for i in 1:nms
    nw = rand(rng, 1:30)
    push!(ms, randmodel(rng, nw, rand(rng, (nw-1):nw*(nw-1)), Σ, [⊤, ⊥]))
end

tot_tp = 0
tot_fp = 0
tot_tn = 0
tot_fn = 0
tot_te = zeros(Float64, maxh-minh+1)
tot_ts = zeros(Float64, maxh-minh+1)
tot_th = zeros(Float64, maxh-minh+1)
for h in minh:maxh
    println("Height: $h")
        tp = 0
        fp = 0
        tn = 0
        fn = 0
        te = 0
        ts = 0
        th = 0
        for i in 1:nφ
            ## SAT
            # φ = randformula(
            #     rng,
            #     h,
            #     Σ,
            #     os;
            #     opweights=StatsBase.uweights(length(os)),
            #     basecase=aotpicker,
            #     mode=:exactheight,
            # )
            # t0 = time_ns()
            # re = sat(φ, ms)
            # te += time_ns() - t0
            # t0 = time_ns()
            # rs = ssat(φ)
            # ts += time_ns() - t0
            # t0 = time_ns()
            # rh = hsat(φ, ms)
            # th += time_ns() - t0
            ## ENT
            φ1 = randformula(
                rng,
                h,
                Σ,
                os;
                opweights=StatsBase.uweights(length(os)),
                basecase=aotpicker,
                mode=:exactheight,
            )
            φ2 = randformula(
                rng,
                h,
                Σ,
                os;
                opweights=StatsBase.uweights(length(os)),
                basecase=aotpicker,
                mode=:exactheight,
            )
            t0 = time_ns()
            re = ent(φ1, φ2, ms)
            te += time_ns() - t0
            t0 = time_ns()
            rs = sent(φ1, φ2)
            ts += time_ns() - t0
            t0 = time_ns()
            rh = hent(φ1, φ2, ms)
            th += time_ns() - t0
            ## EQV
            # φ1 = randformula(
            #     rng,
            #     h,
            #     Σ,
            #     os;
            #     opweights=StatsBase.uweights(length(os)),
            #     basecase=aotpicker,
            #     mode=:exactheight,
            # )
            # φ2 = randformula(
            #     rng,
            #     h,
            #     Σ,
            #     os;
            #     opweights=StatsBase.uweights(length(os)),
            #     basecase=aotpicker,
            #     mode=:exactheight,
            # )
            # t0 = time_ns()
            # re = eqv(φ1, φ2, ms)
            # te += time_ns() - t0
            # t0 = time_ns()
            # rs = seqv(φ1, φ2)
            # ts += time_ns() - t0
            # t0 = time_ns()
            # rh = heqv(φ1, φ2, ms)
            # th += time_ns() - t0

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
            if rs != rh error("rs and rh must coincide!") end
        end
        global tot_tp += tp
        global tot_fp += fp
        global tot_tn += tn
        global tot_fn += fn
        global tot_te[h - minh + 1] += te
        global tot_ts[h - minh + 1] += ts
        global tot_th[h - minh + 1] += th
        println("TP: $tp\tFP: $fp\tTN: $tn\tFN: $fn")
        println("Embdegging avg. time: $(te/nφ) ns")
        println("Spartacus avg. time: $(ts/nφ) ns")
        tot_te[h - minh + 1] = te/nφ
        tot_ts[h - minh + 1] = ts/nφ
        tot_th[h - minh + 1] = th/nφ

        # TEMP
        println("\nEmbedding:")
        for i in 1:length(tot_te)
            print("($(i+minh-1),$(tot_te[i]))")
        end
        println("\nSpartacus:")
        for i in 1:length(tot_ts)
            print("($(i+minh-1),$(tot_ts[i]))")
        end
        println("\nHybrid:")
        for i in 1:length(tot_th)
            print("($(i+minh-1),$(tot_th[i]))")
        end
        println("\n\n")
    # end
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
println("\nHybrid:")
for i in 1:length(tot_th)
    print("($(i+minh-1),$(tot_th[i]))")
end
println("\n\n")
