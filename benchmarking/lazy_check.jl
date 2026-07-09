using BenchmarkTools
using Random

include(joinpath("..", "src", "utilities", "lazy_check.jl"))

@atoms p q r s t

rng = Xoshiro(666)

φs = []
for i in 1:100
    push!(φs, randformula(rng, 5, [p,q,r,s,t], [∨, →, ∧, ¬, ◊, □], mode = :full))
end

ms = []
for i in 1:100
    push!(ms, randmodel(rng, 10,rand((1:90)),[p,q,r,s,t],[⊤,⊥]))
end

for φ in φs
    for m in ms
        for w in allworlds(m)
            # if check(φ, m, w) != check(LazyCheckAlgorithm(), φ, m, w)
            if check(LazyCheckAlgorithm(), φ, m, w) != check(RandomLazyCheckAlgorithm(), φ, m, w)
                error("Checks disagreed on formula $φ and model $m at world $w")
            end
        end
    end
end

# display(@benchmark check(rand(φs), m, rand(allworlds(m))) setup=(m=rand(ms)))
display(@benchmark check(LazyCheckAlgorithm(), rand(φs), m, rand(allworlds(m))) setup=(m=rand(ms)))
display(@benchmark check(RandomLazyCheckAlgorithm(), rand(φs), m, rand(allworlds(m))) setup=(m=rand(ms)))
