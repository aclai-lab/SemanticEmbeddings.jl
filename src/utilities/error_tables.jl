# The error tables written by src/figures/sat_equiv_ent_table.jl in data/tables, as used
# by src/figures/table_summary_plot.jl and src/figures/paper_tables.jl.
#
# Each table is shaped as follows:
# 1st index: system (K, K4, T, S4)
# 2nd index: problem (sat=1, equiv=2, entail=3)
# 3rd index: models (one column per sigma threshold)
# 4th index: tp=1, tn=2, fp=3, fn=4
# The errors are the satisfiable formulae no model satisfies (fn) and the pairs
# wrongly found equivalent or entailed (fp).

const TABLES_PATH = joinpath("data", "tables")
const SYSTEMS = [:K, :K4, :T, :S4]
const PROBLEMS = ["Satisfiability", "Equivalence", "Entailment"]

"Index (in the 4th dimension of a table) of the errors of the problem with index `problem`."
error_metric(problem::Int) = problem == 1 ? 4 : 3

function table_stamp(f)
    return match(r"^sat_eqv_ent_table_v2_(\d\d_\d\d_\d\d_\d\d_\d\d)_", f)[1]
end
table_columns(f) = match(r"_system_[^_]+_(.*)\.jls$", f)[1]
table_size(f) = parse(Int, match(r"_size_(\d+)_", f)[1])
"""
The thresholds of the columns, from the name: ..._system_KK4TS4_0.6_0.7_..._0.99_cosine_...
(the numbers after the systems, up to the first measure). Older tables have a last
column for a random base, marked by `_R_` in the name; it is simply not read.
"""
function table_thresholds(f)
    fields = split(match(r"_system_[^_]+_(.*)\.jls$", f)[1], "_")
    return parse.(Float64, fields[1:(findfirst(x -> isnothing(tryparse(Float64, x)), fields) - 1)])
end

"""
The newest table of every size, among the tables with the same columns (thresholds
and measures) as the newest one, sorted by size.
"""
function newest_tables(dir=TABLES_PATH)
    files = filter(
        f -> occursin(r"^sat_eqv_ent_table_v2_.*_size_\d+_.*\.jls$", f),
        readdir(dir),
    )
    isempty(files) && error(
        "no table in $(dir): run driver/make_sat_equiv_ent_tables.sh first"
    )
    newest = argmax(table_stamp, files)
    bysize = Dict{Int,String}()
    for f in filter(f -> table_columns(f) == table_columns(newest), files)
        n = table_size(f)
        (!haskey(bysize, n) || table_stamp(f) > table_stamp(bysize[n])) &&
            (bysize[n] = f)
    end
    return [bysize[n] for n in sort(collect(keys(bysize)))]
end
