using BenchmarkTools
using Graphs
using Random

include(joinpath("..", "src", "utilities", "lazy_check.jl"))

ROOT_WORLD=SoleLogics.World(1)

function sat(φ::SyntaxTree, e::Vector{KripkeStructure})
    for m in e
        check(ShortestLazyCheckAlgorithm(), φ, m, ROOT_WORLD) && return true
    end
    return false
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

function osat(
    φ::SyntaxTree,
    e::Vector{KripkeStructure};
    ds::Union{Nothing,Vector{Int}}=nothing
)
    if isnothing(ds)
        ds = map(
            m -> maximum(
                dijkstra_shortest_paths(
                    m.frame.graph, ROOT_WORLD.name
                ).dists[
                    dijkstra_shortest_paths(
                        m.frame.graph, ROOT_WORLD.name
                    ).dists .< typemax(Int)
                ]
            ),
            ms
        )
    end
    idx = nothing
    mh = modal_height(φ)
    while isnothing(idx) && mh < maximum(ds)
        idx = findfirst(isequal(mh+=1), ds)
    end
    if isnothing(idx) idx = maximum(ds) end

    for m in e[idx:end]
        check(ShortestLazyCheckAlgorithm(), φ, m, ROOT_WORLD) && return true
    end
    for m in e[1:idx-1]
        check(ShortestLazyCheckAlgorithm(), φ, m, ROOT_WORLD) && return true
    end
    return false
end

Σ = Atom.(["a", "b", "c", "d", "e"])

rng = Xoshiro(666)

φs = Vector{SyntaxTree}()
for i in 1:10000
    push!(
        φs,
        randformula(
            rng,
            rand(rng, 1:20),
            Σ,
            [¬, ∨, ∧, →, ◊, □];
            mode=:exactheight,
        ),
    )
end

ms = Vector{KripkeStructure}()
for i in 1:1000
    nw = rand(rng, 1:30)
    ne = rand(rng, (nw-1):nw*(nw-1))
    push!(ms, randmodel(rng, nw, ne, Σ, [⊤, ⊥]))
end

ds = map(
    m -> maximum(
        dijkstra_shortest_paths(
            m.frame.graph, ROOT_WORLD.name
        ).dists[
            dijkstra_shortest_paths(
                m.frame.graph, ROOT_WORLD.name
            ).dists .< typemax(Int)
        ]
    ),
    ms
)

oms = sort(
    ms,
    by = m -> maximum(ds)        
)

display(@benchmark sat(rand(rng, φs), ms))
display(@benchmark sat(rand(rng, φs), oms))
display(@benchmark osat(rand(rng, φs), oms; ds))

# display(@benchmark map(φ -> sat(φ, $ms), $φs))
# display(@benchmark map(φ -> sat(φ, $oms), $φs))
# display(@benchmark map(φ -> osat(φ, $oms; ds=$ds), $φs))
