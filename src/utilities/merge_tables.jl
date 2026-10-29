# Merge many tables produced by src/figures/sat_equiv_ent_table.jl (or by
# src/figures/sat_equiv_ent_table_v2.jl) into a single LaTeX table, with one
# group of rows for each file; each group starts with the size of the
# transformation base, read from the "_size_<n>_" part of the file name.
#
# Paste the names of the tables to merge in `tablenames` below (they are
# looked up in results/tables, and their order is preserved), then run:
# julia src/utilities/merge_tables.jl
#
# The merged table is printed and saved as
# results/tables/sat_eqv_ent_table_aggregated_<timestamp>.tex
#
# Every input table must have the same sections and the same column labels.

using Dates

tablenames = [
    # put your tables here, for example:
    # "sat_eqv_ent_table_v2_10_29_14_54_10_size_16_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",

    "sat_eqv_ent_table_v2_10_29_14_54_00_size_8_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    "sat_eqv_ent_table_v2_10_29_14_54_10_size_16_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    "sat_eqv_ent_table_v2_10_29_14_54_30_size_32_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    "sat_eqv_ent_table_v2_10_29_14_55_03_size_64_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    "sat_eqv_ent_table_v2_10_29_14_56_02_size_128_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_14_57_02_size_192_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    "sat_eqv_ent_table_v2_10_29_14_58_10_size_256_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_14_59_18_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_15_00_15_size_384_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_15_01_12_size_448_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    "sat_eqv_ent_table_v2_10_29_15_02_06_size_512_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_15_03_04_size_576_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_15_03_55_size_640_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_15_04_24_size_704_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_15_06_13_size_832_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_15_07_13_size_896_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # "sat_eqv_ent_table_v2_10_29_15_07_48_size_960_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    "sat_eqv_ent_table_v2_10_29_15_08_25_size_1024_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
]

TABLES_PATH = joinpath("results", "tables")

timestamp_now() = Dates.format(now(), "mm_dd_HH_MM_SS")

# look for the file as given, then inside results/tables
function resolve(file)
    isfile(file) && return file

    candidate = joinpath(TABLES_PATH, basename(file))
    isfile(candidate) && return candidate

    return error("table not found: $(file)")
end

function tablesize(file)
    m = match(r"_size_(\d+)_", basename(file))
    isnothing(m) && error("no _size_<n>_ in the file name: $(file)")
    return m[1]
end

"""
Read a table produced by sat_equiv_ent_table(_v2).jl.

Return the sections (a vector of (name, number of columns) pairs), the
column labels (as LaTeX cells, e.g. "\\multicolumn{1}{c|}{\$0.6\$}") and
the rows (each one is a vector of cells, the first one being the system).
"""
function readtable(file)
    lines = readlines(file)

    # the line with the names of the sections
    sectionline = lines[findfirst(
        l -> startswith(l, "\\multirow{2}{*}"), lines
    )]
    sections = [
        (m[2], parse(Int, m[1])) for
        m in eachmatch(r"\\multicolumn\{(\d+)\}\{c\|\}\{([^}]*)\}", sectionline)
    ]

    # the line with the labels of the columns
    labelline = lines[findfirst(l -> startswith(l, "\\cline"), lines)]
    labels = split(strip(replace(labelline, r"\s*\\\\\s*$" => "")), " & ")[2:end]

    # the rows; each one starts with the name of the system
    rows = Vector{Vector{String}}()
    for l in lines
        if startswith(l, "\\multicolumn{1}{|c|}")
            l = replace(l, r"\s*\\\\\s*(\\hline)?\s*$" => "")
            push!(rows, String.(split(l, " & ")))
        end
    end

    return sections, String.(labels), rows
end

function mergetables(files)
    tables = [readtable(f) for f in files]
    sections, labels, _ = tables[1]

    for (f, (s, l, _)) in zip(files, tables)
        if s != sections || l != labels
            error("$(f) has different sections or columns than $(files[1])")
        end
    end

    nlabels = length(labels)
    lines = String[]

    push!(
        lines,
        "\\begin{tabular}{c|c|" *
        join(["c"^n for (_, n) in sections], "|") *
        "|}",
    )

    push!(lines, "\\multirow{2}{*}{Size} & \\multirow{2}{*}{System}")
    for (name, n) in sections
        push!(lines, "& \\multicolumn{$(n)}{c|}{$(name)}")
    end
    push!(lines, "\\\\")

    push!(lines, "% \\cline{3-$(2 + nlabels)}")
    push!(lines, "&")
    for (i, label) in enumerate(labels)
        push!(lines, "& " * label * (i == nlabels ? " \\\\" : ""))
    end
    push!(lines, "\\hline")

    for (f, (_, _, rows)) in zip(files, tables)
        push!(lines, "")
        push!(
            lines,
            "\\multirow[c]{$(length(rows))}{*}" *
            "{\\rotatebox[origin=c]{90}{\\Large $(tablesize(f))}}",
        )

        for (i, row) in enumerate(rows)
            push!(lines, "")
            push!(
                lines,
                "& " *
                join(row, " & ") *
                (i == length(rows) ? " \\\\ \\hline" : " \\\\"),
            )
        end
    end

    push!(lines, "")
    push!(lines, "\\end{tabular}")

    return join(lines, "\n")
end

isempty(tablenames) && error("put the tables to merge in `tablenames`")

files = resolve.(tablenames)
table = mergetables(files)

println(table)

mkpath(TABLES_PATH)
output = joinpath(
    TABLES_PATH, "sat_eqv_ent_table_aggregated_$(timestamp_now()).tex"
)
open(output, "w") do io
    println(io, table)
end

println("\nSaved: $(output)")
