using SoleLogics

using StatsBase
using Random

# this file expects models.jl (randmodel) and lazy_check.jl (LazyCheckAlgorithm)
# to be already included by the caller, as every script in src/ already does

"""
    function random_transformation_base(
        rng::AbstractRNG,
        n::Int,
        system::Symbol;
        maxworlds::Int=15,
        maxheight::Int=20,
        maxmodalheight::Int=10,
        AP::Vector{<:Atom}=SoleLogics.Atom.(["p", "q", "r", "s", "t"]),
        connectives::Vector{<:Connective}=Vector{Connective}([∧, ∨, →, ¬, ◊, □]),
        ROOT_WORLD::SoleLogics.World{Int}=SoleLogics.World(1),
        rich_return::Bool=false,
    )

Return a random transformation base of `n` models and `n` formulae, that is,
a transformation base generated without any similarity constraint.

This is the baseline for the adversarial embedding of
`create_adversarial_embedding` (see src/make_transformation_base.jl): models
are generated in the very same way (a random number of worlds in
`1:maxworlds`, a random number of edges, reachability from `ROOT_WORLD`
enforced and the closures of `system` applied), but every model and formula
is accepted at the first trial.

Formulae have a maximum height `maxheight` and a maximum modal depth
`maxmodalheight`, and their leaves are uniformly sampled among the atoms in
`AP`, `⊤` and `⊥`.

If the kwarg `rich_return=false`, only return the list of generated models.
Otherwise, return the list of generated models, the list of formulae and the
boolean matrix `A`, where `A[i, j]` is the truth value of the `i`-th formula
on the `j`-th model, checked at `ROOT_WORLD`.

# Examples
```julia
julia> rng = Xoshiro(1604)
julia> E = random_transformation_base(rng, 64, :K)
julia> E, F, A = random_transformation_base(rng, 64, :S4; rich_return=true)
```
"""
function random_transformation_base(
    rng::AbstractRNG,
    n::Int,
    system::Symbol;
    maxworlds::Int=15,
    maxheight::Int=20,
    maxmodalheight::Int=10,
    AP::Vector{<:Atom}=SoleLogics.Atom.(["p", "q", "r", "s", "t"]),
    connectives::Vector{<:Connective}=Vector{Connective}([∧, ∨, →, ¬, ◊, □]),
    ROOT_WORLD::SoleLogics.World{Int}=SoleLogics.World(1),
    rich_return::Bool=false,
)
    # utility for putting a letter or a truth value in formulae leaves;
    # aot stands for "atom or truth"
    aot = vcat(AP, [⊤, ⊥])
    aotpicker =
        (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

    # same as new_model in create_adversarial_embedding
    new_model =
        () -> begin
            # toss a coin and choose the current number of worlds
            _current_N = rand(rng, 1:maxworlds)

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
                enforce_reachability=true,
                reachable_from=name(ROOT_WORLD),
            )
        end

    # same parameterization of the formulae in sat_equiv_ent_table_v2.jl
    new_formula =
        () -> randformula(
            rng,
            maxheight,
            AP,
            connectives;
            maxmodaldepth=maxmodalheight,
            mode=:maxheight,
            basecase=aotpicker,
        )

    E = Vector{SoleLogics.KripkeStructure}([new_model() for _ in 1:n])

    if !rich_return
        return E
    end

    F = Vector{SoleLogics.Formula}([new_formula() for _ in 1:n])

    A = zeros(Bool, n, n)
    for i in 1:n
        for j in 1:n
            A[i, j] = check(LazyCheckAlgorithm(), F[i], E[j], ROOT_WORLD)
        end
    end

    return E, F, A
end
