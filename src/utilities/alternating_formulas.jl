using SoleLogics

using StatsBase
using Random

"""
    function alternationdepth(φ::SyntaxTree; polarity::Bool=false)

Return the maximum number of alternated modalities along a root-to-leaf path
of `φ`.

Along a path, the modal operators are read top-down and consecutive equal
modalities are collapsed, so that □□◊□ counts 3 alternated modalities and
◊◊◊ counts 1.

If `polarity=true`, each modality is read with its polarity: below a negation
(or in the antecedent of an implication) □ behaves as ◊ and vice versa, so
that, for example, ◊¬◊p ≡ ◊□¬p counts 2 alternated modalities while ◊¬□p
counts 1.
"""
function alternationdepth(φ::SyntaxTree; polarity::Bool=false)
    # last: last (effective) modality met on the path, or nothing
    # neg: whether the current subtree is in negative position
    function _alternationdepth(ψ, last, neg)
        ψ isa SyntaxLeaf && return 0

        op = token(ψ)
        chs = children(ψ)

        if ismodal(op)
            effective = (polarity && neg) ? _dual(op) : op
            here = (effective == last) ? 0 : 1
            return here + _alternationdepth(chs[1], effective, neg)
        end

        return maximum(
            _alternationdepth(ch, last, xor(neg, _flips(op, i))) for
            (i, ch) in enumerate(chs)
        )
    end

    return _alternationdepth(φ, nothing, false)
end

# the dual modality
_dual(op) = op == □ ? ◊ : □

# whether the i-th child of op is in negative position w.r.t. op
_flips(op, i) = op == NEGATION || (op == IMPLICATION && i == 1)

"""
    function randalternatingformula(
        rng::AbstractRNG,
        height::Integer,
        alphabet,
        operators::AbstractVector{<:Operator};
        maxmodaldepth::Integer=height,
        opweights::Union{Nothing,AbstractVector{<:Real}}=nothing,
        basecase::Union{Function,Nothing}=nothing,
        polarity::Bool=false,
    )

Return a random formula of height exactly `height` in which at least one
root-to-leaf path contains more than `height / 2` alternated modalities (see
[`alternationdepth`](@ref)), that is, at least `height ÷ 2 + 1`.

The formula is built around a *spine*, a path of length `height` from the
root to a leaf. Among the `height` positions of the spine, `height ÷ 2 + 1`
randomly chosen ones are modal operators alternating between □ and ◊
(the first one is chosen at random); the other positions are non-modal
operators sampled from `operators` according to `opweights`. Whenever a
spine operator is binary, the spine continues in a random child, while the
other child is generated with SoleLogics' `randformula` (with `mode=:exactheight`,
an exact height drawn uniformly up to the remaining one, and the remaining modal depth), so the height of the whole formula
is exactly `height`.

If `polarity=true`, the alternation is guaranteed w.r.t. the polarity of the
modalities (see [`alternationdepth`](@ref)): a negation on the spine does not
cancel the alternation, as in ◊¬◊p ≡ ◊□¬p.

`operators` must contain both □ and ◊ and at least one non-modal operator,
and `maxmodaldepth` must be at least `height ÷ 2 + 1`.

# Examples
```julia
julia> rng = Xoshiro(1604)
julia> AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
julia> φ = randalternatingformula(rng, 10, AP, [∧, ∨, →, ¬, ◊, □])
julia> alternationdepth(φ) >= 6
true
```
"""
function randalternatingformula(
    rng::AbstractRNG,
    height::Integer,
    alphabet,
    operators::AbstractVector{<:Operator};
    maxmodaldepth::Integer=height,
    opweights::Union{Nothing,AbstractVector{<:Real}}=nothing,
    basecase::Union{Function,Nothing}=nothing,
    polarity::Bool=false,
)
    height >= 1 || throw(ArgumentError("height must be at least 1, got $height"))

    if !(□ in operators && ◊ in operators)
        throw(ArgumentError("operators must contain both □ and ◊"))
    end

    nonmodal = findall(!ismodal, operators)
    if isempty(nonmodal)
        throw(ArgumentError("operators must contain a non-modal operator"))
    end

    # number of alternated modalities on the spine
    nmodal = height ÷ 2 + 1
    if maxmodaldepth < nmodal
        throw(
            ArgumentError(
                "maxmodaldepth=$maxmodaldepth is too small to host " *
                "$nmodal alternated modalities (height=$height)",
            ),
        )
    end

    weights = isnothing(opweights) ? StatsBase.uweights(length(operators)) :
        StatsBase.weights(opweights)
    nonmodal_ops = operators[nonmodal]
    nonmodal_weights = StatsBase.weights(weights[nonmodal])

    # positions of the spine (1 is the root) hosting a modality
    modal_positions = Set(StatsBase.sample(rng, 1:height, nmodal; replace=false))

    leaf = () -> begin
        if isnothing(basecase)
            randformula(rng, 0, alphabet, operators)
        else
            basecase(rng)
        end
    end

    # a subtree hanging from the spine, of exact height drawn uniformly in 0:h
    side = (h, md) -> randformula(
        rng,
        rand(rng, 0:h),
        alphabet,
        operators;
        maxmodaldepth=md,
        opweights=weights,
        basecase=basecase,
        mode=:exactheight,
    )

    # pos: current position on the spine
    # last: last effective modality placed on the spine
    # neg: whether the current position is in negative position
    # md: remaining modal depth
    function _spine(pos, last, neg, md)
        pos > height && return leaf()

        if pos in modal_positions
            # the effective modality must differ from the previous one
            effective = isnothing(last) ? rand(rng, [□, ◊]) : _dual(last)
            op = (polarity && neg) ? _dual(effective) : effective

            return SyntaxTree(op, _spine(pos + 1, effective, neg, md - 1))
        end

        op = StatsBase.sample(rng, nonmodal_ops, nonmodal_weights)

        if arity(op) == 1
            return SyntaxTree(op, _spine(pos + 1, last, xor(neg, _flips(op, 1)), md))
        end

        # the spine continues in a random child; the others are side subtrees,
        # living on different paths, so they can use all the remaining modal depth
        spine_child = rand(rng, 1:arity(op))

        chs = [
            i == spine_child ?
            _spine(pos + 1, last, xor(neg, _flips(op, i)), md) :
            side(height - pos, md) for i in 1:arity(op)
        ]

        return SyntaxTree(op, chs...)
    end

    return _spine(1, nothing, false, maxmodaldepth)
end
