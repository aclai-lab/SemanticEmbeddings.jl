using SoleLogics

using Random

# this file expects models.jl (randmodel) to be already included by the caller,
# as every script in src/ already does

"""
    function random_transformation_base(
        rng::AbstractRNG,
        n::Int,
        system::Symbol;
        maxworlds::Int=15,
        AP::Vector{<:Atom}=SoleLogics.Atom.(["p", "q", "r", "s", "t"]),
        ROOT_WORLD::SoleLogics.World{Int}=SoleLogics.World(1),
    )

Return a list of `n` random Kripke models, to be used as a baseline for the
adversarial embedding of `create_adversarial_embedding` (see
src/make_transformation_base.jl).

Models are generated in the very same way (a random number of worlds in
`1:maxworlds`, a random number of edges, reachability from `ROOT_WORLD`
enforced and the closures of `system` applied), but every model is accepted
at the first trial, without any similarity constraint.

# Examples
```julia
julia> rng = Xoshiro(1604)
julia> E = random_transformation_base(rng, 64, :K)
```
"""
function random_transformation_base(
    rng::AbstractRNG,
    n::Int,
    system::Symbol;
    maxworlds::Int=15,
    AP::Vector{<:Atom}=SoleLogics.Atom.(["p", "q", "r", "s", "t"]),
    ROOT_WORLD::SoleLogics.World{Int}=SoleLogics.World(1),
)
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

    return Vector{SoleLogics.KripkeStructure}([new_model() for _ in 1:n])
end
