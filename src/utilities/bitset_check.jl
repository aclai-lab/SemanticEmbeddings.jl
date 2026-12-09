# Draft of a Bitset model checking.
#
# A Kripke model with at most 64 worlds becomes a `BitsetModel`;
# the successors of every world and the propositional letters holding on them 
# are encoded as a UInt64 bitmask.
# 
# A formula is compiled once into a postfix program (called `BitsetFormula`); 
# for example, φ = ◊p ∧ ¬q becomes φ = p ◊ q ¬ ∧, which can easily be parsed 
# by leveraging a stack whose number of elements is limited.
#
# This encoding for a BitsetFormula naturally allows for a bottom up parsing
# via leveraging a stack; every time we read a new command (see the opcodes 
# below) we update a bit mask to keep track of the set of worlds where every 
# subformula holds.
#
# The truth is read at the root of the construction.

using SoleLogics

struct BitsetModel
    n::Int
    succ::Vector{UInt64}    # this encodes a KripkeFrame
    atoms::Vector{UInt64}   # every mask encodes where a letter is true
end

"""
    BitsetModel(m, AP; ROOT_WORLD=SoleLogics.World(1))

The bitset form of the Kripke model `m` over the letters `AP`.
`ROOT_WORLD` is encoded in the very first bit (the lowest, 0th bit).
"""
function BitsetModel(
    m, AP::AbstractVector{<:Atom}; ROOT_WORLD=SoleLogics.World(1)
)
    ws = collect(SoleLogics.allworlds(m))

    # TODO: a BitsetModel could be generalized to handle wider registries;
    # this reminds of Julia's SmallVectors
    length(ws) <= 64 || throw(
        ArgumentError(
            "a bitset model has at most 64 worlds, got $(length(ws))"
        ),
    )

    # collect all the original SoleLogics' worlds, but ensure that the root 
    # is in the first position
    ws = vcat([ROOT_WORLD], filter(!=(ROOT_WORLD), ws))
    index = Dict(w => i for (i, w) in enumerate(ws))

    # fill the bits corresponding to successors
    succ = zeros(UInt64, length(ws))
    for (i, w) in enumerate(ws), v in SoleLogics.accessibles(m, w)
        succ[i] |= UInt64(1) << (index[v] - 1)
    end

    # use the naive checker to lookup whether p (the a-th number) is true 
    # on m, w (w is the i-th world)
    atoms = zeros(UInt64, length(AP))
    for (a, p) in enumerate(AP), (i, w) in enumerate(ws)
        check(p, m, w) && (atoms[a] |= UInt64(1) << (i - 1))
    end
    return BitsetModel(length(ws), succ, atoms)
end

# opcodes of the postfix program
const OP_ATOM, OP_TOP, OP_BOT, OP_NOT, OP_AND, OP_OR, OP_IMP, OP_DIA, OP_BOX =
    0x00:0x08

struct BitsetFormula
    ops::Vector{UInt8}
    args::Vector{Int}   # the letter index for OP_ATOM, 0 otherwise
    depth::Int          # maximum stack depth needed for postfix encoding
end

"""
    BitsetFormula(φ, AP::AbstractVector{<:Atom})

Compile `φ` (letters in `AP`; connectives ¬ ∧ ∨ → ◊ □; ⊤ and ⊥) into a postfix
program for `bitset_check`.
"""
function BitsetFormula(φ, AP::AbstractVector{<:Atom})
    # associate each proposition p to its position i
    letter = Dict(p => i for (i, p) in enumerate(AP))
    # each connective is encoded as a short;
    # we can do this only because we have no more than 8 connectives
    ops = UInt8[]
    # this is filled with a letter position (see letter[ψ] below) or a 0-mask 
    # for all the other instructions
    args = Int[]

    depth = 0
    maxdepth = 0

    # Julia's Formatter might propose a strange formattation here, depending 
    # on the style; this is just an utility 
    push(op, arg, delta) = (push!(ops, op);
    push!(args, arg);
    depth += delta;
    maxdepth = max(maxdepth, depth))

    # append one new instruction (one operator and its arguments) and also 
    # remember how it affects the height of the stack used to parse the 
    # postfix notation;
    # when emitting a OP_ATOM command, we are adding a letter ψ to the stack,
    # so its height increases by 1;
    # when emitting a unary operator, the height does not change and, instead,
    # emitting a binary operator digests 2 arguments into 1, so the height 
    # decreases by 1.
    function emit_op(op, arg, effect)
        push!(ops, op)
        push!(args, arg)
        depth += effect
        maxdepth = max(maxdepth, depth)
        return nothing
    end

    # this is essentially a post order visit of ψ's SyntaxTree
    function emit(ψ)
        if ψ isa Atom
            haskey(letter, ψ) ||
                throw(ArgumentError("letter $(ψ) is not in the alphabet"))
            emit_op(OP_ATOM, letter[ψ], +1)
        elseif ψ isa SoleLogics.BooleanTruth
            emit_op(istop(ψ) ? OP_TOP : OP_BOT, 0, +1)
        else
            op = token(ψ)
            chs = children(ψ)

            # beware! after this call, all the results are ordered on the stack
            # ready to be digested by the current node (op)
            foreach(emit, chs)

            if op == NEGATION
                emit_op(OP_NOT, 0, 0)
            elseif op == DIAMOND
                emit_op(OP_DIA, 0, 0)
            elseif op == BOX
                emit_op(OP_BOX, 0, 0)
            elseif op == CONJUNCTION || op == DISJUNCTION || op == IMPLICATION
                code = if op == CONJUNCTION
                    OP_AND
                elseif op == DISJUNCTION
                    OP_OR
                else
                    OP_IMP
                end

                # this is a foldl: ((c1 op c2) op c3) op c4
                for _ in 2:length(chs)
                    emit_op(code, 0, -1)
                end
            else
                throw(ArgumentError("unsupported connective $(op)"))
            end
        end
    end

    emit(φ)
    return BitsetFormula(ops, args, maxdepth)
end

"""
    function bitset_check(f::BitsetFormula, m::BitsetModel, stack::Vector{UInt64})::Bool 

Whether the compiled formula `f` holds at the root of the bitset model `m`.

We can see `f` as a postfix program that is run left-to-right on a stack of sets
of worlds; every set is a 64-bit mask, and the bit `(#w - 1)`-th encodes the
fact that a subformula of `f` is true on the world `#w`-th world.

Each instruction pushes the mask corresponding to a leaf (a letter) or replaces
the masks of its operands with the set of the subformula they form (e.g., 
ψ ϕ ∧ ¬ is replaced with a new ψ' ¬).

The `stack` is implemented as a vector of at least `f.depth` masks, reused 
across calls to prevent allocating memory.
"""
function bitset_check(f::BitsetFormula, m::BitsetModel, stack::Vector{UInt64})
    # the set of all worlds of m
    # 111111... [64 times] by default, or less if I have less worlds
    # e.g.: if I have 4 worlds, then (UInt64(1) << 4) - 1 is 0x000...000f
    # or 0000000000000000000000000000000000000000000000000000000000001111
    full = m.n == 64 ? typemax(UInt64) : (UInt64(1) << m.n) - 1

    sp = 0 # a funny stack pointer

    # @inbounds because we already keep track of the bounds within f
    @inbounds for k in eachindex(f.ops)
        op = f.ops[k]
        if op == OP_ATOM
            # this is the only case in which f.args[k] is not a trivial 0
            sp += 1
            stack[sp] = m.atoms[f.args[k]] # see BitsetFormula constructor
        elseif op == OP_TOP
            sp += 1
            stack[sp] = full
        elseif op == OP_BOT
            sp += 1
            stack[sp] = UInt64(0)
        elseif op == OP_NOT
            stack[sp] = ~stack[sp] & full
        elseif op == OP_AND
            sp -= 1
            stack[sp] &= stack[sp + 1]
        elseif op == OP_OR
            sp -= 1
            stack[sp] |= stack[sp + 1]
        elseif op == OP_IMP
            sp -= 1
            stack[sp] = (~stack[sp] & full) | stack[sp + 1]
        elseif op == OP_DIA
            # ◊ψ holds at w when some successor of w satisfies ψ
            # that is, succ(w) ∩ [ψ] is not empty
            x = stack[sp]
            r = UInt64(0)
            for w in 1:(m.n)
                # remember that succ is 1-based while masks starts from 0
                (m.succ[w] & x) != 0 && (r |= UInt64(1) << (w - 1))
            end
            stack[sp] = r
        else # OP_BOX
            # succ(w) ∩ ¬[ψ] is empty
            x = stack[sp]
            r = UInt64(0)
            for w in 1:(m.n)
                (m.succ[w] & ~x) == 0 && (r |= UInt64(1) << (w - 1))
            end
            stack[sp] = r
        end
    end

    # the set of worlds where f holds is the only one left (this is f's root)
    return (stack[1] & UInt64(1)) != 0
end

function bitset_check(f::BitsetFormula, m::BitsetModel)
    return bitset_check(f, m, Vector{UInt64}(undef, f.depth))
end
