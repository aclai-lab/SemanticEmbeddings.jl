using Dates
using Serialization
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

using LaTeXStrings
using Plots
using StatsPlots
using PGFPlotsX

pgfplotsx()

SAVE_PATH = joinpath("results", "errors")

# each table is shaped as follows:
# 1st index: system (default order is K, K4, T, S4)
# 2st index: type of problem (sat=1, equiv=2, entail=3)
# 3rd index: models (one column per sigma threshold, then the random base R)
# 4th index: tp, tn, fp, fn
#
# Put the .jls files to plot (from data/tables) in `tablenames`, or leave it
# empty to take the newest table of every size among the tables with the same
# columns (thresholds and measures) as the newest one. The thresholds and the
# sizes are read from the file names. One row of panels per threshold; in every
# panel, each logic is a solid line and the random base R of the same size a
# dashed line of the same colour.
tablenames = String[
    # "sat_eqv_ent_table_v2_12_04_..._size_8_nformulae_10000_system_KK4TS4_0.6_..._0.99_R_cosine_..._cosine.jls",
]

TABLES_PATH = joinpath("data", "tables")

stamp(f) = match(r"^sat_eqv_ent_table_v2_(\d\d_\d\d_\d\d_\d\d_\d\d)_", f)[1]
columns(f) = match(r"_system_[^_]+_(.*)\.jls$", f)[1]
tablesize(f) = parse(Int, match(r"_size_(\d+)_", f)[1])

function newest_tables()
    files = filter(f -> occursin(r"^sat_eqv_ent_table_v2_.*_size_\d+_.*_R_.*\.jls$", f), readdir(TABLES_PATH))
    isempty(files) && error("no table in $(TABLES_PATH): put the tables to plot in `tablenames`")
    newest = argmax(stamp, files)
    bysize = Dict{Int,String}()
    for f in filter(f -> columns(f) == columns(newest), files)
        n = tablesize(f)
        (!haskey(bysize, n) || stamp(f) > stamp(bysize[n])) && (bysize[n] = f)
    end
    return [bysize[n] for n in sort(collect(keys(bysize)))]
end

isempty(tablenames) && (tablenames = newest_tables())
println("Plotting:\n  " * join(tablenames, "\n  "))
tables = deserialize.(joinpath.(TABLES_PATH, tablenames))

# thresholds from the name: ..._system_KK4TS4_0.6_0.7_..._0.99_R_cosine_...
thresholds = parse.(Float64, split(match(r"_system_[^_]+_(.*)_R_", tablenames[1])[1], "_"))
rcolumn = length(thresholds) + 1
xs = tablesize.(tablenames)

problems = ["Satisfiability", "Equivalence", "Entailment"]
systems = [:K, :K4, :T, :S4]

subplots = Any[]

palette = Plots.palette(:tab10)

# the same scale for every panel of a problem, from the largest count shown
metric(problem) = problem == "Satisfiability" ? 4 : 3
ylims_dict = Dict(
    problem => (0, 1.05 * maximum(t[i, pid, j, metric(problem)] for t in tables for i in eachindex(systems)
                                  for j in 1:rcolumn)) for (pid, problem) in enumerate(problems)
)

for (thresholdid, threshold) in enumerate(thresholds)
    for (problemid, problem) in enumerate(problems)
        p = plot(;
            xlims=(0, 1.05 * maximum(xs)),
            ylims=ylims_dict[problem],
            # legend=false,
            legend=:none,
            grid=true,
            framestyle=:box,
            legendfontsize=20,
            xtickfontsize=14,
            ytickfontsize=14,
            guidefontsize=22,
            titlefontsize=22,
            left_margin=0Plots.mm,
            right_margin=0Plots.mm,
            top_margin=0Plots.mm,
            bottom_margin=0Plots.mm,
        )

        # column titles only on the first row
        if thresholdid == 1
            plot!(p; title=problem, titlefont=font(22, "Computer Modern"))
        end

        # x labels only on the bottom row
        if thresholdid == length(thresholds)
            plot!(p; xlabel="Size")
        end

        # y labels only on the first column
        if problemid == 1
            plot!(p; ylabel=latexstring("\\sigma = $(threshold)"))
        end

        for (systemid, system) in enumerate(systems)
            ys = [
                tables[xid][
                    systemid,
                    problemid,
                    thresholdid,
                    problem == "Satisfiability" ? 4 : 3,
                ] for xid in eachindex(xs)
            ]

            plot!(
                p,
                xs,
                ys;
                label=string(system),
                color=palette[systemid],
                linewidth=2.5,
                marker=:circle,
                markersize=2.5,
                markerstrokewidth=0.5,
            )
        end

        # the random base of the same size, one dashed line per logic
        for (systemid, system) in enumerate(systems)
            ys = [tables[xid][systemid, problemid, rcolumn, metric(problem)] for xid in eachindex(xs)]
            plot!(p, xs, ys; label=string(system) * " (R)", color=palette[systemid], linewidth=1.5,
                  linestyle=:dash)
        end

        push!(subplots, p)
    end
end

# Final combined figure

fig = plot(
    subplots...;
    layout=(length(thresholds), length(problems)),

    # same scale across all panels
    link=:x,
    # legend=:top,
    legend=:none,
    legendcolumns=4,
    size=(1400, 320 * length(thresholds)),
    # the default is way too high
    bottom_margin=0Plots.mm,
)

# Save

savefig(fig, joinpath(SAVE_PATH, "errors_matrix.png"))
savefig(fig, joinpath(SAVE_PATH, "errors_matrix.pdf"))
savefig(fig, joinpath(SAVE_PATH, "errors_matrix.tex"))

# Now, generate the first row only
first_row = subplots[1:3]

for p in first_row
    # the ylabel is changed here because we are already fixing sigma=0.6
    plot!(p; xlabel="Size", ylabel="\\# of errors")
end

fig_sigma06 = plot(first_row...; layout=(1, 3), link=:x, size=(1400, 450))

savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.png"))
savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.pdf"))
savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.tex"))
