# Spartacus, times with its own total time.
# In particular, the resolution is 1ms and we are not charging Spartacus 
# for the time it takes to launch. 

using UUIDs
using SoleLogics

const SPARTACUS = joinpath(@__DIR__, "..", "utilities", "spartacus", "spartacus")

"Spartacus's command line options for the frame conditions of `system`."
function spartacus_flags(system::Symbol)
    system == :K && return String[]
    system == :K4 && return ["--transitive"]
    system == :T && return ["--reflexive"]
    system == :S4 && return ["--reflexive", "--transitive"]
    system == :D && return ["--serial"]
    system == :D4 && return ["--serial", "--transitive"]
    throw(ArgumentError("unsupported system $(system)"))
end

"The formula `φ` in Spartacus's syntax (□ and ◊ on the relation `a`)."
function soletospartacus(φ)
    table = Dict('¬' => "~", '∧' => "&", '∨' => "|", '→' => "->", '◊' => "<a>", '□' => "[a]", '⊤' => "1", '⊥' => "0")
    return join(get(table, c, string(c)) for c in syntaxstring(φ))
end

"""
    spartacus_run(φ; system, timeout)

Decide the satisfiability of `φ` in `system`: `(; answer, internal)`, where
`answer` is `true` (satisfiable), `false` (unsatisfiable) or `nothing`
(timeout), and `internal` is Spartacus's own total time in seconds.
"""
function spartacus_run(φ; system::Symbol, timeout::Int)
    isfile(SPARTACUS) || error("Spartacus is not installed: from the root of the project, run " *
                               "bash src/utilities/installspartacus.sh src/utilities/")
    text = soletospartacus(φ)
    # a single command line argument is limited to 128 KB: long formulae go through a file
    tmp = nothing
    if sizeof(text) > 64000
        tmp = joinpath(tempdir(), "spartacus_$(UUIDs.uuid4()).txt")
        write(tmp, text)
        cmd = `$SPARTACUS --file=$tmp --timeout=$timeout $(spartacus_flags(system))`
    else
        cmd = `$SPARTACUS --formula=$text --timeout=$timeout $(spartacus_flags(system))`
    end
    out = try
        b = IOBuffer()
        p = run(pipeline(ignorestatus(cmd); stdout=b, stderr=devnull))
        # Spartacus 1.1.3 sometimes crashes with "unhandled exception: NotFound" on
        # reflexive and transitive frames (S4); the crash comes from backjumping, a search
        # optimization that does not change the answer, so the query is run again
        # without it (and the time of this second run is the one recorded)
        p.exitcode == 0 ? String(take!(b)) : read(`$cmd --backjumping=off`, String)
    finally
        isnothing(tmp) || rm(tmp; force=true)
    end
    m = match(r"Total time:\s*([0-9.]+)", out)
    internal = isnothing(m) ? 0.0 : parse(Float64, m[1])
    last = strip(split(strip(out), '\n')[end])
    answer = last == "satisfiable" ? true : last == "unsatisfiable" ? false : nothing
    return (; answer, internal)
end

"""
The formula whose satisfiability answers `problem` for the pair (φ1, φ2).

- SAT: φ1 (satisfiable);
- EQUIV: ¬((φ1 → φ2) ∧ (φ2 → φ1)) (not equivalent);
- ENTAIL: ¬(φ1 → φ2) (φ1 does not entail φ2).

The same formulae are used by `src/utilities/spartacus.jl` (`seqv`, `sent`).
"""
function spartacus_query(problem::Symbol, φ1, φ2)
    problem == :SAT && return φ1
    problem == :EQUIV && return ¬(∧(→(φ1, φ2), →(φ2, φ1)))
    problem == :ENTAIL && return ¬(→(φ1, φ2))
    throw(ArgumentError("problem must be SAT, EQUIV or ENTAIL"))
end
