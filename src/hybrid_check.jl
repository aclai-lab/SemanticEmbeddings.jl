# Example of usage:
# julia --project=. src/hybrid_check.jl --filesize 1100 --size 8 --simthreshold 0.99 --simmeasure cosine --maxheight 20 --system K --nformulae 10000 --problem ENTAIL --rng 676 --tfbasefolder transformation_base
# julia --project=. src/hybrid_check.jl --filesize 1100 --size 64 --simthreshold 0.90 --simmeasure cosine --maxheight 20 --system K --nformulae 10000 --problem ENTAIL --rng 676 --tfbasefolder transformation_base
# julia --project=. src/hybrid_check.jl --filesize 1100 --size 256 --simthreshold 0.60 --simmeasure cosine --maxheight 20 --system K --nformulae 10000 --problem ENTAIL --rng 676 --tfbasefolder transformation_base

using Base.Threads
using ArgParse
using BenchmarkTools
using Random
using Serialization
using StatsBase

include(joinpath("utilities", "lazy_check.jl"))
include(joinpath("utilities", "spartacus.jl"))
include(joinpath("utilities", "alternating_formulas.jl"))

function parse_commandline()
    settings = ArgParseSettings(; description="Generate a transformation base")

    ArgParse.@add_arg_table settings begin
        "--filesize"
        help = "Total number of models in the binary checkpoint"
        arg_type = Int
        default = 1100

        "--size"
        help = "Total number of models"
        arg_type = Int
        default = 1024

        "--simthreshold"
        help = "Similarity threshold."
        arg_type = Float64
        default = 0.60

        "--simmeasure"
        help =
            "Similarity measure; value can be cosine, manhattan, euclid, " *
            "hamming, jaccard, sorensendice."
        arg_type = Symbol
        default = :cosine

        "--maxheight"
        help = "Maximum height of each formulae"
        arg_type = Int
        default = 20

        "--system"
        help = "Logical system; value con be K, T, S4, K4, B, D, S5."
        arg_type = Symbol
        default = :K

        "--nformulae"
        help =
            "Number of formulae to be generated within each experiments' " *
            "batch; the (incremental) parameters of each batch are hardcoded."
        arg_type = Int
        default = 1000

        "--problem"
        help = "Problem to test; value can be SAT, EQUIV or ENTAIL."
        arg_type = Symbol
        default = :SAT

        "--tfbasefolder"
        help = "Folder from which to retrieve the transformation base files"
        arg_type = String
        default = "transformation_base"

        "--rng"
        help = "RNG Seed."
        arg_type = Int
        default = 1604
    end

    return parse_args(settings)
end

settings = parse_commandline()

CHECKPOINT_SIZE = settings["filesize"]
SIZE = settings["size"]
σ_threshold = settings["simthreshold"]
σ_measure = settings["simmeasure"]

MINHEIGHT = 1
MAXHEIGHT = settings["maxheight"]
ROOT_WORLD = SoleLogics.World(1)

SYSTEM = settings["system"]
NFORMULAE = settings["nformulae"]

PROBLEM = settings["problem"]
rng = Xoshiro(settings["rng"])

_tfbasefolder = settings["tfbasefolder"]
data_dir = joinpath("data", "$(_tfbasefolder)")

model_path = joinpath(
    data_dir,
    "adv_emb_system_$(SYSTEM)_n_$(CHECKPOINT_SIZE)_smeasure_" *
    "$(σ_measure)_similarity_sthreshold_$(Int(σ_threshold*1000)).jls",
)
MODELS = deserialize(model_path)[1:SIZE]

# no: discard the previous changes and use random models
ms = Vector{KripkeStructure}()
for i in 1:SIZE
    nw = rand(rng, 1:30)
    push!(
        ms,
        randmodel(
            rng,
            nw,
            rand(rng, (nw - 1):(nw * (nw - 1))),
            Atom.(["p", "q", "r", "s", "t"]),
            [SoleLogics.⊤, SoleLogics.⊥],
        ),
    )
end

function sat(φ::SyntaxTree, e::Vector{KripkeStructure})
    for m in e
        check(ShortestLazyCheckAlgorithm(), φ, m, ROOT_WORLD) && return true
    end
    return false
end

hsat(φ::SyntaxTree, e::Vector{KripkeStructure}) = sat(φ, e) ? true : ssat(φ)

function ent(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
    for m in e
        if check(ShortestLazyCheckAlgorithm(), φ1, m, ROOT_WORLD) &&
            !check(ShortestLazyCheckAlgorithm(), φ2, m, ROOT_WORLD)
            return false
        end
    end
    return true
end

function hent(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
    return ent(φ1, φ2, e) ? sent(φ1, φ2) : false
end

function eqv(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
    for m in e
        if check(ShortestLazyCheckAlgorithm(), φ1, m, ROOT_WORLD) !=
            check(ShortestLazyCheckAlgorithm(), φ2, m, ROOT_WORLD)
            return false
        end
    end
    return true
end

function heqv(φ1::SyntaxTree, φ2::SyntaxTree, e::Vector{KripkeStructure})
    return eqv(φ1, φ2, e) ? seqv(φ1, φ2) : false
end

Σ = Atom.(["a", "b", "c", "d", "e"])
os = Vector{Connective}([∧, ∨, →, ¬, ◊, □])

aot = vcat(Σ, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

tot_te = zeros(Float64, MAXHEIGHT - MINHEIGHT + 1)
tot_ts = zeros(Float64, MAXHEIGHT - MINHEIGHT + 1)
tot_th = zeros(Float64, MAXHEIGHT - MINHEIGHT + 1)

# uncomment if you want to pre-allocate formulae
# FORMULA_PAIRS = [[] for _ in MINHEIGHT:MAXHEIGHT]
# for h in MINHEIGHT:MAXHEIGHT
#     for i in 1:NFORMULAE
#         φ1 = randformula(
#             rng,
#             h,
#             Σ,
#             os;
#             opweights=StatsBase.uweights(length(os)),
#             basecase=aotpicker,
#             mode=:exactheight,
#         )
#         φ2 = randformula(
#             rng,
#             h,
#             Σ,
#             os;
#             opweights=StatsBase.uweights(length(os)),
#             basecase=aotpicker,
#             mode=:exactheight,
#         )
#         push!(FORMULA_PAIRS[h], (φ1, φ2))
#     end
# end

for h in MINHEIGHT:MAXHEIGHT
    println("Height: $h")
    te = 0
    ts = 0
    th = 0
    for i in 1:NFORMULAE
        # uncomment if you want to pre-allocate formulae
        # φ1, φ2 = FORMULA_PAIRS[h][i]
        # height exactly h, with more than h/2 alternated modalities on a path
        φ1 = randalternatingformula(
            rng,
            h,
            Σ,
            os;
            opweights=StatsBase.uweights(length(os)),
            basecase=aotpicker,
        )
        φ2 = randalternatingformula(
            rng,
            h,
            Σ,
            os;
            opweights=StatsBase.uweights(length(os)),
            basecase=aotpicker,
        )

        if PROBLEM == :SAT
            t0 = time_ns()
            re = sat(φ1, MODELS)
            te += time_ns() - t0
            t0 = time_ns()
            rs = ssat(φ1)
            ts += time_ns() - t0
            t0 = time_ns()
            rh = hsat(φ1, MODELS)
            th += time_ns() - t0
        elseif PROBLEM == :EQUIV
            t0 = time_ns()
            re = eqv(φ1, φ2, MODELS)
            te += time_ns() - t0
            t0 = time_ns()
            rs = seqv(φ1, φ2)
            ts += time_ns() - t0
            t0 = time_ns()
            rh = heqv(φ1, φ2, MODELS)
            th += time_ns() - t0
        elseif PROBLEM == :ENTAIL
            t0 = time_ns()
            re = ent(φ1, φ2, MODELS)
            te += time_ns() - t0
            t0 = time_ns()
            rs = sent(φ1, φ2)
            ts += time_ns() - t0
            t0 = time_ns()
            rh = hent(φ1, φ2, MODELS)
            th += time_ns() - t0
        else
            throw(
                ArgumentError(
                    "Problem $PROBLEM is not valid. " *
                    "Available values are :SAT, :EQUIV, :ENTAIL.",
                ),
            )
        end
    end

    # println("Embedding avg. time: $(te/NFORMULAE) ns")
    # println("Spartacus avg. time: $(ts/NFORMULAE) ns")
    # println("Hybrid avg. time: $(th/NFORMULAE) ns")

    tot_te[h - MINHEIGHT + 1] = te / NFORMULAE
    tot_ts[h - MINHEIGHT + 1] = ts / NFORMULAE
    tot_th[h - MINHEIGHT + 1] = th / NFORMULAE

    # TEMP
    # println("\nEmbedding:")
    # for i in 1:length(tot_te)
    #     print("($(i+MINHEIGHT-1),$(tot_te[i]))")
    # end
    # println("\nSpartacus:")
    # for i in 1:length(tot_ts)
    #     print("($(i+MINHEIGHT-1),$(tot_ts[i]))")
    # end
    # println("\nHybrid:")
    # for i in 1:length(tot_th)
    #     print("($(i+MINHEIGHT-1),$(tot_th[i]))")
    # end
    # println("\n\n")
end

# strings prepared for output
_embedding_str = join([
    "($(i+MINHEIGHT-1),$(tot_te[i]))" for i in eachindex(tot_te)
])
_spartacus_str = join([
    "($(i+MINHEIGHT-1),$(tot_ts[i]))" for i in eachindex(tot_ts)
])
_hybrid_str = join([
    "($(i+MINHEIGHT-1),$(tot_th[i]))" for i in eachindex(tot_th)
])

# output on standard output
println("LATEX: ")
println("\nEmbedding:")
println(_embedding_str)
# for i in 1:length(tot_te)
#     print("($(i+MINHEIGHT-1),$(tot_te[i]))")
# end
println("\nSpartacus:")
println(_spartacus_str)
# for i in 1:length(tot_ts)
#     print("($(i+MINHEIGHT-1),$(tot_ts[i]))")
# end
println("\nHybrid:")
println(_hybrid_str)
# for i in 1:length(tot_th)
#     print("($(i+MINHEIGHT-1),$(tot_th[i]))")
# end
println("\n\n")

# write on standard file
DATA_PATH = joinpath("data", "hybrid")
mkpath(DATA_PATH)

open(
    joinpath(
        DATA_PATH,
        "system_$(SYSTEM)_size_$(SIZE)_threshold_$(σ_threshold)_problem_$(PROBLEM).tex",
    ),
    "w",
) do io
    output = """
    \\begin{tikzpicture}
    \\centering
    \\begin{axis}[
        title={Satisfiability},
        xlabel={Formula height},
        ylabel={Time (ns)},
        xmin=1, xmax=20,
        legend pos=north west,
        ymajorgrids=true,
        grid style=dashed,
    ]

    \\addplot[
        color=blue,
        mark=square
    ] coordinates {
        $(_embedding_str)
    };

    \\addplot[
        color=red,
        mark=square
    ] coordinates {
        $(_spartacus_str)
    };

    \\addplot[
        color=green,
        mark=square
    ] coordinates {
        $(_hybrid_str)
    };
    \\legend{embedding, spartacus, hybrid}
        
    \\end{axis}
    \\end{tikzpicture}
    """

    println(io, output)
end
