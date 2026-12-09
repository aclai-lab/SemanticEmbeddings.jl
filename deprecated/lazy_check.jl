using Random
using ThreadSafeDicts
using SoleLogics
using SoleLogics: AbstractKripkeStructure, AnyWorld, CheckAlgorithm
using SoleLogics: isgrounded, nworlds

import SoleLogics: check

struct LazyCheckAlgorithm <: CheckAlgorithm end
struct RandomLazyCheckAlgorithm <: CheckAlgorithm end
struct PessimisticLazyCheckAlgorithm <: CheckAlgorithm end
struct ShortestLazyCheckAlgorithm <: CheckAlgorithm end
struct MemoLazyCheckAlgorithm <: CheckAlgorithm end

"""
This is a trial for improving the model checking algorithm provided by 
`SoleLogics.jl`.

See `src/utils/modal-logic/modal-logic.jl`.
"""
function check(
    ::LazyCheckAlgorithm,
    φ::SyntaxTree,
    i::AbstractKripkeStructure,
    w::Union{Nothing,AnyWorld,<:AbstractWorld}=nothing;
    use_memo::Union{Nothing,AbstractDict{<:Formula,<:Vector{<:Int}}}=nothing,
)::Bool
    function _hasformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}}, φ::Formula
    )
        haskey(memo_structure, tree(φ))
    end

    function _readformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}}, φ::Formula
    )
        return memo_structure[tree(φ)]
    end

    function _initformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        nworlds::Int,
    )
        memo_structure[tree(φ)] = ones(Int, nworlds) .* -1
    end

    function _setformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        w,
        val,
    )
        memo_structure[tree(φ)][w.name] = val
    end

    function _check(
        φ::SyntaxTree,
        i::AbstractKripkeStructure,
        w::AbstractWorld,
        memo::AbstractDict{<:Formula,<:Vector{<:Int}},
    )
        if φ isa SyntaxLeaf
            _setformula!(memo, φ, w, istop(interpret(φ, i, w)))
        elseif token(φ) isa NamedConnective{:¬}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 0)
            else
                _setformula!(memo, φ, w, 1)
            end
        elseif token(φ) isa NamedConnective{:∨}
            φ1, φ2 = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 1)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:∧}
            φ1, φ2 = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, w, 0)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:→}
            φ1, φ2 = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, w, 1)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:◊}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            for wi in accessibles(i, w)
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo)
                end
                if _readformula(memo, φ1)[wi.name] == 1
                    _setformula!(memo, φ, w, 1)
                    break
                end
            end
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 0)
            end
        elseif token(φ) isa NamedConnective{:□}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            for wi in accessibles(i, w)
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo)
                end
                if _readformula(memo, φ1)[wi.name] == 0
                    _setformula!(memo, φ, w, 0)
                    break
                end
            end
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 1)
            end
        end
    end

    if isnothing(w)
        if !isgrounded(φ)
            error(
                "Please, specify a world in order to check non-grounded " *
                "formula: $(syntaxstring(φ)).",
            )
        end
        if nworlds(i) == 1
            w = first(allworlds(i))
        end
    end

    memo = begin
        if isnothing(use_memo)
            ThreadSafeDict{SyntaxTree,Vector{Int}}()
        else
            use_memo
        end
    end

    if !_hasformula(memo, φ)
        _initformula!(memo, φ, nworlds(i))
    end

    if w isa AnyWorld
        for wi in allworlds(i)
            if _readformula(memo, φ)[wi.name] == -1
                _check(φ, i, w, memo)
            end
            if _readformula(memo, φ)[wi.name] == 1
                return true
            end
        end
        return false
    end

    if _readformula(memo, φ)[w.name] == -1
        _check(φ, i, w, memo)
    end
    if _readformula(memo, φ)[w.name] == 1
        return true
    elseif _readformula(memo, φ)[w.name] == 0
        return false
    end
end

"""
This is a trial for improving the model checking algorithm provided by 
`SoleLogics.jl`.

MAIN IDEA: randomly choose the checking order.

See `src/utils/modal-logic/modal-logic.jl`.
"""
function check(
    ::RandomLazyCheckAlgorithm,
    φ::SyntaxTree,
    i::AbstractKripkeStructure,
    w::Union{Nothing,AnyWorld,<:AbstractWorld}=nothing;
    use_memo::Union{Nothing,AbstractDict{<:Formula,<:Vector{<:Int}}}=nothing,
    rng::Random.AbstractRNG=Xoshiro(666),
)::Bool
    function _hasformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}}, φ::Formula
    )
        haskey(memo_structure, tree(φ))
    end

    function _readformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}}, φ::Formula
    )
        return memo_structure[tree(φ)]
    end

    function _initformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        nworlds::Int,
    )
        memo_structure[tree(φ)] = ones(Int, nworlds) .* -1
    end

    function _setformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        w,
        val,
    )
        memo_structure[tree(φ)][w.name] = val
    end

    function _check(
        φ::SyntaxTree,
        i::AbstractKripkeStructure,
        w::AbstractWorld,
        memo::AbstractDict{<:Formula,<:Vector{<:Int}},
    )
        if φ isa SyntaxLeaf
            _setformula!(memo, φ, w, istop(interpret(φ, i, w)))
        elseif token(φ) isa NamedConnective{:¬}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 0)
            else
                _setformula!(memo, φ, w, 1)
            end
        elseif token(φ) isa NamedConnective{:∨}
            ## Without randomization
            # (φ1, φ2) = φ.children
            ## With randomization (1)
            # (φ1, φ2) = shuffle(collect(children(φ))) # takes time x5
            ## With randomization (2)
            rand(rng, Bool) ? (φ1, φ2) = φ.children : (φ2, φ1) = φ.children
            ##
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 1)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:∧}
            ## Without randomization
            # (φ1, φ2) = φ.children
            ## With randomization (1)
            # (φ1, φ2) = shuffle(collect(children(φ))) # takes time x5
            ## With randomization (2)
            rand(rng, Bool) ? (φ1, φ2) = φ.children : (φ2, φ1) = φ.children
            ##
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, w, 0)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:→}
            φ1, φ2 = φ.children
            ## Without randomization
            # if !_hasformula(memo, φ1)
            #     _initformula!(memo, φ1, nworlds(i))
            # end
            # if _readformula(memo, φ1)[w.name] == -1
            #     _check(φ1, i, w, memo)
            # end
            # if _readformula(memo, φ1)[w.name] == 0
            #     _setformula!(memo, φ, w, 1)
            # else
            #     if !_hasformula(memo, φ2)
            #         _initformula!(memo, φ2, nworlds(i))
            #     end
            #     if _readformula(memo, φ2)[w.name] == -1
            #         _check(φ2, i, w, memo)
            #     end
            #     _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            # end
            ## With randomization
            if rand(rng, Bool)
                if !_hasformula(memo, φ1)
                    _initformula!(memo, φ1, nworlds(i))
                end
                if _readformula(memo, φ1)[w.name] == -1
                    _check(φ1, i, w, memo)
                end
                if _readformula(memo, φ1)[w.name] == 0
                    _setformula!(memo, φ, w, 1)
                else
                    if !_hasformula(memo, φ2)
                        _initformula!(memo, φ2, nworlds(i))
                    end
                    if _readformula(memo, φ2)[w.name] == -1
                        _check(φ2, i, w, memo)
                    end
                    _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
                end
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                if _readformula(memo, φ2)[w.name] == 1
                    _setformula!(memo, φ, w, 1)
                else
                    if !_hasformula(memo, φ1)
                        _initformula!(memo, φ1, nworlds(i))
                    end
                    if _readformula(memo, φ1)[w.name] == -1
                        _check(φ1, i, w, memo)
                    end
                    if _readformula(memo, φ1)[w.name] == 0
                        _setformula!(memo, φ, w, 1)
                    else
                        _setformula!(memo, φ, w, 0)
                    end
                end
            end
            ##
        elseif token(φ) isa NamedConnective{:◊}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            ## Without randomization
            # for wi in accessibles(i, w)
            ## With randomization
            for wi in shuffle(accessibles(i, w))
                ##
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo)
                end
                if _readformula(memo, φ1)[wi.name] == 1
                    _setformula!(memo, φ, w, 1)
                    break
                end
            end
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 0)
            end
        elseif token(φ) isa NamedConnective{:□}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            ## Without randomization
            # for wi in accessibles(i, w)
            ## With randomization
            for wi in shuffle(accessibles(i, w))
                ##
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo)
                end
                if _readformula(memo, φ1)[wi.name] == 0
                    _setformula!(memo, φ, w, 0)
                    break
                end
            end
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 1)
            end
        end
    end

    if isnothing(w)
        if !isgrounded(φ)
            error(
                "Please, specify a world in order to check non-grounded " *
                "formula: $(syntaxstring(φ)).",
            )
        end
        if nworlds(i) == 1
            w = first(allworlds(i))
        end
    end

    memo = begin
        if isnothing(use_memo)
            ThreadSafeDict{SyntaxTree,Vector{Int}}()
        else
            use_memo
        end
    end

    if !_hasformula(memo, φ)
        _initformula!(memo, φ, nworlds(i))
    end

    if w isa AnyWorld
        for wi in allworlds(i)
            if _readformula(memo, φ)[wi.name] == -1
                _check(φ, i, w, memo)
            end
            if _readformula(memo, φ)[wi.name] == 1
                return true
            end
        end
        return false
    end

    if _readformula(memo, φ)[w.name] == -1
        _check(φ, i, w, memo)
    end
    if _readformula(memo, φ)[w.name] == 1
        return true
    elseif _readformula(memo, φ)[w.name] == 0
        return false
    end
end

"""
This is a trial for improving the model checking algorithm provided by 
`SoleLogics.jl`.

MAIN IDEA: when failing a check, randomly choose if changing expansion branch
based on a thershold (the algorithm always checks for threshold 1.0 in the end).

See `src/utils/modal-logic/modal-logic.jl`.
"""
function check(
    ::PessimisticLazyCheckAlgorithm,
    φ::SyntaxTree,
    i::AbstractKripkeStructure,
    w::Union{Nothing,AnyWorld,<:AbstractWorld}=nothing;
    use_memo::Union{Nothing,AbstractDict{<:Formula,<:Vector{<:Int}}}=nothing,
    rng::Random.AbstractRNG=Xoshiro(666),
    thresholds::Vector{Float64}=Vector{Float64}(), # Default RandomLazyCheckAlgorithm
)::Bool
    function _hasformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}}, φ::Formula
    )
        haskey(memo_structure, tree(φ))
    end

    function _readformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}}, φ::Formula
    )
        return memo_structure[tree(φ)]
    end

    function _initformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        nworlds::Int,
    )
        memo_structure[tree(φ)] = ones(Int, nworlds) .* -1
    end

    function _setformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        w,
        val,
    )
        memo_structure[tree(φ)][w.name] = val
    end

    function _check(
        φ::SyntaxTree,
        i::AbstractKripkeStructure,
        w::AbstractWorld,
        memo::AbstractDict{<:Formula,<:Vector{<:Int}},
        threshold::Float64=1.0,
    )
        if φ isa SyntaxLeaf
            _setformula!(memo, φ, w, istop(interpret(φ, i, w)))
        elseif token(φ) isa NamedConnective{:¬}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo, threshold)
            end
            # In case _readformula(memo, φ1)[w.name] is still -1, do nothing
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 0)
            elseif _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, w, 1)
            end
        elseif token(φ) isa NamedConnective{:∨}
            rand(rng, Bool) ? (φ1, φ2) = φ.children : (φ2, φ1) = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo, threshold)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 1)
                # In case _readformula(memo, φ1)[w.name] is still -1, or it is 0, 
                # randomly decide to check the other branch or not (i.e., keep -1)
            elseif rand(rng, Float64) <= threshold
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo, threshold)
                end
                # In case _readformula(memo, φ2)[w.name] is still -1, do nothing
                if _readformula(memo, φ2)[w.name] == 1
                    _setformula!(memo, φ, w, 1)
                end
                # In case _readformula(memo, φi)[w.name] are both 0, update to 0
                if _readformula(memo, φ1)[w.name] == 0 &&
                    _readformula(memo, φ2)[w.name] == 0
                    _setformula!(memo, φ, w, 0)
                end
            end
        elseif token(φ) isa NamedConnective{:∧}
            rand(rng, Bool) ? (φ1, φ2) = φ.children : (φ2, φ1) = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo, threshold)
            end
            if _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, w, 0)
                # In case _readformula(memo, φ1)[w.name] is still -1, or it is 1, 
                # randomly decide to check the other branch or not (i.e., keep -1)
            elseif rand(rng, Float64) <= threshold
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo, threshold)
                end
                # In case _readformula(memo, φ2)[w.name] is still -1, do nothing
                if _readformula(memo, φ2)[w.name] == 0
                    _setformula!(memo, φ, w, 0)
                end
                # In case _readformula(memo, φi)[w.name] are both 1, update to 1
                if _readformula(memo, φ1)[w.name] == 1 &&
                    _readformula(memo, φ2)[w.name] == 1
                    _setformula!(memo, φ, w, 1)
                end
            end
        elseif token(φ) isa NamedConnective{:→}
            φ1, φ2 = φ.children
            if rand(rng, Bool)
                if !_hasformula(memo, φ1)
                    _initformula!(memo, φ1, nworlds(i))
                end
                if _readformula(memo, φ1)[w.name] == -1
                    _check(φ1, i, w, memo)
                end
                if _readformula(memo, φ1)[w.name] == 0
                    _setformula!(memo, φ, w, 1)
                    # In case _readformula(memo, φ1)[w.name] is still -1, or it is 1, 
                    # randomly decide to check the other branch or not (i.e., keep -1)
                elseif rand(rng, Float64) <= threshold
                    if !_hasformula(memo, φ2)
                        _initformula!(memo, φ2, nworlds(i))
                    end
                    if _readformula(memo, φ2)[w.name] == -1
                        _check(φ2, i, w, memo)
                    end
                    # In case _readformula(memo, φ2)[w.name] is still -1, do nothing
                    if _readformula(memo, φ2)[w.name] == 1
                        _setformula!(memo, φ, w, 1)
                    end
                    # In case _readformula(memo, φ1)[w.name] is 1, and
                    # _readformula(memo, φ2)[w.name] is 0, update to 0
                    if _readformula(memo, φ1)[w.name] == 1 &&
                        _readformula(memo, φ2)[w.name] == 0
                        _setformula!(memo, φ, w, 0)
                    end
                end
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                if _readformula(memo, φ2)[w.name] == 1
                    _setformula!(memo, φ, w, 1)
                    # In case _readformula(memo, φ1)[w.name] is still -1, or it is 0, 
                    # randomly decide to check the other branch or not (i.e., keep -1)
                elseif rand(rng, Float64) <= threshold
                    if !_hasformula(memo, φ1)
                        _initformula!(memo, φ1, nworlds(i))
                    end
                    if _readformula(memo, φ1)[w.name] == -1
                        _check(φ1, i, w, memo)
                    end
                    if _readformula(memo, φ1)[w.name] == 0
                        _setformula!(memo, φ, w, 1)
                    end
                    # In case _readformula(memo, φ1)[w.name] is 1, and
                    # _readformula(memo, φ2)[w.name] is 0, update to 0
                    if _readformula(memo, φ1)[w.name] == 1 &&
                        _readformula(memo, φ2)[w.name] == 0
                        _setformula!(memo, φ, w, 0)
                    end
                end
            end
        elseif token(φ) isa NamedConnective{:◊}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            for wi in shuffle(accessibles(i, w))
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo)
                end
                if _readformula(memo, φ1)[wi.name] == 1
                    _setformula!(memo, φ, w, 1)
                    break
                    # In case _readformula(memo, φ1)[wi.name] is still -1, or it is 0, 
                    # randomly decide to check other worlds or not (i.e., keep -1)
                elseif rand(rng, Float64) > threshold
                    return nothing
                end
            end
            # If _readformula(memo, φ1)[wi.name] is still -1 for any of the worlds,
            # I cannot update to 0!
            for wi in accessibles(i, w)
                if _readformula(memo, φ1)[wi.name] == -1
                    return nothing
                end
            end
            # All _readformula(memo, φ1)[wi.name] are 0, I can update to 0
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 0)
            end
        elseif token(φ) isa NamedConnective{:□}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            for wi in shuffle(accessibles(i, w))
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo)
                end
                if _readformula(memo, φ1)[wi.name] == 0
                    _setformula!(memo, φ, w, 0)
                    break
                    # In case _readformula(memo, φ1)[wi.name] is still -1, or it is 0, 
                    # randomly decide to check other worlds or not (i.e., keep -1)
                elseif rand(rng, Float64) > threshold
                    return nothing
                end
            end
            # If _readformula(memo, φ1)[wi.name] is still -1 for any of the worlds,
            # I cannot update to 1!
            for wi in accessibles(i, w)
                if _readformula(memo, φ1)[wi.name] == -1
                    return nothing
                end
            end
            # All _readformula(memo, φ1)[wi.name] are 0, I can update to 1
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 1)
            end
        end
    end

    if isnothing(w)
        if !isgrounded(φ)
            error(
                "Please, specify a world in order to check non-grounded " *
                "formula: $(syntaxstring(φ)).",
            )
        end
        if nworlds(i) == 1
            w = first(allworlds(i))
        end
    end

    memo = begin
        if isnothing(use_memo)
            ThreadSafeDict{SyntaxTree,Vector{Int}}()
        else
            use_memo
        end
    end

    if !_hasformula(memo, φ)
        _initformula!(memo, φ, nworlds(i))
    end

    if w isa AnyWorld
        for wi in allworlds(i)
            for threshold in thresholds
                if _readformula(memo, φ)[w.name] == 1
                    return true
                elseif _readformula(memo, φ)[w.name] == 0
                    return false
                end
                _check(φ, i, w, memo, threshold)
            end
            if _readformula(memo, φ)[wi.name] == -1
                _check(φ, i, w, memo)
            end
            if _readformula(memo, φ)[wi.name] == 1
                return true
            end
        end
        return false
    end

    for threshold in thresholds
        if _readformula(memo, φ)[w.name] == 1
            return true
        elseif _readformula(memo, φ)[w.name] == 0
            return false
        end
        _check(φ, i, w, memo, threshold)
    end
    if _readformula(memo, φ)[w.name] == -1
        _check(φ, i, w, memo)
    end
    if _readformula(memo, φ)[w.name] == 1
        return true
    elseif _readformula(memo, φ)[w.name] == 0
        return false
    else
        error("Unexpected error.")
    end
end

"""
This is a trial for improving the model checking algorithm provided by 
`SoleLogics.jl`.

MAIN IDEA: always choose the shortest subformula.

See `src/utils/modal-logic/modal-logic.jl`.
"""
function check(
    ::ShortestLazyCheckAlgorithm,
    φ::SyntaxTree,
    i::AbstractKripkeStructure,
    w::Union{Nothing,AnyWorld,<:AbstractWorld}=nothing;
    use_memo::Union{Nothing,AbstractDict{<:Formula,<:Vector{<:Int}}}=nothing
)::Bool
    function _hasformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}}, φ::Formula
    )
        haskey(memo_structure, tree(φ))
    end

    function _readformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}}, φ::Formula
    )
        return memo_structure[tree(φ)]
    end

    function _initformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        nworlds::Int,
    )
        memo_structure[tree(φ)] = ones(Int, nworlds) .* -1
    end

    function _setformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        w,
        val,
    )
        memo_structure[tree(φ)][w.name] = val
    end

    function _check(
        φ::SyntaxTree,
        i::AbstractKripkeStructure,
        w::AbstractWorld,
        memo::AbstractDict{<:Formula,<:Vector{<:Int}},
    )
        if φ isa SyntaxLeaf
            _setformula!(memo, φ, w, istop(interpret(φ, i, w)))
        elseif token(φ) isa NamedConnective{:¬}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 0)
            else
                _setformula!(memo, φ, w, 1)
            end
        elseif token(φ) isa NamedConnective{:∨}
            (φ1, φ2) = φ.children
            height(φ1) < height(φ2) ? (φ1, φ2) = φ.children : (φ2, φ1) = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 1)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:∧}
            (φ1, φ2) = φ.children
            height(φ1) < height(φ2) ? (φ1, φ2) = φ.children : (φ2, φ1) = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, w, 0)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:→}
            φ1, φ2 = φ.children
            if height(φ1) < height(φ2)
                if !_hasformula(memo, φ1)
                    _initformula!(memo, φ1, nworlds(i))
                end
                if _readformula(memo, φ1)[w.name] == -1
                    _check(φ1, i, w, memo)
                end
                if _readformula(memo, φ1)[w.name] == 0
                    _setformula!(memo, φ, w, 1)
                else
                    if !_hasformula(memo, φ2)
                        _initformula!(memo, φ2, nworlds(i))
                    end
                    if _readformula(memo, φ2)[w.name] == -1
                        _check(φ2, i, w, memo)
                    end
                    _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
                end
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                if _readformula(memo, φ2)[w.name] == 1
                    _setformula!(memo, φ, w, 1)
                else
                    if !_hasformula(memo, φ1)
                        _initformula!(memo, φ1, nworlds(i))
                    end
                    if _readformula(memo, φ1)[w.name] == -1
                        _check(φ1, i, w, memo)
                    end
                    if _readformula(memo, φ1)[w.name] == 0
                        _setformula!(memo, φ, w, 1)
                    else
                        _setformula!(memo, φ, w, 0)
                    end
                end
            end
        elseif token(φ) isa NamedConnective{:◊}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            for wi in accessibles(i, w)
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo)
                end
                if _readformula(memo, φ1)[wi.name] == 1
                    _setformula!(memo, φ, w, 1)
                    break
                end
            end
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 0)
            end
        elseif token(φ) isa NamedConnective{:□}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            for wi in accessibles(i, w)
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo)
                end
                if _readformula(memo, φ1)[wi.name] == 0
                    _setformula!(memo, φ, w, 0)
                    break
                end
            end
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 1)
            end
        end
    end

    if isnothing(w)
        if !isgrounded(φ)
            error(
                "Please, specify a world in order to check non-grounded " *
                "formula: $(syntaxstring(φ)).",
            )
        end
        if nworlds(i) == 1
            w = first(allworlds(i))
        end
    end

    memo = begin
        if isnothing(use_memo)
            ThreadSafeDict{SyntaxTree,Vector{Int}}()
        else
            use_memo
        end
    end

    if !_hasformula(memo, φ)
        _initformula!(memo, φ, nworlds(i))
    end

    if w isa AnyWorld
        for wi in allworlds(i)
            if _readformula(memo, φ)[wi.name] == -1
                _check(φ, i, w, memo)
            end
            if _readformula(memo, φ)[wi.name] == 1
                return true
            end
        end
        return false
    end

    if _readformula(memo, φ)[w.name] == -1
        _check(φ, i, w, memo)
    end
    if _readformula(memo, φ)[w.name] == 1
        return true
    elseif _readformula(memo, φ)[w.name] == 0
        return false
    end
end

"""
This is a trial for improving the model checking algorithm provided by 
`SoleLogics.jl`.

MAIN IDEA: always choose the shortest subformula (height is memoized).

See `src/utils/modal-logic/modal-logic.jl`.
"""
function check(
    ::MemoLazyCheckAlgorithm,
    φ::SyntaxTree,
    i::AbstractKripkeStructure,
    w::Union{Nothing,AnyWorld,<:AbstractWorld}=nothing;
    use_memo::Union{Nothing,AbstractDict{<:Formula,<:Vector{<:Int}}}=nothing,
    heights::Union{Nothing,AbstractDict{<:Formula,<:Int}}=nothing
)::Bool
    function _hasformula(
        memo_structure::Union{
            AbstractDict{<:Formula,<:Vector{<:Int}},
            AbstractDict{<:Formula,<:Int}
        },
        φ::Formula
    )
        haskey(memo_structure, tree(φ))
    end

    function _readformula(
        memo_structure::Union{
            AbstractDict{<:Formula,<:Vector{<:Int}},
            AbstractDict{<:Formula,<:Int}
        },
        φ::Formula
    )
        return memo_structure[tree(φ)]
    end

    function _initformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        nworlds::Int
    )
        memo_structure[tree(φ)] = ones(Int, nworlds) .* -1
    end

    function _setformula!(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula,
        w,
        val
    )
        memo_structure[tree(φ)][w.name] = val
    end

    function _setformula!(
        memo_structure::AbstractDict{<:Formula,<:Int},
        φ::Formula,
        val
    )
        memo_structure[tree(φ)] = val
    end

    function _check(
        φ::SyntaxTree,
        i::AbstractKripkeStructure,
        w::AbstractWorld,
        memo::AbstractDict{<:Formula,<:Vector{<:Int}},
        heights::AbstractDict{<:Formula,<:Int},
    )
        if φ isa SyntaxLeaf
            _setformula!(memo, φ, w, istop(interpret(φ, i, w)))
        elseif token(φ) isa NamedConnective{:¬}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo, heights)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 0)
            else
                _setformula!(memo, φ, w, 1)
            end
        elseif token(φ) isa NamedConnective{:∨}
            (φ1, φ2) = φ.children
            !_hasformula(heights, φ1) && _setformula!(heights, φ1, height(φ1))
            !_hasformula(heights, φ2) && _setformula!(heights, φ2, height(φ2))
            if _readformula(heights, φ1) < _readformula(heights, φ2)
                (φ1, φ2) = φ.children
            else
                (φ2, φ1) = φ.children
            end
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo, heights)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, w, 1)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo, heights)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:∧}
            (φ1, φ2) = φ.children
            !_hasformula(heights, φ1) && _setformula!(heights, φ1, height(φ1))
            !_hasformula(heights, φ2) && _setformula!(heights, φ2, height(φ2))
            if _readformula(heights, φ1) < _readformula(heights, φ2)
                (φ1, φ2) = φ.children
            else
                (φ2, φ1) = φ.children
            end
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo, heights)
            end
            if _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, w, 0)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo, heights)
                end
                _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:→}
            φ1, φ2 = φ.children
            !_hasformula(heights, φ1) && _setformula!(heights, φ1, height(φ1))
            !_hasformula(heights, φ2) && _setformula!(heights, φ2, height(φ2))
            if _readformula(heights, φ1) < _readformula(heights, φ2)
                if !_hasformula(memo, φ1)
                    _initformula!(memo, φ1, nworlds(i))
                end
                if _readformula(memo, φ1)[w.name] == -1
                    _check(φ1, i, w, memo, heights)
                end
                if _readformula(memo, φ1)[w.name] == 0
                    _setformula!(memo, φ, w, 1)
                else
                    if !_hasformula(memo, φ2)
                        _initformula!(memo, φ2, nworlds(i))
                    end
                    if _readformula(memo, φ2)[w.name] == -1
                        _check(φ2, i, w, memo, heights)
                    end
                    _setformula!(memo, φ, w, _readformula(memo, φ2)[w.name])
                end
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(i))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo, heights)
                end
                if _readformula(memo, φ2)[w.name] == 1
                    _setformula!(memo, φ, w, 1)
                else
                    if !_hasformula(memo, φ1)
                        _initformula!(memo, φ1, nworlds(i))
                    end
                    if _readformula(memo, φ1)[w.name] == -1
                        _check(φ1, i, w, memo, heights)
                    end
                    if _readformula(memo, φ1)[w.name] == 0
                        _setformula!(memo, φ, w, 1)
                    else
                        _setformula!(memo, φ, w, 0)
                    end
                end
            end
        elseif token(φ) isa NamedConnective{:◊}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            for wi in accessibles(i, w)
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo, heights)
                end
                if _readformula(memo, φ1)[wi.name] == 1
                    _setformula!(memo, φ, w, 1)
                    break
                end
            end
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 0)
            end
        elseif token(φ) isa NamedConnective{:□}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(i))
            end
            for wi in accessibles(i, w)
                if _readformula(memo, φ1)[wi.name] == -1
                    _check(φ1, i, wi, memo, heights)
                end
                if _readformula(memo, φ1)[wi.name] == 0
                    _setformula!(memo, φ, w, 0)
                    break
                end
            end
            if _readformula(memo, φ)[w.name] == -1
                _setformula!(memo, φ, w, 1)
            end
        end
    end

    if isnothing(w)
        if !isgrounded(φ)
            error(
                "Please, specify a world in order to check non-grounded " *
                "formula: $(syntaxstring(φ)).",
            )
        end
        if nworlds(i) == 1
            w = first(allworlds(i))
        end
    end

    memo = begin
        if isnothing(use_memo)
            ThreadSafeDict{SyntaxTree,Vector{Int}}()
        else
            use_memo
        end
    end

    heights = begin
        if isnothing(heights)
            ThreadSafeDict{SyntaxTree,Int}()
        else
            heights
        end
    end

    if !_hasformula(memo, φ)
        _initformula!(memo, φ, nworlds(i))
    end

    if w isa AnyWorld
        for wi in allworlds(i)
            if _readformula(memo, φ)[wi.name] == -1
                _check(φ, i, w, memo, heights)
            end
            if _readformula(memo, φ)[wi.name] == 1
                return true
            end
        end
        return false
    end

    if _readformula(memo, φ)[w.name] == -1
        _check(φ, i, w, memo, heights)
    end
    if _readformula(memo, φ)[w.name] == 1
        return true
    elseif _readformula(memo, φ)[w.name] == 0
        return false
    end
end
