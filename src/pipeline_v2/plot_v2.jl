# Pipeline v2, stage 4: the summary figure of the comparison with Spartacus.
# One row of four panels against the clauses per letter L/N, one line per
# system (K blue, K4 orange, T green, S4 red, then D, D4, S5):
#   1. satisfiable formulae (%);
#   2. Spartacus internal time: median (solid) and maximum (dashed);
#   3. witness coverage of the satisfiable formulae: base (solid), pool (dashed);
#   4. speedup over Spartacus: racing hybrid (solid), sequential (dashed).
#
# julia --project=. src/pipeline_v2/plot_v2.jl --inputs experiments/<run>/spartacus/K.jls ... --out experiments/<run>/article/spartacus_summary

using ArgParse
using Plots
using PGFPlotsX
using Serialization

pgfplotsx()

const V2_SYSTEMS = [:K, :K4, :T, :S4, :D, :D4, :S5]

xof(r) = hasproperty(r, :x) ? r.x : r.ratio

# draw a series only if it has points (PGFPlotsX fails on empty series)
addline!(p, xs, ys; kw...) = isempty(xs) ? p : plot!(p, xs, ys; kw...)

function plot_v2_main()
    s = ArgParseSettings(; description="Summary figure of pipeline v2")
    @add_arg_table s begin
        "--inputs"
        arg_type = String
        nargs = '+'
        required = true
        "--out"
        arg_type = String
        required = true
        "--xlabel"
        help = "Label of the horizontal axis."
        arg_type = String
        default = "Clauses per letter, L/N"
        "--linearx"
        help = "Linear horizontal axis (default: logarithmic, base 2)."
        action = :store_true
    end
    a = parse_args(s)

    palette = Plots.palette(:tab10)
    common = (; grid=true, framestyle=:box, xscale=a["linearx"] ? :identity : :log2, legend=:none,
              xlabel=a["xlabel"],
              xtickfontsize=11, ytickfontsize=11, guidefontsize=15, titlefontsize=15, legendfontsize=11)
    psat = plot(; common..., title="Satisfiable (\\%)", ylims=(-3, 103), legend=:bottomleft)
    ptime = plot(; common..., title="Spartacus time (s)", yscale=:log10)
    pcov = plot(; common..., title="Witness in the base (\\%)", ylims=(-3, 103))
    pspeed = plot(; common..., title="Speedup over Spartacus", yscale=:log10)

    ratios = Float64[]
    for f in a["inputs"]
        d = deserialize(f)
        rows = d["summary"]
        system = rows[1].system
        c = palette[findfirst(==(system), V2_SYSTEMS)]
        x = [xof(r) for r in rows]
        append!(ratios, x)

        addline!(psat, x, [100 * r.sat_fraction for r in rows]; label=string(system), color=c,
              linewidth=2.5, marker=:circle, markersize=3)

        if hasproperty(rows[1], :spartacus_net_total)
            # random_race_v2.jl: Spartacus's own clock (1 ms resolution) reads 0 on most of
            # these formulae, so show the mean net time per formula (wall time minus
            # startup, solid) and the mean time of the racing hybrid (dashed)
            plot!(ptime; title="Mean time per formula (s)")
            t = filter(r -> r.spartacus_net_total > 0, rows)
            addline!(ptime, [xof(r) for r in t], [r.spartacus_net_total / r.samples for r in t]; label="",
                  color=c, linewidth=2.5, marker=:circle, markersize=3)
            t = filter(r -> r.racing_net_total > 0, rows)
            addline!(ptime, [xof(r) for r in t], [r.racing_net_total / r.samples for r in t]; label="",
                  color=c, linewidth=1.8, linestyle=:dash)
        else
            t = filter(r -> r.spartacus_median > 0, rows)
            addline!(ptime, [xof(r) for r in t], [r.spartacus_median for r in t]; label="", color=c,
                  linewidth=2.5, marker=:circle, markersize=3)
            t = filter(r -> r.spartacus_max > 0, rows)
            addline!(ptime, [xof(r) for r in t], [r.spartacus_max for r in t]; label="", color=c,
                  linewidth=1.8, linestyle=:dash)
        end

        t = filter(r -> !isnan(r.base_coverage), rows)
        addline!(pcov, [xof(r) for r in t], [100 * r.base_coverage for r in t]; label="", color=c,
              linewidth=2.5, marker=:circle, markersize=3)
        addline!(pcov, [xof(r) for r in t], [100 * r.pool_coverage for r in t]; label="", color=c,
              linewidth=1.8, linestyle=:dash)

        if hasproperty(rows[1], :spartacus_net_total)
            # random_race_v2.jl: Spartacus's net solving time (wall time minus startup), racing only
            t = filter(r -> r.spartacus_net_total > 0 && r.racing_net_total > 0, rows)
            addline!(pspeed, [xof(r) for r in t], [r.spartacus_net_total / r.racing_net_total for r in t];
                  label="", color=c, linewidth=2.5, marker=:circle, markersize=3)
        else
            # speedups only where Spartacus's own (1 ms resolution) time is not zero
            t = filter(r -> r.spartacus_total > 0 && r.racing_total > 0, rows)
            addline!(pspeed, [xof(r) for r in t], [r.spartacus_total / r.racing_total for r in t]; label="",
                  color=c, linewidth=2.5, marker=:circle, markersize=3)
            addline!(pspeed, [xof(r) for r in t], [r.spartacus_total / r.sequential_total for r in t]; label="",
                  color=c, linewidth=1.8, linestyle=:dash)
        end
    end
    hline!(pspeed, [1.0]; color=:black, linewidth=1, label="")

    ticks = sort(unique(ratios))
    for p in (psat, ptime, pcov, pspeed)
        plot!(p; xticks=(ticks, [isinteger(t) ? string(Int(t)) : string(t) for t in ticks]))
    end
    fig = plot(psat, ptime, pcov, pspeed; layout=(1, 4), size=(1800, 420))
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

plot_v2_main()
