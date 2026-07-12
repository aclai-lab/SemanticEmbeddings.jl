using BenchmarkTools
using Random

include(joinpath("..", "src", "utilities", "lazy_check.jl"))

@atoms p q r s t

rng = Xoshiro(666)

φs = []
for i in 1:1000
    push!(
        φs,
        randformula(
            rng,
            20,
            [p, q, r, s, t],
            [¬, ∨, ∧, →, ◊, □];
            maxmodaldepth=10,
            mode=:maxheight,
        ),
    )
end

ms = []
for i in 1:1000
    push!(ms, randmodel(rng, 30, rand((1:870)), [p, q, r, s, t], [⊤, ⊥]))
end

for φ in φs
    for m in ms
        for w in allworlds(m)
            # if check(φ, m, w) != check(LazyCheckAlgorithm(), φ, m, w)
            # if check(LazyCheckAlgorithm(), φ, m, w) != check(RandomLazyCheckAlgorithm(), φ, m, w)
            if check(LazyCheckAlgorithm(), φ, m, w) != check(
                PessimisticLazyCheckAlgorithm(), φ, m, w; thresholds=[0.5, 0.75]
            )
                error("Checks disagreed on formula $φ and model $m at world $w")
            end
        end
    end
end

display(@benchmark check(rand(φs), m, rand(allworlds(m))) setup=(m=rand(ms)))
display(
    @benchmark check(LazyCheckAlgorithm(), rand(φs), m, rand(allworlds(m))) setup=(
        m=rand(ms)
    )
)
display(
    @benchmark check(
        RandomLazyCheckAlgorithm(), rand(φs), m, rand(allworlds(m))
    ) setup=(m=rand(ms))
)
display(
    @benchmark check(
        PessimisticLazyCheckAlgorithm(),
        rand(φs),
        m,
        rand(allworlds(m)),
        thresholds=[0.5],
    ) setup=(m=rand(ms))
)
display(
    @benchmark check(
        PessimisticLazyCheckAlgorithm(),
        rand(φs),
        m,
        rand(allworlds(m)),
        thresholds=[0.6],
    ) setup=(m=rand(ms))
)
display(
    @benchmark check(
        PessimisticLazyCheckAlgorithm(),
        rand(φs),
        m,
        rand(allworlds(m)),
        thresholds=[0.7],
    ) setup=(m=rand(ms))
)
display(
    @benchmark check(
        PessimisticLazyCheckAlgorithm(),
        rand(φs),
        m,
        rand(allworlds(m)),
        thresholds=[0.8],
    ) setup=(m=rand(ms))
)
display(
    @benchmark check(
        PessimisticLazyCheckAlgorithm(),
        rand(φs),
        m,
        rand(allworlds(m)),
        thresholds=[0.9],
    ) setup=(m=rand(ms))
)
display(
    @benchmark check(
        PessimisticLazyCheckAlgorithm(),
        rand(φs),
        m,
        rand(allworlds(m)),
        thresholds=[0.5, 0.75],
    ) setup=(m=rand(ms))
)
display(
    @benchmark check(
        PessimisticLazyCheckAlgorithm(),
        rand(φs),
        m,
        rand(allworlds(m)),
        thresholds=[0.6, 0.8],
    ) setup=(m=rand(ms))
)
display(
    @benchmark check(
        PessimisticLazyCheckAlgorithm(),
        rand(φs),
        m,
        rand(allworlds(m)),
        thresholds=[0.8, 0.9],
    ) setup=(m=rand(ms))
)
