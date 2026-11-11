# Bitset model checking (draft).
#
# A Kripke model with at most 64 worlds becomes a `BitsetModel`: for every world
# the set of its successors, and for every propositional letter the set of
# worlds where it holds, each as a UInt64 bitmask (bit i-1 = i-th world). A
# formula is compiled once into a postfix program (`BitsetFormula`); evaluating
# it on a model computes, bottom-up, the set of worlds where every subformula
# holds, with one machine word per subformula and no allocation:
#   ¬, ∧, ∨, → are single bitwise operations;
#   ◊ψ holds at w iff succ(w) ∩ [ψ] ≠ ∅, □ψ iff succ(w) ⊆ [ψ].
# The cost is O(|φ|·|W|) word operations per (formula, model) pair.
#
# Truth is read at the root, which must be `World(1)` (as everywhere in the
# project). Results agree with `check(MemoLazyCheckAlgorithm(), φ, m, World(1))`.

using SoleLogics

struct BitsetModel
    n::Int
    succ::Vector{UInt64}
    atoms::Vector{UInt64}   # one mask per letter, in the order of the alphabet
end

"""
    BitsetModel(m, AP; ROOT_WORLD=SoleLogics.World(1))

The bitset form of the Kripke model `m` over the letters `AP`; `ROOT_WORLD`
becomes world index 1 (bit 0).
"""
function BitsetModel(m, AP::AbstractVector{<:Atom}; ROOT_WORLD=SoleLogics.World(1))
    ws = collect(SoleLogics.allworlds(m))
    length(ws) <= 64 || throw(ArgumentError("a bitset model has at most 64 worlds, got $(length(ws))"))
    # the root first, then the other worlds in their natural order
    ws = vcat([ROOT_WORLD], filter(!=(ROOT_WORLD), ws))
    index = Dict(w => i for (i, w) in enumerate(ws))

    succ = zeros(UInt64, length(ws))
    for (i, w) in enumerate(ws), v in SoleLogics.accessibles(m, w)
        succ[i] |= UInt64(1) << (index[v] - 1)
    end
    atoms = zeros(UInt64, length(AP))
    for (a, p) in enumerate(AP), (i, w) in enumerate(ws)
        check(p, m, w) && (atoms[a] |= UInt64(1) << (i - 1))
    end
    return BitsetModel(length(ws), succ, atoms)
end

# opcodes of the postfix program
const OP_ATOM, OP_TOP, OP_BOT, OP_NOT, OP_AND, OP_OR, OP_IMP, OP_DIA, OP_BOX = 0x00:0x08

struct BitsetFormula
    ops::Vector{UInt8}
    args::Vector{Int}   # the letter index for OP_ATOM, 0 otherwise
    depth::Int          # maximum stack depth needed
end

"""
    BitsetFormula(φ, AP)

Compile `φ` (letters in `AP`; connectives ¬ ∧ ∨ → ◊ □; ⊤ and ⊥) into a postfix
program for `bitset_check`.
"""
function BitsetFormula(φ, AP::AbstractVector{<:Atom})
    letter = Dict(p => i for (i, p) in enumerate(AP))
    ops = UInt8[]
    args = Int[]
    depth = 0
    maxdepth = 0
    push(op, arg, delta) = (push!(ops, op); push!(args, arg);
                            depth += delta; maxdepth = max(maxdepth, depth))

    function emit(ψ)
        if ψ isa Atom
            haskey(letter, ψ) || throw(ArgumentError("letter $(ψ) is not in the alphabet"))
            push(OP_ATOM, letter[ψ], 1)
        elseif ψ isa SoleLogics.BooleanTruth
            push(istop(ψ) ? OP_TOP : OP_BOT, 0, 1)
        else
            op = token(ψ)
            chs = children(ψ)
            foreach(emit, chs)
            if op == NEGATION
                push(OP_NOT, 0, 0)
            elseif op == CONJUNCTION || op == DISJUNCTION || op == IMPLICATION
                code = op == CONJUNCTION ? OP_AND : op == DISJUNCTION ? OP_OR : OP_IMP
                # n-ary connectives fold left
                for _ in 2:length(chs)
                    push(code, 0, -1)
                end
            elseif op == DIAMOND
                push(OP_DIA, 0, 0)
            elseif op == BOX
                push(OP_BOX, 0, 0)
            else
                throw(ArgumentError("unsupported connective $(op)"))
            end
        end
    end

    emit(φ)
    return BitsetFormula(ops, args, maxdepth)
end

"""
    bitset_check(f, m, stack) -> Bool

Whether the compiled formula `f` holds at the root of the bitset model `m`.
`stack` is a scratch vector of at least `f.depth` words, reused across calls.
"""
function bitset_check(f::BitsetFormula, m::BitsetModel, stack::Vector{UInt64})
    full = m.n == 64 ? typemax(UInt64) : (UInt64(1) << m.n) - 1
    sp = 0
    @inbounds for k in eachindex(f.ops)
        op = f.ops[k]
        if op == OP_ATOM
            sp += 1; stack[sp] = m.atoms[f.args[k]]
        elseif op == OP_TOP
            sp += 1; stack[sp] = full
        elseif op == OP_BOT
            sp += 1; stack[sp] = UInt64(0)
        elseif op == OP_NOT
            stack[sp] = ~stack[sp] & full
        elseif op == OP_AND
            sp -= 1; stack[sp] &= stack[sp + 1]
        elseif op == OP_OR
            sp -= 1; stack[sp] |= stack[sp + 1]
        elseif op == OP_IMP
            sp -= 1; stack[sp] = (~stack[sp] & full) | stack[sp + 1]
        elseif op == OP_DIA
            x = stack[sp]; r = UInt64(0)
            for w in 1:m.n
                (m.succ[w] & x) != 0 && (r |= UInt64(1) << (w - 1))
            end
            stack[sp] = r
        else # OP_BOX
            x = stack[sp]; r = UInt64(0)
            for w in 1:m.n
                (m.succ[w] & ~x) == 0 && (r |= UInt64(1) << (w - 1))
            end
            stack[sp] = r
        end
    end
    return (stack[1] & UInt64(1)) != 0
end

bitset_check(f::BitsetFormula, m::BitsetModel) = bitset_check(f, m, Vector{UInt64}(undef, f.depth))
