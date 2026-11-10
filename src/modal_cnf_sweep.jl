# Hard formulae for Spartacus: random modal k-CNF (src/utilities/modal_cnf.jl)
# swept over the number of clauses L, with Spartacus's own effort measures
# (internal time, branches, rule applications) and, optionally, the errors of
# a set of models (a base) on satisfiability.
#
# For every L in --clauses, --samples formulae are generated and solved; the
# per-formula results go to <out>_formulae.csv and the per-L summary to
# <out>_summary.csv (and to stdout).
#
# julia --project=. -t auto src/modal_cnf_sweep.jl --system K --atoms 4 --depth 2 --clauses 4 8 16 32 64 --samples 100 --out results/modal_cnf/K
# julia --project=. -t auto src/modal_cnf_sweep.jl --system T --models experiments/<run>/similarities/models_....jls --out results/modal_cnf/T

include(joinpath(@__DIR__, "pipeline", "common.jl"))
include(joinpath(@__DIR__, "utilities", "modal_cnf.jl"))

using Statistics

const CNF_LETTERS = ["p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"]

function parse_cnf_commandline()
    s = ArgParseSettings(; description="Random modal k-CNF sweep against Spartacus")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        default = :K
        "--atoms"
        help = "Number of propositional letters N (p, q, r, ...)."
        arg_type = Int
        default = 4
        "--k"
        help = "Literals per clause."
        arg_type = Int
        default = 3
        "--depth"
        help = "Maximum modal depth d."
        arg_type = Int
        default = 2
        "--pprop"
        help = "Probability that a literal (above depth 0) is propositional."
        arg_type = Float64
        default = 0.5
        "--clauses"
        help = "Values of L (number of clauses) to sweep."
        arg_type = Int
        nargs = '+'
        default = [4, 8, 12, 16, 20, 24, 32, 40, 48, 64, 80, 96, 128]
        "--samples"
        help = "Formulae per value of L."
        arg_type = Int
        default = 100
        "--timeout"
        help = "Spartacus timeout (seconds); timed out formulae are reported as such."
        arg_type = Int
        default = 60
        "--models"
        help = "Optional serialized vector of models (e.g. from select_models.jl): " *
               "also count the satisfiable formulae that no model satisfies."
        arg_type = String
        default = ""
        "--rng"
        arg_type = Int
        default = 1312
        "--out"
        help = "Output prefix: writes <out>_formulae.csv and <out>_summary.csv."
        arg_type = String
        required = true
    end
    return parse_args(s)
end

"""
Run Spartacus on `φ` and parse its own report: the answer (`true`, `false`, or
`nothing` on timeout), the internal total time in seconds (millisecond
resolution), the number of branches and of rule applications (0 when Spartacus
solves the problem before searching), and the wall-clock time of the call.
"""
function spartacus_stats(φ; system::Symbol=:K, timeout::Int=60)
    exe = joinpath(@__DIR__, "utilities", "spartacus", "spartacus")
    cmd = `$exe --formula=$(soletospartacus(φ)) --timeout=$timeout`
    if system == :K4
        cmd = `$cmd --transitive`
    elseif system == :T
        cmd = `$cmd --reflexive`
    elseif system == :S4
        cmd = `$cmd --reflexive --transitive`
    end

    t0 = time_ns()
    out = read(cmd, String)
    wall = (time_ns() - t0) / 1e9

    field(name) = (m = match(Regex("$(name):\\s*([0-9.]+)"), out);
                   isnothing(m) ? 0.0 : parse(Float64, m[1]))
    last = strip(split(strip(out), '\n')[end])
    answer = last == "satisfiable" ? true : last == "unsatisfiable" ? false : nothing

    return (; answer, internal=field("Total time"), branches=Int(field("#Branches")),
            rules=Int(field("#Rule applications")), wall)
end

function cnf_main()
    a = parse_cnf_commandline()
    system = a["system"]
    N = a["atoms"]
    1 <= N <= length(CNF_LETTERS) || error("--atoms must be between 1 and $(length(CNF_LETTERS))")
    AP = SoleLogics.Atom.(CNF_LETTERS[1:N])

    models = isempty(a["models"]) ? nothing : deserialize(a["models"])
    if !isnothing(models) && N > length(PIPE_AP)
        error("the models interpret only $(string.(PIPE_AP)); use --atoms <= $(length(PIPE_AP))")
    end

    rng = Xoshiro(a["rng"])
    println("[$(timestamp())] $(system), N = $(N), k = $(a["k"]), d = $(a["depth"]), " *
            "pprop = $(a["pprop"]), $(a["samples"]) formulae per L, $(nthreads()) threads" *
            (isnothing(models) ? "" : ", $(length(models)) models"))

    rows = []
    for L in a["clauses"]
        F = [randmodalcnf(rng, AP, L, a["k"], a["depth"], a["pprop"]) for _ in 1:a["samples"]]
        res = Vector{Any}(undef, length(F))
        Threads.@threads :greedy for i in eachindex(F)
            res[i] = spartacus_stats(F[i]; system=system, timeout=a["timeout"])
        end
        embsat = isnothing(models) ? fill(missing, length(F)) :
            vec(any(model_check_all(F, models; ROOT_WORLD=PIPE_ROOT, verbose=false); dims=2))

        for i in eachindex(F)
            push!(rows, (; L, ratio=L / N, i, res[i]..., embsat=embsat[i],
                         length=length(syntaxstring(F[i]))))
        end

        r = filter(x -> x.L == L, rows)
        solved = filter(x -> !isnothing(x.answer), r)
        sat = count(x -> x.answer === true, r)
        err = isnothing(models) ? missing :
            count(x -> x.answer === true && x.embsat === false, r)
        @printf("  L = %4d (L/N = %5.1f): sat %5.1f%%, timeouts %3d, internal time median %.3f s / max %.3f s, branches median %d / max %d%s\n",
                L, L / N, 100 * sat / length(r), length(r) - length(solved),
                isempty(solved) ? NaN : median(x.internal for x in solved),
                isempty(solved) ? NaN : maximum(x.internal for x in solved),
                isempty(solved) ? 0 : round(Int, median(x.branches for x in solved)),
                isempty(solved) ? 0 : maximum(x.branches for x in solved),
                ismissing(err) ? "" : ", embedding misses $(err) of $(sat) satisfiable")
        flush(stdout)
    end

    mkpath(dirname(a["out"]))
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,L,ratio,i,answer,internal_s,branches,rules,wall_s,embedding_sat,length")
        for x in rows
            println(io, join([system, x.L, x.ratio, x.i,
                              isnothing(x.answer) ? "timeout" : x.answer,
                              x.internal, x.branches, x.rules, round(x.wall; digits=6),
                              ismissing(x.embsat) ? "" : x.embsat, x.length], ","))
        end
    end
    open(a["out"] * "_summary.csv", "w") do io
        println(io, "system,N,k,d,pprop,L,ratio,samples,sat_fraction,timeouts," *
                    "internal_median_s,internal_max_s,branches_median,branches_max," *
                    "rules_median,embedding_misses")
        for L in a["clauses"]
            r = filter(x -> x.L == L, rows)
            s = filter(x -> !isnothing(x.answer), r)
            q(f) = isempty(s) ? "" : string(f)
            err = isnothing(models) ? "" :
                string(count(x -> x.answer === true && x.embsat === false, r))
            println(io, join([system, N, a["k"], a["depth"], a["pprop"], L, L / N, length(r),
                              count(x -> x.answer === true, r) / length(r),
                              length(r) - length(s),
                              q(median(x.internal for x in s)), q(maximum(x.internal for x in s)),
                              q(median(x.branches for x in s)), q(maximum(x.branches for x in s)),
                              q(median(x.rules for x in s)), err], ","))
        end
    end
    println("[$(timestamp())] saved $(a["out"])_formulae.csv and $(a["out"])_summary.csv")
    return nothing
end

cnf_main()
