using UUIDs
using SoleLogics: Atom, BooleanTruth, SyntaxBranch

isspartacusinstalled() = isfile(joinpath(@__DIR__, "spartacus/spartacus"))

function installspartacus()
    if !isspartacusinstalled()
        println("Installing Spartacus")
        run(`sh $(joinpath(@__DIR__, "install_spartacus.sh")) $(@__DIR__)`)
    end
end

# Modal systems decided through Spartacus. K, K4, T, S4, D and D4 are frame
# conditions on the single relation `a` (--reflexive, --transitive, --serial).
# S5 has no frame option in Spartacus (it needs symmetry); for one relation,
# S5-satisfiability coincides with satisfiability with the universal modality,
# so in S5 every □ is written as A ("in every world") and every ◊ as E ("in
# some world"), with early conflict detection off (see `spartacus_flags`).
const SPARTACUS_SYSTEMS = (:K, :K4, :T, :S4, :D, :D4, :S5)

"Spartacus's command line options for the frame conditions of `system`."
function spartacus_flags(system::Symbol)
    system in SPARTACUS_SYSTEMS ||
        throw(ArgumentError("system must be one of $(SPARTACUS_SYSTEMS), got $(system)"))
    system == :K4 && return ["--transitive"]
    system == :T && return ["--reflexive"]
    system == :S4 && return ["--reflexive", "--transitive"]
    system == :D && return ["--serial"]
    system == :D4 && return ["--serial", "--transitive"]
    # S5 goes through the universal modality, where Spartacus 1.1.3's early
    # conflict detection gives wrong "unsatisfiable" answers (found 2026-11-17:
    # Eq & r & (~Er | t) & Aq is reported unsatisfiable, yet one world with q,
    # r, t satisfies it; with --ecd=off the answer is right), so it is off there
    system == :S5 && return ["--ecd=off"]
    return String[]   # K
end

"""
    soletospartacus(φ; system=:K)

The formula `φ` in Spartacus's syntax: □ and ◊ on the relation `a`, or, in
S5, the universal modalities A and E.
"""
function soletospartacus(φ::Union{Atom,BooleanTruth,SyntaxBranch}; system::Symbol=:K)
    box, dia = system == :S5 ? (['A'], ['E']) : (['[', 'a', ']'], ['<', 'a', '>'])
    s = syntaxstring(φ)
    r = Vector{Char}()
    for c in s
        if c == '¬'
            push!(r, '~')
        elseif c == '∧'
            push!(r, '&')
        elseif c == '∨'
            push!(r, '|')
        elseif c == '→'
            push!(r, '-', '>')
        elseif c == '◊'
            append!(r, dia)
        elseif c == '□'
            append!(r, box)
        elseif c == '⊤'
            push!(r, '1')
        elseif c == '⊥'
            push!(r, '0')
        else
            push!(r, c)
        end
    end
    return String(r)
end

function ssat(
    φ::Union{Atom,BooleanTruth,SyntaxBranch};
    timeout::Union{Nothing,Int}=nothing,
    system::Symbol=:K,
)
    b = IOBuffer()
    s = joinpath(@__DIR__, "spartacus/spartacus")
    uuid = UUIDs.uuid4()
    filepath = "$(tempdir())/temp$uuid"
    touch(filepath)
    open(filepath, "w") do file
        write(file, soletospartacus(φ; system))
    end

    cmd = `$s --file="$filepath" $(spartacus_flags(system))`

    if isnothing(timeout)
        # run(pipeline(`$s --file="$filepath"`; stdout=b))
        run(pipeline(cmd; stdout=b))
        r = take!(b)
    else
        cmd = `$cmd --timeout=$timeout`
        run(pipeline(cmd; stdout=b))
        r = take!(b)
        if r[(lastindex(r) - 7):lastindex(r)] ==
            UInt8[0x54, 0x69, 0x6d, 0x65, 0x6f, 0x75, 0x74, 0x0a]
            @warn "Timeout\n"
            return nothing  # timeout
        end
    end
    rm(filepath)
    return r[(lastindex(r) - 12):lastindex(r)] == UInt8[
        0x0a,
        0x73,
        0x61,
        0x74,
        0x69,
        0x73,
        0x66,
        0x69,
        0x61,
        0x62,
        0x6c,
        0x65,
        0x0a,
    ]
end

function sunsat(φ::Union{Atom,BooleanTruth,SyntaxBranch}; system::Symbol=:K)
    return !ssat(φ; system=system)
end

function sval(φ::Union{Atom,BooleanTruth,SyntaxBranch}; system::Symbol=:K)
    return sunsat(¬(φ); system=system)
end
function sunval(φ::Union{Atom,BooleanTruth,SyntaxBranch}; system::Symbol=:K)
    return !sval(φ; system=system)
end

function seqv(
    φ::Union{Atom,BooleanTruth,SyntaxBranch},
    ψ::Union{Atom,BooleanTruth,SyntaxBranch};
    system::Symbol=:K,
)
    return sval(∧(→(φ, ψ), →(ψ, φ)); system=system)
end  # φ <=> ψ
function sent(
    φ::Union{Atom,BooleanTruth,SyntaxBranch},
    ψ::Union{Atom,BooleanTruth,SyntaxBranch};
    system::Symbol=:K,
)
    return sval(→(φ, ψ); system=system)
end  # φ => ψ

"""
Run Spartacus on `φ` and parse its own report: the answer (`true`, `false`, or
`nothing` on timeout), the internal total time in seconds (millisecond
resolution), the number of branches and of rule applications (0 when Spartacus
solves the problem before searching), and the wall-clock time of the call.

`options` are extra command line options of Spartacus (for instance
`["--exp-ord=[@nAE|<"]` applies the diamond rule last, `["--lazy=off"]`
disables lazy branching). With `showmodel=true` the model of a satisfiable
formula is requested and returned as `model`: a vector of nodes
`(; id, props, succ)` in Spartacus's own numbering (node 0 satisfies the
formula), where `succ` lists the successors through ordinary edges and
through blocked diamonds alike, before any reflexive or transitive closure.
Otherwise, or for unsatisfiable formulae, `model` is `nothing`.
"""
function spartacus_stats(φ; system::Symbol=:K, timeout::Int=60, options::Vector{String}=String[],
                         showmodel::Bool=false)
    exe = joinpath(@__DIR__, "spartacus", "spartacus")
    text = soletospartacus(φ; system)
    # Linux limits a single command line argument to 128 KB: long formulae
    # (3-CNF of modal depth 3 at high L/N) go through a temporary file
    tmp = nothing
    if sizeof(text) > 64_000
        tmp = joinpath(tempdir(), "spartacus_$(UUIDs.uuid4()).txt")
        write(tmp, text)
        cmd = `$exe --file=$tmp --timeout=$timeout $(spartacus_flags(system))`
    else
        cmd = `$exe --formula=$text --timeout=$timeout $(spartacus_flags(system))`
    end
    for o in options
        cmd = `$cmd $o`
    end
    showmodel && (cmd = `$cmd --showModel`)

    t0 = time_ns()
    out = try
        read(cmd, String)
    finally
        isnothing(tmp) || rm(tmp; force=true)
    end
    wall = (time_ns() - t0) / 1e9

    field(name) = (m = match(Regex("$(name):\\s*([0-9.]+)"), out);
                   isnothing(m) ? 0.0 : parse(Float64, m[1]))
    report = showmodel ? first(split(out, "--MODEL")) : out
    last = strip(split(strip(report), '\n')[end])
    answer = last == "satisfiable" ? true : last == "unsatisfiable" ? false : nothing
    model = (showmodel && answer === true) ? parse_spartacus_model(out) : nothing

    return (; answer, internal=field("Total time"), branches=Int(field("#Branches")),
            rules=Int(field("#Rule applications")), wall, model)
end

"""
Parse the `--showModel` output of Spartacus into a vector of nodes
`(; id, props, succ)`: `props` the propositions true at the node, `succ` the
ids of its successors (ordinary and blocked edges, every relation).
"""
function parse_spartacus_model(out::AbstractString)
    nodes = []
    id = -1
    props = String[]
    succ = Int[]
    inmodel = false
    flush!() = id >= 0 && push!(nodes, (; id, props, succ))
    for line in split(out, '\n')
        if startswith(line, "--MODEL")
            inmodel = true
        elseif inmodel && startswith(line, "Node ")
            flush!()
            id = parse(Int, split(strip(line[6:end]))[1])
            props = String[]
            succ = Int[]
        elseif inmodel && startswith(line, "propositions:")
            props = [String(strip(x)) for x in split(line[14:end], ',') if !isempty(strip(x))]
        elseif inmodel && (startswith(line, "successors:") || startswith(line, "blocked:"))
            body = line[(findfirst(':', line) + 1):end]
            for x in split(body, ',')
                x = strip(x)
                isempty(x) && continue
                push!(succ, parse(Int, split(x, ':')[end]))
            end
        end
    end
    flush!()
    return nodes
end
