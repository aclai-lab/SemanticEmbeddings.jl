# Pipeline stage: turn the stage outputs into the article material.
#
# From the errors_*.jls files (src/pipeline/errors.jl):
#   - tab1_errors_n_<n>_deadends_<K>.tex    Tab. 1 (largest size, every sigma and R)
#   - tab3_errors_all_sizes_deadends_<K>.tex  Tab. 3 (appendix: every size)
#   - fig5_errors_deadends_<K>.{tex,pdf,png}  Fig. 5 (sigma x problem grid)
#   - fig3_errors_sigma_<s>_deadends_<K>.{tex,pdf,png}  Fig. 3 (one sigma)
#   - errors_long.csv  every number, including the random baseline spread and
#     the exact McNemar p-values against each random base
# From the hybrid_*.jls files (src/pipeline/hybrid.jl):
#   - fig4_<system>_<problem>_n_<n>_deadends_<K>.tex  Fig. 4 panels (Spartacus
#     vs the hybrid solver, one line per sigma)
#
# julia --project=. src/pipeline/assemble.jl --errors e_K.jls e_T.jls --hybrid h1.jls --outdir experiments/<...>/article

using ArgParse
using Printf
using Serialization
using Statistics

using LaTeXStrings
using Plots
using PGFPlotsX

pgfplotsx()

const PROBLEMS = ["Satisfiability", "Equivalence", "Entailment"]
const SYSTEM_ORDER = [:K, :K4, :T, :S4, :D, :D4, :S5]
const SYSTEM_COLORS = Dict(:K => "blue", :K4 => "orange", :T => "green!60!black", :S4 => "red",
                           :D => "violet", :D4 => "brown", :S5 => "cyan!60!black")
const SIGMA_MARKS = ["square", "star", "triangle", "diamond", "o", "pentagon"]

function parse_assemble_commandline()
    s = ArgParseSettings(; description="Assemble tables and figures")
    @add_arg_table s begin
        "--errors"
        arg_type = String
        nargs = '*'
        default = String[]
        "--hybrid"
        arg_type = String
        nargs = '*'
        default = String[]
        "--fig3sigma"
        arg_type = Float64
        default = 0.6
        "--tab1size"
        help = "Base size of Tab. 1; 0 means the largest size."
        arg_type = Int
        default = 0
        "--outdir"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

fmt_sigma(σ) = rstrip(rstrip(@sprintf("%.3f", σ), '0'), '.')

# Tables

function errors_table(rows, systems, sigmas, sizes)
    ncols = length(sigmas) + 1
    lines = String[]
    push!(lines, "\\begin{tabular}{|" * (length(sizes) > 1 ? "c|" : "") * "c|" *
                 join(fill("c"^ncols, 3), "|") * "|}")
    push!(lines, "\\hline")
    lead = length(sizes) > 1 ? ["Size", "System"] : ["System"]
    nlead = length(lead)
    push!(lines, join(["\\multirow{2}{*}{$(l)}" for l in lead], " & ") * " & " *
                 join(["\\multicolumn{$(ncols)}{c|}{$(p)}" for p in PROBLEMS], " & ") * " \\\\")
    labels = [fmt_sigma.(sigmas); "\$R\$"]
    push!(lines, "\\cline{$(nlead + 1)-$(nlead + 3 * ncols)} " * "& "^nlead *
                 join(fill(join(labels, " & "), 3), " & ") * " \\\\")
    push!(lines, "\\hline")

    for n in sizes
        for (i, system) in enumerate(systems)
            cells = String[]
            if length(sizes) > 1
                push!(cells, i == 1 ? "\\multirow{$(length(systems))}{*}{$(n)}" : "")
            end
            push!(cells, string(system))
            for problem in PROBLEMS
                r_any = nothing
                for σ in sigmas
                    r = filter(x -> x.system == system && x.n == n &&
                                    x.problem == problem && x.sigma == σ, rows)
                    if isempty(r) || ismissing(only(r).pool)
                        push!(cells, "--")
                    else
                        push!(cells, string(only(r).pool))
                        r_any = only(r)
                    end
                end
                if isnothing(r_any)
                    rr = filter(x -> x.system == system && x.n == n && x.problem == problem, rows)
                    r_any = isempty(rr) ? nothing : first(rr)
                end
                push!(cells, isnothing(r_any) ? "--" : @sprintf("%.1f", mean(r_any.random)))
            end
            push!(lines, join(cells, " & ") * " \\\\" *
                         (i == length(systems) ? " \\hline" : ""))
        end
    end
    push!(lines, "\\end{tabular}")
    return join(lines, "\n")
end

function write_csv(path, rows)
    open(path, "w") do io
        println(io, "system,deadends,sigma,n,problem,pool_errors,random_mean,random_sd," *
                    "random_min,random_max,mcnemar_p_worst,mcnemar_p_best," *
                    "base_formulae,base_models")
        for r in rows
            rs = r.random
            println(io, join([
                r.system, r.deadends, r.sigma, r.n, r.problem,
                ismissing(r.pool) ? "" : r.pool,
                @sprintf("%.2f", mean(rs)), @sprintf("%.2f", length(rs) > 1 ? std(rs) : 0.0),
                minimum(rs), maximum(rs),
                isempty(r.pvalues) ? "" : @sprintf("%.3e", maximum(r.pvalues)),
                isempty(r.pvalues) ? "" : @sprintf("%.3e", minimum(r.pvalues)),
                r.base_formulae, r.base_models,
            ], ","))
        end
    end
end

# Figures 3 and 5

function save_all(fig, base)
    for ext in ("tex", "pdf", "png")
        try
            savefig(fig, base * "." * ext)
        catch e
            @warn "could not save $(base).$(ext)" exception = e
        end
    end
end

function error_panel(rows, systems, σ, problem; title=nothing, xlabel=nothing, ylabel=nothing,
                     stylelegend=false)
    sizes = sort(unique(x.n for x in rows))
    # log2 axis: sizes are powers of two, and the small ones carry most of the difference
    p = plot(; legend=stylelegend ? :topright : :none, legend_columns=2, grid=true,
             framestyle=:box,
             xscale=:log2, xticks=(sizes, string.(sizes)), xtickfontsize=12,
             ytickfontsize=14, guidefontsize=22, titlefontsize=22, legendfontsize=12)
    isnothing(title) || plot!(p; title=title)
    isnothing(xlabel) || plot!(p; xlabel=xlabel)
    isnothing(ylabel) || plot!(p; ylabel=ylabel)
    palette = Plots.palette(:tab10)

    for system in systems
        # fixed colour per system, as in the article: K, K4, T, S4 (then D, D4, S5)
        sid = findfirst(==(system), SYSTEM_ORDER)
        r = sort(filter(x -> x.system == system && x.sigma == σ && x.problem == problem, rows);
                 by=x -> x.n)
        isempty(r) && continue
        ok = filter(x -> !ismissing(x.pool), r)
        plot!(p, [x.n for x in ok], [x.pool for x in ok]; label=string(system),
              color=palette[sid], linewidth=2.5, marker=:circle, markersize=2.5)
        plot!(p, [x.n for x in r], [mean(x.random) for x in r]; label="$(system) random",
              color=palette[sid], linewidth=2, linestyle=:dash, marker=:xcross,
              markersize=4)
    end
    return p
end

function error_figures(rows, outdir, fig3sigma)
    systems = [s for s in SYSTEM_ORDER if any(r -> r.system == s, rows)]
    for K in sort(unique(r.deadends for r in rows))
        rk = filter(r -> r.deadends == K, rows)
        sigmas = sort(unique(r.sigma for r in rk))

        panels = Any[]
        for (i, σ) in enumerate(sigmas), (j, problem) in enumerate(PROBLEMS)
            push!(panels, error_panel(rk, systems, σ, problem;
                title=i == 1 ? problem : nothing,
                xlabel=i == length(sigmas) ? "Size" : nothing,
                ylabel=j == 1 ? latexstring("\\sigma = $(fmt_sigma(σ))") : nothing,
                stylelegend=i == 1 && j == 1))
        end
        fig5 = plot(panels...; layout=(length(sigmas), 3), size=(1400, 270 * length(sigmas)))
        save_all(fig5, joinpath(outdir, "fig5_errors_deadends_$(K)"))

        if fig3sigma in sigmas
            row = [error_panel(rk, systems, fig3sigma, problem; title=problem,
                               xlabel="Size", ylabel=j == 1 ? "\\# of errors" : nothing,
                               stylelegend=j == 1)
                   for (j, problem) in enumerate(PROBLEMS)]
            fig3 = plot(row...; layout=(1, 3), size=(1400, 450))
            save_all(fig3, joinpath(outdir, "fig3_errors_sigma_$(fmt_sigma(fig3sigma))_deadends_$(K)"))
        else
            @warn "--fig3sigma $(fig3sigma) is not among the evaluated sigmas $(sigmas)"
        end
    end
end

# Figure 4

const HYBRID_NAME = r"hybrid_(\w+)_n_(\d+)_sigma_([\d.]+)_deadends_(\d+)\.jls$"
const PROBLEM_TITLES = Dict(:SAT => "Satisfiability", :EQUIV => "Equivalence", :ENTAIL => "Entailment")

coords(xs, ys) = join(["($(x),$(y))" for (x, y) in zip(xs, ys)])

function hybrid_figures(files, outdir)
    entries = []
    for f in files
        m = match(HYBRID_NAME, basename(f))
        isnothing(m) && (@warn "skipping $(f): unexpected name"; continue)
        push!(entries, (; system=Symbol(m[1]), n=parse(Int, m[2]), sigma=parse(Float64, m[3]),
                        deadends=parse(Int, m[4]), data=deserialize(f)["results"]))
    end

    for key in unique((e.system, e.n, e.deadends) for e in entries)
        group = sort(filter(e -> (e.system, e.n, e.deadends) == key, entries); by=e -> e.sigma)
        system, n, K = key
        for problem in keys(first(group).data)
            r0 = first(group).data[problem]
            plots = String[]
            push!(plots, """
                    \\addplot[color=black, mark=diamond*] coordinates {
                        % Spartacus (pure reasoning)
                        $(coords(r0.heights, r0.spartacus))
                    };""")
            for (i, e) in enumerate(group)
                haskey(e.data, problem) || continue
                r = e.data[problem]
                push!(plots, """
                    \\addplot[color=$(SYSTEM_COLORS[system]), mark=$(SIGMA_MARKS[mod1(i, length(SIGMA_MARKS))])] coordinates {
                        % hybrid, sigma = $(fmt_sigma(e.sigma)) ($(r.timeouts) Spartacus timeouts)
                        $(coords(r.heights, r.hybrid))
                    };""")
            end
            legend = join(["pure reasoning"; ["hybrid \$\\sigma=$(fmt_sigma(e.sigma))\$" for e in group]], ", ")
            tikz = """
                \\begin{tikzpicture}
                \\begin{axis}[
                    title={$(PROBLEM_TITLES[problem])},
                    xlabel={Formula height},
                    ylabel={Time (ns)},
                    xmin=$(minimum(r0.heights)), xmax=$(maximum(r0.heights)),
                    legend pos=north west,
                    ymajorgrids=true,
                    grid style=dashed,
                ]
                $(join(plots, "\n"))
                \\legend{$(legend)}
                \\end{axis}
                \\end{tikzpicture}
                """
            path = joinpath(outdir, "fig4_$(system)_$(problem)_n_$(n)_deadends_$(K).tex")
            write(path, tikz)
            println("wrote $(path)")
        end
    end
end

function assemble_main()
    a = parse_assemble_commandline()
    outdir = a["outdir"]
    mkpath(outdir)

    if !isempty(a["errors"])
        data = deserialize.(a["errors"])
        rows = reduce(vcat, [d["rows"] for d in data])
        write_csv(joinpath(outdir, "errors_long.csv"), rows)

        systems = [s for s in SYSTEM_ORDER if any(r -> r.system == s, rows)]
        sizes = sort(unique(r.n for r in rows))
        tab1size = a["tab1size"] == 0 ? maximum(sizes) : a["tab1size"]
        tab1size in sizes || error("--tab1size $(tab1size) is not among the sizes $(sizes)")
        for K in sort(unique(r.deadends for r in rows))
            rk = filter(r -> r.deadends == K, rows)
            sigmas = sort(unique(r.sigma for r in rk))
            write(joinpath(outdir, "tab1_errors_n_$(tab1size)_deadends_$(K).tex"),
                  errors_table(rk, systems, sigmas, [tab1size]))
            write(joinpath(outdir, "tab3_errors_all_sizes_deadends_$(K).tex"),
                  errors_table(rk, systems, sigmas, sizes))
        end
        error_figures(rows, outdir, a["fig3sigma"])
        println("wrote the error tables and figures in $(outdir)")
    end

    isempty(a["hybrid"]) || hybrid_figures(a["hybrid"], outdir)
    return nothing
end

assemble_main()
