using ThreadSafeDicts
using SoleLogics
using SoleLogics: AbstractKripkeStructure, AnyWorld, CheckAlgorithm
using SoleLogics: isgrounded, nworlds

import SoleLogics: check

struct LazyCheckAlgorithm <: CheckAlgorithm end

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
        idx,
        val
    )
        memo_structure[tree(φ)][idx] = val
    end

    function _check(
        φ::SyntaxTree,
        i::AbstractKripkeStructure,
        w::AbstractWorld,
        memo::AbstractDict{<:Formula,<:Vector{<:Int}}
    )
        if φ isa SyntaxLeaf
            _setformula!(memo, φ, wi.name, istop(interpret(φ, i, wi)))
        elseif token(φ) isa NamedConnective{:¬}
            φ1 = φ.children[1]
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(frame(i)))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, wi.name, 0)
            else
                _setformula!(memo, φ, wi.name, 1)
            end 
        elseif token(φ) isa NamedConnective{:∨}
            φ1, φ2 = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(frame(i)))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 1
                _setformula!(memo, φ, wi.name, 1)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(frame(i)))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, wi.name, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:∧}
            φ1, φ2 = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(frame(i)))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, wi.name, 0)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(frame(i)))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, wi.name, _readformula(memo, φ2)[w.name])
            end
        elseif token(φ) isa NamedConnective{:→}
            φ1, φ2 = φ.children
            if !_hasformula(memo, φ1)
                _initformula!(memo, φ1, nworlds(frame(i)))
            end
            if _readformula(memo, φ1)[w.name] == -1
                _check(φ1, i, w, memo)
            end
            if _readformula(memo, φ1)[w.name] == 0
                _setformula!(memo, φ, wi.name, 1)
            else
                if !_hasformula(memo, φ2)
                    _initformula!(memo, φ2, nworlds(frame(i)))
                end
                if _readformula(memo, φ2)[w.name] == -1
                    _check(φ2, i, w, memo)
                end
                _setformula!(memo, φ, wi.name, _readformula(memo, φ2)[w.name])
            end              
        end
    end

    if isnothing(w) || w isa AnyWorld
        if !isgrounded(φ)
            error(
                "Please, specify a world in order to check non-grounded " *
                "formula: $(syntaxstring(φ))."
            )
        end
        if nworlds(frame(i)) == 1
            wi = first(allworlds(frame(i)))
        end
    else
        wi = w
    end
   
    memo = begin
        if isnothing(use_memo)
            ThreadSafeDict{SyntaxTree,Vector{Int}}()
        else
            use_memo
        end
    end

    if !_hasformula(memo, φ)
        _initformula!(memo, φ, nworlds(frame(i)))
    end
    if _readformula(memo, φ)[wi.name] == -1
        _check(φ, i, wi, memo)
    end
    if _readformula(memo, φ)[wi.name] == 1
        return true
    elseif _readformula(memo, φ)[wi.name] == 0
        return false
    end
end
