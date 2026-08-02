using BenchmarkTools
using Random

include(joinpath("..", "src", "utilities", "lazy_check.jl"))

ROOT_WORLD=SoleLogics.World(1)

Σ = Atom.(["a", "b", "c", "d", "e"])

rng = Xoshiro(666)

φs = Vector{SyntaxTree}()
for i in 1:10000
    push!(
        φs,
        randformula(
            rng,
            rand(rng, 1:30),
            Σ,
            [¬, ∨, ∧, →, ◊, □];
            mode=:exactheight,
        ),
    )
end

ms = []
for i in 1:1000
    nw = rand(rng, 1:30)
    push!(ms, randmodel(rng, nw, rand(rng, (nw-1):nw*(nw-1)), Σ, [⊤, ⊥]))
end

heights = ThreadSafeDict{SyntaxTree,Int}()

### Soundness
# for (i,φ) in enumerate(φs)
#     i % 10 == 0 && println("$(i/10)%")
#     for m in ms
#         for w in allworlds(m)
#             # if check(φ, m, w) != check(LazyCheckAlgorithm(), φ, m, w)
#             # if check(LazyCheckAlgorithm(), φ, m, w) != check(RandomLazyCheckAlgorithm(), φ, m, w)
#             # if check(LazyCheckAlgorithm(), φ, m, w) != check(
#             #     PessimisticLazyCheckAlgorithm(), φ, m, w; thresholds=[0.5, 0.75]
#             # )
#             if check(LazyCheckAlgorithm(), φ, m, w) != check(ShortestLazyCheckAlgorithm(), φ, m, w)
#                 error("Checks disagreed on formula $φ and model $m at world $w")
#             end
#         end
#     end
# end

## Performance
# On a random formula
# display(@benchmark check(rand(rng, φs), m, ROOT_WORLD) setup=(m=rand(rng, ms)))
# display(
#     @benchmark check(LazyCheckAlgorithm(), rand(rng, φs), m, ROOT_WORLD) setup=(
#         m=rand(rng, ms)
#     )
# )
display(
    @benchmark check(ShortestLazyCheckAlgorithm(), rand(rng, φs), m, ROOT_WORLD) setup=(
        m=rand(rng, ms)
    )
)
display(
    @benchmark check(MemoLazyCheckAlgorithm(), rand(rng, φs), m, ROOT_WORLD, heights=heights) setup=(
        m=rand(rng, ms)
    )
)

# On all formulas
# display(@benchmark map(m -> map(φ -> check(φ, m, ROOT_WORLD), φs), ms))
# display(@benchmark map(m -> map(φ -> check(LazyCheckAlgorithm(), φ, m, ROOT_WORLD), φs), ms))
# display(@benchmark map(m -> (φ -> check(ShortestLazyCheckAlgorithm(), φ, m, ROOT_WORLD), φs), ms))

# display(
#     @benchmark check(
#         RandomLazyCheckAlgorithm(), rand(φs), m, ROOT_WORLD
#     ) setup=(m=rand(ms))
# )
# display(
#     @benchmark check(
#         PessimisticLazyCheckAlgorithm(),
#         rand(φs),
#         m,
#         ROOT_WORLD,
#         thresholds=[0.5],
#     ) setup=(m=rand(ms))
# )
# display(
#     @benchmark check(
#         PessimisticLazyCheckAlgorithm(),
#         rand(φs),
#         m,
#         ROOT_WORLD,
#         thresholds=[0.6],
#     ) setup=(m=rand(ms))
# )
# display(
#     @benchmark check(
#         PessimisticLazyCheckAlgorithm(),
#         rand(φs),
#         m,
#         ROOT_WORLD,
#         thresholds=[0.7],
#     ) setup=(m=rand(ms))
# )
# display(
#     @benchmark check(
#         PessimisticLazyCheckAlgorithm(),
#         rand(φs),
#         m,
#         ROOT_WORLD,
#         thresholds=[0.8],
#     ) setup=(m=rand(ms))
# )
# display(
#     @benchmark check(
#         PessimisticLazyCheckAlgorithm(),
#         rand(φs),
#         m,
#         ROOT_WORLD,
#         thresholds=[0.9],
#     ) setup=(m=rand(ms))
# )
# display(
#     @benchmark check(
#         PessimisticLazyCheckAlgorithm(),
#         rand(φs),
#         m,
#         ROOT_WORLD,
#         thresholds=[0.5, 0.75],
#     ) setup=(m=rand(ms))
# )
# display(
#     @benchmark check(
#         PessimisticLazyCheckAlgorithm(),
#         rand(φs),
#         m,
#         ROOT_WORLD,
#         thresholds=[0.6, 0.8],
#     ) setup=(m=rand(ms))
# )
# display(
#     @benchmark check(
#         PessimisticLazyCheckAlgorithm(),
#         rand(φs),
#         m,
#         ROOT_WORLD,
#         thresholds=[0.8, 0.9],
#     ) setup=(m=rand(ms))
# )
