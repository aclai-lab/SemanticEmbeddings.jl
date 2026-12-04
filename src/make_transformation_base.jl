# Usage: 
# julia --project=. -i src/make_transformation_base.jl --worlds 30 --modaldepth 10 --height 20 --size 1050 --simthreshold 0.55 --simmeasure cosine --maxiters 1000 --system K --tryexpandfrom 1000 --rng 1604

using ArgParse
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("utilities", "models.jl"))
include(joinpath("utilities", "similarities.jl"))
include(joinpath("utilities", "lazy_check.jl"))

# see https://carlobaldassi.github.io/ArgParse.jl/latest/
function parse_commandline()
    settings = ArgParseSettings(; description="Generate a transformation base")

    ArgParse.@add_arg_table settings begin
        "--worlds", "-N"
        help = "Maximum number of worlds in each Kripke model."
        arg_type = Int
        default = 30

        "--modaldepth", "-D"
        help = "Maximum modal depth of each formula."
        arg_type = Int
        default = 10

        "--height", "-H"
        help = "Maximum height of each formula."
        arg_type = Int
        default = 20

        "--size", "-n"
        help = "Dimension of the transformation base."
        arg_type = Int
        default = 1000

        "--simthreshold", "-t"
        help = "Similarity threshold."
        arg_type = Float64
        default = 0.99

        "--simmeasure", "-s"
        help =
            "Similarity measure; value can be cosine, manhattan, euclid, " *
            "hamming, jaccard, sorensendice, bhattacharyya."
        arg_type = Symbol
        default = :cosine

        "--maxiters", "-m"
        help = "Maximum number of iterations for generating a model/formula."
        arg_type = Int
        default = 1000

        "--system", "-l"
        help = "Logical system; value con be K, T, S4, K4, B, D, S5."
        arg_type = Symbol
        default = :K

        "--tryexpandfrom"
        help =
            "Try to expand an already existing transformation base " *
            "of this size. -1 is the default value to avoid triggering this."
        arg_type = Int
        default = -1

        "--rng", "-r"
        help = "RNG Seed."
        arg_type = Int
        default = 1604
    end

    return parse_args(settings)
end

# TODO: the new formula is distant from the others, but should not disrupt 
# the similarities between models
"""
Subroutine of [`redundant`](@ref).

If the `k`-th row is redundant, return `k`. 
Otherwise, if this first preliminary check was ok, also check the other pairs.

If something goes wrong, still return `k`. In other words, we never tell 
the caller to correct something different than the target.

If everything is ok, return `nothing`. 
"""
function _redundant_rows(
    A::Matrix{Bool}, σ_measure::SimilarityMeasure, σ_threshold::Float64, k::Int
) where {SimilarityMeasure<:Function}
    target_row = A[k, 1:k]

    for i in 1:(k - 1)
        current_row = A[i, 1:k]
        if σ_measure(current_row, target_row) >= σ_threshold
            return k
        end
    end

    # don't say victory yet: now, two models (cols in A) might be closer 
    # because of the new formula (row) in A
    cols = [A[1:k, i] for i in 1:(k - 1)]
    cols_before = [A[1:(k - 1), i] for i in 1:(k - 1)]

    for i in 1:(k - 1)
        for j in (i + 1):(k - 1)
            # the new generated row is unfortunate only if it is the one that
            # brings two models closer; a pair that was already too close (kept
            # after an early stop) must not reject every later formula
            if σ_measure(cols[i], cols[j]) >= σ_threshold &&
                σ_measure(cols_before[i], cols_before[j]) < σ_threshold
                # the similarity is too high now 
                # but it was low before, so the responsible of this changing 
                # is k; in other words, if the cols were already too similar,
                # don't mind them
                return k
            end
        end
    end

    return nothing
end

"""
Subroutine of [`redundant`](@ref).

See [`_redundant_rows`].
"""
function _redundant_cols(
    A::Matrix{Bool}, σ_measure::SimilarityMeasure, σ_threshold::Float64, k::Int
) where {SimilarityMeasure<:Function}
    # faster and correct version (this is not obvious!)
    target_col = A[1:k, k]

    for i in 1:(k - 1)
        current_col = A[1:k, i]
        if σ_measure(current_col, target_col) >= σ_threshold
            return k
        end
    end

    # don't say victory yet: see _redundant_rows
    rows = [A[i, 1:k] for i in 1:(k - 1)]
    rows_before = [A[i, 1:(k - 1)] for i in 1:(k - 1)]

    for i in 1:(k - 1)
        for j in (i + 1):(k - 1)
            # as in _redundant_rows
            if σ_measure(rows[i], rows[j]) >= σ_threshold &&
                σ_measure(rows_before[i], rows_before[j]) < σ_threshold
                return k
            end
        end
    end

    return nothing
end

"""
Check whether the `k`-th row (or column) of the boolean matrix `A` contains 
a similar row (or column).

Two boolean vectors are similar if their [`similaity`](@ref) is higher than 
`σ_threshold`.

Return two integer, the first one referring to rows and the second one referring 
to columns; each integer is the index triggering the high similarity, 
or `nothing` if no similar vectors are found.
"""
function redundant(
    A::Matrix{Bool}, σ_measure::SimilarityMeasure, σ_threshold::Float64, k::Int
) where {SimilarityMeasure<:Function}
    return _redundant_rows(A, σ_measure, σ_threshold, k),
    _redundant_cols(A, σ_measure, σ_threshold, k)
end

"""
Fill the `k`-th row and column of `A` with the results of model checking the 
`k`-th formula to all the models and the `k`-th model to all the formulae.
"""
function eval!(
    A::Matrix{Bool},
    E::Vector{SoleLogics.KripkeStructure},
    F::Vector{SoleLogics.Formula},
    k;
    ROOT_WORLD=SoleLogics.World(1),
)
    A[k, 1:(k - 1)] = map(
        model -> check(LazyCheckAlgorithm(), F[k], model, ROOT_WORLD),
        E[1:(k - 1)],
    )
    # new model for all the old formulae
    A[1:(k - 1), k] = map(
        formula -> check(LazyCheckAlgorithm(), formula, E[k], ROOT_WORLD),
        F[1:(k - 1)],
    )
    # the new intersection value
    return A[k, k] = check(LazyCheckAlgorithm(), F[k], E[k], ROOT_WORLD)
end

# the caller can do something like 
# serialize_embedding(...; name="n_$(n)_s_$(round(Int,σ_threshold*100))")
# but, maybe, round is not suitable because 0.999 becomes 100
# it is better to just manipulate σ_threshold as Int(round(σ_threshold*1000))
function serialize_embedding(E, F, A, iterations; name::String, outdir="data")
    mkpath(outdir)

    _fname_embedding = "adv_emb_" * name * ".jls"
    _fname_formulae = "adv_form_" * name * ".jls"
    _fname_matrix = "adv_matrix_" * name * ".jls"
    _fname_iterations = "adv_iterations_" * name * ".jls"

    println("Serializing: $(_fname_embedding)")
    serialize(joinpath(outdir, _fname_embedding), E)

    println("Serializing: $(_fname_formulae)")
    serialize(joinpath(outdir, _fname_formulae), F)

    println("Serializing: $(_fname_matrix)")
    serialize(joinpath(outdir, _fname_matrix), A)

    println("Serializing: $(_fname_iterations)")
    return serialize(joinpath(outdir, _fname_iterations), iterations)
end

function _load_checkpoint(system, k, σ_measure, σ_threshold)
    _common_name = join(
        [
            "system_$(system)",
            "n_$(k)",
            "smeasure_$(string(σ_measure))",
            "sthreshold_$(Int(σ_threshold*1000))",
        ],
        "_",
    )

    _folder = joinpath("data", "transformation_base")
    _fname_embedding = "adv_emb_" * _common_name * ".jls"
    _fpath_embedding = joinpath(_folder, _fname_embedding)

    _fname_formulae = "adv_form_" * _common_name * ".jls"
    _fpath_formulae = joinpath(_folder, _fname_formulae)

    _fname_matrix = "adv_matrix_" * _common_name * ".jls"
    _fpath_matrix = joinpath(_folder, _fname_matrix)

    _fname_iterations = "adv_iterations_" * _common_name * ".jls"
    _fpath_iterations = joinpath(_folder, _fname_iterations)

    for _name in
        [_fname_embedding, _fname_formulae, _fname_matrix, _fname_iterations]
        _file = joinpath("data", "transformation_base", _name)

        if !isfile(_file)
            println("Non-existing file: $(_file)")
            println("Error: please, provide a correct parameterization")
            return -1
        end

        println("Checking existange for: $_file")
    end

    return (
        deserialize(_fpath_embedding),
        deserialize(_fpath_formulae),
        deserialize(_fpath_matrix),
        deserialize(_fpath_iterations),
    )
end

"""
Create an embedding matrix as specified in the article ..., algorithm ...

If the kwarg `rich_return=false`, only return a list of generated models.
Otherwise, return a list of generated models, a list of formulae, a matrix of 
boolean values representing the satisfiability of each formulae against each 
model and a list of integers representing the trials necessary to generate 
each of the `k` models/formulae.
"""
function create_adversarial_embedding(
    N::Int, # max number of worlds in a model
    D::Int, # maximal modal depth
    H::Int, # maximal height 
    AP::Vector{<:Atom}, # propositional alphabet
    n::Int, # embedding cardinality
    MAX_ITERATIONS::Int, # maximum number of iterations
    σ_measure::SimilarityMeasure, # function
    σ_threshold::Float64, # similarity threshold
    system::Symbol; # logical system
    rng::AbstractRNG,
    connectives=Vector{Connective}([∧, ∨, →, ¬, ◊, □]),
    ROOT_WORLD::SoleLogics.World{Int}=SoleLogics.World(1),
    rich_return::Bool=false, # instead of just E, return E, A, F, and iterations
    save_at_n::Vector{Int}=collect(100:100:1000), # serialize a checkpoint here
    tryexpandfrom::Int=-1,
) where {SimilarityMeasure<:Function}
    # iterations for each model/formula generation;
    # iterations[0] is always 0, and the maximum value is MAX_ITERATIONS
    iterations_at_k = zeros(Int, n)

    # first part of pseudocode in AAAI2026
    A = zeros(Bool, n, n)
    E = Vector{SoleLogics.KripkeStructure}(undef, n)
    F = Vector{SoleLogics.Formula}(undef, n)

    # utility for putting a letter or a truth value in formulae leaves;
    # aot stands for "atom or truth"
    aot = vcat(AP, [⊤, ⊥])
    aotpicker =
        (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

    # AddModel and AddFormula of pseudocode
    # note: the "add" is misleading here, since we are not adding but returning
    new_model =
        () -> begin
            # toss a coin and choose the current number of worlds
            _current_N = rand(rng, 1:N)

            # boundaries for producing edges
            _nedges_min = _current_N - 1
            _nedges_max = _current_N * (_current_N - 1)
            _nedges = rand(rng, _nedges_min:_nedges_max)

            randmodel(
                rng,
                _current_N,
                _nedges,
                AP,
                [⊤, ⊥],
                system;
                # these should always be fixed to these values;
                # there is no sense in generating non-reachable worlds
                enforce_reachability=true,
                reachable_from=name(ROOT_WORLD),
            )
        end
    new_formula =
        () -> randformula(
            rng,
            rand(rng, 1:H),
            AP,
            connectives;
            maxmodaldepth=D,
            # mode=:maxheight,
            mode=:exactheight,
            basecase=aotpicker,
        )

    # utilities for logging later
    unique_rows = X -> length(unique(eachrow(X)))
    unique_cols = X -> length(unique(eachcol(X)))

    k = 1
    # this is the default behaviour: start creating a transformation base
    if tryexpandfrom == -1
        E[k] = new_model()
        F[k] = new_formula()
        A[k, k] = check(LazyCheckAlgorithm(), F[k], E[k], ROOT_WORLD)

        # try to log an already existing transformation base, starting at this size
    else
        _canload = _load_checkpoint(
            system, tryexpandfrom, σ_measure, σ_threshold
        )
        # propagate error
        if _canload == -1
            return -1
            # otherwise, it is possible to load everything
        else
            E_CHECK, F_CHECK, A_CHECK, iterations_CHECK = _canload

            E[1:size(E_CHECK)[1]] = E_CHECK
            F[1:size(F_CHECK)[1]] = F_CHECK
            A[1:size(A_CHECK)[1], 1:size(A_CHECK)[2]] = A_CHECK

            _iterations_checkpoint_length = length(iterations_CHECK)
            iterations_at_k[1:_iterations_checkpoint_length] = iterations_CHECK
            k = _iterations_checkpoint_length
        end
    end

    # main cycle
    while k < n
        println("Cycle for k=$(k+1)")
        print("Unique rows: $(unique_rows(A[1:k, 1:k])); ")
        println("cols: $(unique_cols(A[1:k, 1:k]))")

        # after this assignemnt E[1:(k-1)] are the old models (same for F)
        k += 1
        E[k] = new_model()
        F[k] = new_formula()

        eval!(A, E, F, k; ROOT_WORLD=ROOT_WORLD)

        redundant_formula_idx, redundant_model_idx = redundant(
            A, σ_measure, σ_threshold, k
        )

        # repeat if the new model or the new formula is redundant;
        # instead, if both the redundant indexes are nothing, everything is ok
        while !(
            isnothing(redundant_model_idx) && isnothing(redundant_formula_idx)
        )
            if !isnothing(redundant_formula_idx)
                F[redundant_formula_idx] = new_formula()
                A[redundant_formula_idx, 1:k] = map(
                    model -> check(
                        LazyCheckAlgorithm(),
                        F[redundant_formula_idx],
                        model,
                        ROOT_WORLD,
                    ),
                    E[1:k],
                )
            end

            if !isnothing(redundant_model_idx)
                E[redundant_model_idx] = new_model()
                A[1:k, redundant_model_idx] = map(
                    formula -> check(
                        LazyCheckAlgorithm(),
                        formula,
                        E[redundant_model_idx],
                        ROOT_WORLD,
                    ),
                    F[1:k],
                )
            end

            redundant_formula_idx, redundant_model_idx = redundant(
                A, σ_measure, σ_threshold, k
            )

            iterations_at_k[k] += 1
            if iterations_at_k[k] == MAX_ITERATIONS
                println("Early stopping!")
                break
            end
        end

        # serialize a checkpoint if necessary
        if k in save_at_n || k == n
            println("Serializing...")

            serialize_embedding(
                E,
                F,
                A,
                iterations_at_k;
                name=join(
                    [
                        "system_$(system)",
                        "n_$(k)",
                        "smeasure_$(string(σ_measure))",
                        "sthreshold_$(Int(σ_threshold*1000))",
                    ],
                    "_",
                ),
                outdir=joinpath("data", "transformation_base"),
            )
        end

        # sometimes, the log output is not up to date! this should fix
        flush(stdout)
    end

    if rich_return
        return E, F, A, iterations_at_k
    else
        return E
    end
end

# Driver code

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])

settings = parse_commandline()
N = settings["worlds"]                  # worlds in each kripke model
D = settings["modaldepth"]              # max modal depth
H = settings["height"]                  # max height
n = settings["size"]                    # max dimension of embeddings

σ_threshold = settings["simthreshold"]  # similarity threshold
σ_id = settings["simmeasure"]           # similarity measure, as a Symbol
σ_measure = similarity(Val(σ_id))       # similarity measure

MAX_ITERATIONS = settings["maxiters"]   # iterations after which you give up

system = settings["system"]             # logical system

tryexpandfrom = settings["tryexpandfrom"]

rng_int = settings["rng"]
Random.seed!(rng_int)
rng = Random.GLOBAL_RNG

#! format: off
E, F, A, iterations = create_adversarial_embedding(
    N, D, H, AP, n, MAX_ITERATIONS, σ_measure, σ_threshold, system,

    # these are exactly what you think
    rng=rng,
    ROOT_WORLD=ROOT_WORLD,

    # use this to return multiple arguments
    rich_return=true,

    # a screenshot of the program is serialized in these runs
    save_at_n=collect(100:100:n),

    tryexpandfrom=tryexpandfrom
)
#! format: on
