using Random
using ThreadSafeDicts
using SoleLogics
using SoleLogics: AbstractKripkeStructure, AnyWorld, CheckAlgorithm
using SoleLogics: isgrounded, nworlds

import SoleLogics: check

struct LazyCheckAlgorithm <: CheckAlgorithm end
struct RandomLazyCheckAlgorithm <: CheckAlgorithm end

"""
This is a trial for improving the model checking algorithm provided by 
`SoleLogics.jl`.

See `src/utils/modal-logic/modal-logic.jl`.
"""
function check(
    ::LazyCheckAlgorithm,
    φ::SyntaxTree,
    i::AbstractKripkeStructure,
    w::Union{Nothing,AnyWorld,<:AbstractWorld} = nothing;
    use_memo::Union{Nothing,AbstractDict{<:Formula,<:Vector{<:Int}}} = nothing
)::Bool

    function _hasformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula
    )
        haskey(memo_structure, tree(φ))
    end

    function _readformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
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

    function _check(
        φ::SyntaxTree,
        i::AbstractKripkeStructure,
        w::AbstractWorld,
        memo::AbstractDict{<:Formula,<:Vector{<:Int}}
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
                "formula: $(syntaxstring(φ))."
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

See `src/utils/modal-logic/modal-logic.jl`.
"""
function check(
    ::RandomLazyCheckAlgorithm,
    φ::SyntaxTree,
    i::AbstractKripkeStructure,
    w::Union{Nothing,AnyWorld,<:AbstractWorld} = nothing;
    use_memo::Union{Nothing,AbstractDict{<:Formula,<:Vector{<:Int}}} = nothing,
    rng::Random.AbstractRNG = Xoshiro(666)
)::Bool

    function _hasformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
        φ::Formula
    )
        haskey(memo_structure, tree(φ))
    end

    function _readformula(
        memo_structure::AbstractDict{<:Formula,<:Vector{<:Int}},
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

    function _check(
        φ::SyntaxTree,
        i::AbstractKripkeStructure,
        w::AbstractWorld,
        memo::AbstractDict{<:Formula,<:Vector{<:Int}}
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
            (φ1, φ2) = φ.children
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
                "formula: $(syntaxstring(φ))."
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
