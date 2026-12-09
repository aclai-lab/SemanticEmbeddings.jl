# Table 1, Fig. 3 and their bigger versions in the extended material, generated 
# from the newest error tables in data/tables (written by src/sat_equiv_ent_table.jl). 
# Everything is saved in results/paper:
#   table1_errors.tex           Table 1: sizes 2^7, 2^9, 2^10
#   table_appendix_errors.tex   the same, sizes 2^3 to 2^10
#   fig3_errors_sigma_0.9.tex   Fig. 3: errors against the size of the base, σ = 0.9
#   fig_appendix_errors.tex     the same, one row per threshold
#
# A table is an array indexed by [logic, problem (sat=1, equiv=2, entail=3),
# threshold, (tp=1, tn=2, fp=3, fn=4)]. The errors are the satisfiable formulae that
# no model satisfies (fn) and the pairs wrongly found equivalent or entailed (fp).

using Serialization

using LaTeXStrings
using Plots
using PGFPlotsX

pgfplotsx()

# when `driver/reproduce_paper.sh` calls this script, it does not default
# this parameter, so beware when manually changing this
const TABLES_PATH = joinpath("data", "tables")
const OUT = joinpath("results", "paper")
const SYSTEMS = [:K, :K4, :T, :S4]
const PROBLEMS = ["Satisfiability", "Equivalence", "Entailment"]
const THRESHOLDS = [0.6, 0.7, 0.8, 0.9, 0.95, 0.99]           # columns of the tables, rows of the grid
const MAIN_SIZES = [128, 512, 1024]                           # Table 1
const APPENDIX_SIZES = [8, 16, 32, 64, 128, 256, 512, 1024]   # the table in the appendix
const ROW_THRESHOLD = 0.9                                     # Fig. 3

# the errors of a problem: fn for satisfiability, fp for equivalence and entailment
error_metric(problem::Int) = problem == 1 ? 4 : 3

# the parts of a table's file name: sat_eqv_ent_table_v2_<stamp>_size_<n>_..._system_KK4TS4_<thresholds>_<measures>.jls
table_stamp(f) = match(r"^sat_eqv_ent_table_v2_(\d\d_\d\d_\d\d_\d\d_\d\d)_", f)[1]
table_columns(f) = match(r"_system_[^_]+_(.*)\.jls$", f)[1]
table_size(f) = parse(Int, match(r"_size_(\d+)_", f)[1])
# the thresholds are the numbers after the logics; older tables have one more column,
# for a random base, marked by `_R_` in the name: it is not read
function table_thresholds(f)
    fields = split(table_columns(f), "_")
    return parse.(Float64, fields[1:(findfirst(x -> isnothing(tryparse(Float64, x)), fields) - 1)])
end

# the newest table of every size, among those with the same columns as the newest one
function newest_tables()
    files = filter(f -> occursin(r"^sat_eqv_ent_table_v2_.*_size_\d+_.*\.jls$", f), readdir(TABLES_PATH))
    isempty(files) && error("no table in $(TABLES_PATH): run driver/make_sat_equiv_ent_tables.sh first")
    newest = argmax(table_stamp, files)
    bysize = Dict{Int,String}()
    for f in filter(f -> table_columns(f) == table_columns(newest), files)
        n = table_size(f)
        (!haskey(bysize, n) || table_stamp(f) > table_stamp(bysize[n])) && (bysize[n] = f)
    end
    return [bysize[n] for n in sort(collect(keys(bysize)))]
end

tablenames = newest_tables()
println("Tables:\n  " * join(tablenames, "\n  "))
tables = deserialize.(joinpath.(TABLES_PATH, tablenames))
thresholds = table_thresholds(tablenames[1])
xs = table_size.(tablenames)
# the column of each threshold of THRESHOLDS in the tables
columns = [findfirst(==(σ), thresholds) for σ in THRESHOLDS]
any(isnothing, columns) && error("the tables lack some of the thresholds $(THRESHOLDS)")
mkpath(OUT)

## Tables

"The LaTeX tabular of the errors for the base `sizes`, one block of four logics per size."
function errors_tabular(sizes)
    io = IOBuffer()
    k = length(THRESHOLDS)
    println(io, "\\begin{tabular}{|c|c|", join(fill("c"^k, 3), "|"), "|}")
    println(io, "\\hline")
    println(io, "\\multirow{2}{*}{\$n\$} & \\multirow{2}{*}{System} & ",
            join(["\\multicolumn{$k}{c|}{$(p)}" for p in PROBLEMS], " & "), " \\\\")
    println(io, "\\cline{3-$(2 + 3k)} & & ", join(fill(join(string.(THRESHOLDS), " & "), 3), " & "), " \\\\")
    println(io, "\\hline")
    for n in sizes
        i = findfirst(==(n), xs)
        isnothing(i) && error("no table of size $(n) in $(TABLES_PATH)")
        for (s, system) in enumerate(SYSTEMS)
            cells = [string(tables[i][s, p, c, error_metric(p)]) for p in 1:3 for c in columns]
            first = s == 1 ? "\\multirow{4}{*}{\$2^{$(Int(log2(n)))}\$}" : ""
            println(io, first, " & ", system, " & ", join(cells, " & "), " \\\\")
        end
        println(io, "\\hline")
    end
    print(io, "\\end{tabular}")
    return String(take!(io))
end

write(joinpath(OUT, "table1_errors.tex"), errors_tabular(MAIN_SIZES))
write(joinpath(OUT, "table_appendix_errors.tex"), errors_tabular(APPENDIX_SIZES))

## Figures

palette = Plots.palette(:tab10)

# the same scale for every panel of a problem, from the largest count
ymax(pid) = maximum(t[i, pid, j, error_metric(pid)] for t in tables for i in eachindex(SYSTEMS)
                    for j in eachindex(thresholds))
ylims_dict = Dict(problem => (0.8, 1.6 * (ymax(pid) + 1)) for (pid, problem) in enumerate(PROBLEMS))
# log axis for the counts: 0, 1, 10, 100, ... are drawn at 1, 2, 11, 101, ...
yshift(ys) = ys .+ 1
yaxis_options = (; yscale=:log10, yticks=([1, 2, 11, 101, 1001, 10001], ["0", "1", "10", "100", "1000", "10000"]),
                 yminorticks=false)
# log axis for the sizes, ticks at the powers of 2
xaxis_options = (; xscale=:log2, xlims=(0.85 * minimum(xs), 1.15 * maximum(xs)),
                 xticks=(filter(ispow2, xs), string.(filter(ispow2, xs))))

subplots = Any[]
for (rowpos, thresholdid) in enumerate(columns)
    threshold = thresholds[thresholdid]
    for (problemid, problem) in enumerate(PROBLEMS)
        p = plot(;
            xaxis_options...,
            yaxis_options...,
            ylims=ylims_dict[problem],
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
        # column titles only on the first row, x labels only on the last one,
        # y labels only on the first column
        rowpos == 1 && plot!(p; title=problem, titlefont=font(22, "Computer Modern"))
        rowpos == length(columns) && plot!(p; xlabel="Size")
        problemid == 1 && plot!(p; ylabel=latexstring("\\sigma = $(threshold)"))

        for (systemid, system) in enumerate(SYSTEMS)
            ys = [tables[xid][systemid, problemid, thresholdid, error_metric(problemid)] for xid in eachindex(xs)]
            plot!(
                p,
                xs,
                yshift(ys);
                label=string(system),
                color=palette[systemid],
                linewidth=2.5,
                marker=:circle,
                markersize=2.5,
                markerstrokewidth=0.5,
            )
        end
        push!(subplots, p)
    end
end

# the grid of the appendix
fig = plot(
    subplots...;
    layout=(length(columns), length(PROBLEMS)),
    link=:x,
    legend=:none,
    legendcolumns=4,
    size=(1400, 320 * length(columns)),
    bottom_margin=0Plots.mm,
)
savefig(fig, joinpath(OUT, "fig_appendix_errors.tex"))

# Fig. 3: the row of ROW_THRESHOLD alone, with its own titles and labels
rowid = findfirst(==(ROW_THRESHOLD), THRESHOLDS)
row = subplots[(3 * (rowid - 1) + 1):(3 * rowid)]
for (k, p) in enumerate(row)
    # the y label on the first panel only, or it runs into the panel on its left
    plot!(p; xlabel="Size", ylabel=k == 1 ? "\\# of errors" : "")
    plot!(p; title=PROBLEMS[k], titlefont=font(22, "Computer Modern"))
end
fig_row = plot(row...; layout=(1, 3), link=:x, size=(1400, 450))
savefig(fig_row, joinpath(OUT, "fig3_errors_sigma_$(ROW_THRESHOLD).tex"))

println("saved table1_errors.tex, table_appendix_errors.tex, fig3_errors_sigma_$(ROW_THRESHOLD).tex ",
        "and fig_appendix_errors.tex in $(OUT)")
