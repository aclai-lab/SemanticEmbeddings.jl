using SoleLogics
using Random

"""
    randmodalclause(rng, AP, k, d, pprop)

A random modal clause: the disjunction of `k` literals. Each literal is, with
probability `pprop` (and always at modal depth `d == 0`), a propositional
literal `p` or `¬p`; otherwise it is a modal literal `□C` or `¬□C` (that is,
`◊¬C`), where `C` is a random modal clause of modal depth `d - 1`. Every
literal is negated with probability 1/2. The propositional letters of one
clause are pairwise distinct, so that a clause is never trivially valid
(`p ∨ ¬p`) nor redundant (`p ∨ p`).
"""
function randmodalclause(
    rng::AbstractRNG, AP::AbstractVector{<:Atom}, k::Int, d::Int, pprop::Real
)
    k >= 1 || throw(ArgumentError("k must be at least 1, got $k"))
    letters = randperm(rng, length(AP))
    nextletter = 1

    literals = SoleLogics.Formula[]
    for _ in 1:k
        ispropositional = d == 0 || rand(rng) < pprop
        if ispropositional && nextletter <= length(letters)
            body = AP[letters[nextletter]]
            nextletter += 1
        elseif d > 0
            body = □(randmodalclause(rng, AP, k, d - 1, pprop))
        else
            throw(ArgumentError(
                "a propositional clause of $k distinct letters needs at least $k " *
                "letters, got $(length(AP))",
            ))
        end
        push!(literals, rand(rng, Bool) ? ¬(body) : body)
    end

    return foldr(∨, literals)
end

"""
    randmodalcnf(rng, AP, L, k, d, pprop)

A random modal `k`-CNF formula of modal depth at most `d`: the conjunction of
`L` random modal clauses (see `randmodalclause`).

This is the random 3CNF□ generator used to benchmark modal provers
(Giunchiglia and Sebastiani; refined by Hustadt and Schmidt, and by
Patel-Schneider and Sebastiani). Fixing the number of letters `N`, `k` and
`d`, the hardness depends on the ratio `L / N`: few clauses give almost always
satisfiable, easy formulae; many clauses give almost always unsatisfiable,
easy formulae; in between, where about half of the formulae are satisfiable,
the solving effort peaks.
"""
function randmodalcnf(
    rng::AbstractRNG, AP::AbstractVector{<:Atom}, L::Int, k::Int, d::Int, pprop::Real
)
    L >= 1 || throw(ArgumentError("L must be at least 1, got $L"))
    return foldr(∧, [randmodalclause(rng, AP, k, d, pprop) for _ in 1:L])
end
