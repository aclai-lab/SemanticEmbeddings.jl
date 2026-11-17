using SoleLogics

using Graphs
using Random

ABSTRACT_GRAPH = Graphs.SimpleGraphs.AbstractSimpleGraph

# make all worlds/vertices reachable from reachable_from;
# get all the vertices reachable from reachable_from with a dfs (_reachables),
# in a bitmask format, and link every unvisited vertex with a random visited.
function apply_reachability!(
    rng::AbstractRNG, graph::ABSTRACT_GRAPH, reachable_from::Integer
)
    # we want a simple dfs for checking the neighbors of a certain vertex;
    # the already existing commands does not return a mask of visited verteces
    # https://juliagraphs.org/Graphs.jl/v1.5/pathing/
    function _reachebles(graph::ABSTRACT_GRAPH, reachable_from::Integer)
        n = nv(graph)
        visited = falses(n)
        stack = [reachable_from]
        visited[reachable_from] = true
        while !isempty(stack)
            v = pop!(stack)
            for w in outneighbors(graph, v)
                if !visited[w]
                    visited[w] = true
                    push!(stack, w)
                end
            end
        end
        return visited
    end

    reachable_bitmask = _reachebles(graph, reachable_from)
    reachable = findall(reachable_bitmask)
    unreachable = findall(.!reachable_bitmask)

    # randomly connect reachable nodes to unreachable nodes
    for u in unreachable
        v = rand(rng, reachable)
        add_edge!(graph, v, u)
    end
end

# see apply_system!
function _apply_symmetry!(graph::ABSTRACT_GRAPH)
    for e in edges(graph)
        add_edge!(graph, dst(e), src(e))
    end

    return graph
end

# see apply_system!
function _apply_transitivity!(graph::ABSTRACT_GRAPH)
    # true for always adding self-loops
    # return Graphs.transitiveclosure!(graph, true)
    
    Graphs.transitiveclosure!(graph, false)

    # we add a self-loop only when v lies on a cycle u->v, v->u (thus u->u)
    for v in vertices(graph)
        if any(w -> has_edge(graph, w, v), outneighbors(graph, v))
            add_edge!(graph, v, v)
        end
    end

    return graph
end

# see apply_system!
function _apply_reflexivity!(graph::ABSTRACT_GRAPH)
    for v in vertices(graph)
        add_edge!(graph, v, v)
    end
end

# see apply_system!
function _apply_seriality!(graph::ABSTRACT_GRAPH)
    for v in vertices(graph)
        if outdegree(graph, v) == 0
            add_edge!(graph, v, v)
        end
    end
end

"""
    function apply_system!(graph::ABSTRACT_GRAPH, system::Symbol)

Make a graph compliant with the closures typical of a modal logic `system` 
(`K`, `T`, `S4`, `K4`, `B`, `D`, `D4`, `S5`).
Seriality (D, D4) is applied last: a world without successors gets a self-loop.
"""
function apply_system!(graph::ABSTRACT_GRAPH, system::Symbol)
    # trivial
    if system == :K
        return graph
    end

    # symmetry
    if system == :B || system == :S5
        _apply_symmetry!(graph)
    end

    # transitivity
    if system in [:K4, :S4, :S5, :D4]
        _apply_transitivity!(graph)
    end

    # reflexivity
    if system in [:T, :B, :S4, :S5]
        _apply_reflexivity!(graph)
    end

    # serial 
    if system in (:D, :D4)
        _apply_seriality!(graph)
    end

    return graph
end

"""
    function randmodel(
        rng::AbstractRNG,
        nworlds::Integer,
        nedges::Integer,
        facts::Vector{<:SyntaxLeaf},
        truthvalues::AbstractVector{<:Truth},
        system::Symbol;
        enforce_reachability::Bool=true,
        reachable_from::SoleLogics.World=SoleLogics.World(1)
    )

Return a `SoleLogics.KripkeStructure`, whose underlying frame exhibits the 
properties of a certain modal logic `system`.

When the keyword argument `enforce_reachability` is true, then every world
in the resulting structure is reachable from a specific world, `reachable_from`.
When the reachability kwarg is set to false, then `reachable_from` is ignored.

# Examples
```julia
julia> using SoleLogics
julia> using Random
julia> rng = Xoshiro(382)
julia> nworlds = 30
julia> _nedges_min = nworlds - 1
julia> _nedges_max = nworlds * (nworlds - 1)
julia> _nedges = rand(rng, _nedges_min:_nedges_max)
julia> AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
julia> randmodel(
    rng, nworlds, _nedges, AP, [⊤, ⊥], :K; 
    enforce_reachability=true, reachable_from=1
)
```

See [`apply_system!`](@ref).
"""
function randmodel(
    rng::AbstractRNG,
    nworlds::Integer,
    nedges::Integer,
    facts::Vector{<:SyntaxLeaf},
    truthvalues::AbstractVector{<:Truth},
    system::Symbol;
    enforce_reachability::Bool=true,
    reachable_from::Integer=1,
)
    worlds = World.(1:nworlds)
    graph = Graphs.SimpleDiGraph(nworlds, nedges; rng=rng)

    if enforce_reachability
        apply_reachability!(rng, graph, reachable_from)
    end

    # enfore your properties
    apply_system!(graph, system)

    # put everything together with random truth assignments
    frame = SoleLogics.SimpleModalFrame(worlds, graph)
    valuation = Dict([
        w => SoleLogics.TruthDict([f => rand(rng, truthvalues) for f in facts]) for
        w in frame.worlds
    ])

    return SoleLogics.KripkeStructure(frame, valuation)
end
