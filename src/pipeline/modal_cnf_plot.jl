# Plot the random modal 3-CNF sweep (src/modal_cnf_sweep.jl): one row of
# three panels against the number of clauses per letter L/N, one line per
# system:
#   - share of satisfiable formulae (Spartacus);
#   - Spartacus internal solving time, median (solid) and maximum (dashed),
#     timed-out runs excluded;
#   - share of satisfiable formulae satisfied by no model of the base, where at
#     least --minsat formulae are satisfiable.
#
# julia --project=. src/pipeline/modal_cnf_plot.jl --indir results/modal_cnf --out results/modal_cnf/modal_cnf_summary

using ArgParse
using Plots
using PGFPlotsX

pgfplotsx()

const CNF_SYSTEMS = [:K, :K4, :T, :S4, :D, :D4, :S5]

function parse_cnf_plot_commandline()
    s = ArgParseSettings(; description="Plot the modal 3-CNF sweep")
    @add_arg_table s begin
        "--indir"
        help = "Folder with the <system>_summary.csv files."
        arg_type = String
        default = joinpath("results", "modal_cnf")
        "--minsat"
        help = "Plot the base misses only where at least this many formulae are satisfiable."
        arg_type = Int
        default = 10
        "--out"
        help = "Output prefix: writes <out>.tex, <out>.pdf and <out>.png."
        arg_type = String
        required = true
    end
    return parse_args(s)
end

function read_summary(path)
    lines = readlines(path)
    header = split(lines[1], ',')
    col(name) = findfirst(==(name), header)
    rows = [split(l, ',') for l in lines[2:end] if !isempty(l)]
    num(r, name) = isempty(r[col(name)]) ? NaN : parse(Float64, r[col(name)])
    return [(; ratio=num(r, "ratio"), samples=num(r, "samples"), sat=num(r, "sat_fraction"),
              tmed=num(r, "internal_median_s"), tmax=num(r, "internal_max_s"),
              misses=num(r, "embedding_misses")) for r in rows]
end

function cnf_plot_main()
    a = parse_cnf_plot_commandline()
    palette = Plots.palette(:tab10)
    common = (; grid=true, framestyle=:box, xscale=:log2, legend=:none,
              xtickfontsize=11, ytickfontsize=11, guidefontsize=16, titlefontsize=16,
              legendfontsize=11)

    psat = plot(; common..., title="Satisfiable (\\%)", xlabel="Clauses per letter, L/N",
                ylims=(-3, 103), legend=:bottomleft)
    ptime = plot(; common..., title="Spartacus internal time (s)", xlabel="Clauses per letter, L/N",
                 yscale=:log10)
    pmiss = plot(; common..., title="Missed by the base (\\%)", xlabel="Clauses per letter, L/N",
                 ylims=(-3, 103))

    ratios = Float64[]
    for (sid, system) in enumerate(CNF_SYSTEMS)
        path = joinpath(a["indir"], "$(system)_summary.csv")
        isfile(path) || (@warn "missing $(path)"; continue)
        r = read_summary(path)
        append!(ratios, [x.ratio for x in r])
        c = palette[sid]

        plot!(psat, [x.ratio for x in r], [100 * x.sat for x in r]; label=string(system),
              color=c, linewidth=2.5, marker=:circle, markersize=3)

        t = filter(x -> x.tmed > 0, r)
        plot!(ptime, [x.ratio for x in t], [x.tmed for x in t]; label="",
              color=c, linewidth=2.5, marker=:circle, markersize=3)
        t = filter(x -> x.tmax > 0, r)
        plot!(ptime, [x.ratio for x in t], [x.tmax for x in t]; label="",
              color=c, linewidth=1.8, linestyle=:dash)

        m = filter(x -> !isnan(x.misses) && x.sat * x.samples >= a["minsat"], r)
        plot!(pmiss, [x.ratio for x in m], [100 * x.misses / (x.sat * x.samples) for x in m];
              label="", color=c, linewidth=2.5, marker=:circle, markersize=3)
    end

    ticks = sort(unique(ratios))
    ticks = filter(x -> x == round(x) && ispow2(Int(x)), ticks)
    for p in (psat, ptime, pmiss)
        plot!(p; xticks=(ticks, string.(Int.(ticks))))
    end

    fig = plot(psat, ptime, pmiss; layout=(1, 3), size=(1400, 420))
    mkpath(dirname(a["out"]))
    for ext in ("tex", "pdf", "png")
        try
            savefig(fig, a["out"] * "." * ext)
        catch e
            @warn "could not save $(a["out"]).$(ext)" exception = e
        end
    end
    println("saved $(a["out"]).{tex,pdf,png}")
    return nothing
end

cnf_plot_main()
