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
# results/tables/sat_eqv_ent_table_aggregated_<timestamp>.tex (the tabular, to
# \input in the article), together with
# results/tables/sat_eqv_ent_table_aggregated_<timestamp>_landscape.tex, a
# complete document that prints the table on one landscape A4 page (compiled to
# PDF when pdflatex is available).
#
# In every row and section, each cell is compared with the random base R (the
# last column of the section): green when it has fewer errors than R, red when it
# has more, white when it ties. The tables hold totals only, so there is no
# significance test here.
#
# If `tablenames` is left empty, the newest table of every size is taken among
# the tables with the same columns (thresholds and measures) as the newest one.
#
# Every input table must have the same sections and the same column labels.

using Dates

tablenames = String[
    # put your tables here (looked up in results/tables), for example:
    # "sat_eqv_ent_table_v2_10_29_14_54_00_size_8_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_R_cosine_cosine_cosine_cosine_cosine_cosine.tex",
    # or leave it empty to take the newest table of every size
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

# the number in a cell, which may be wrapped as \multicolumn{1}{c|}{<n>}
cellvalue(cell) = parse(Int, match(r"(\d+)\}?\s*$", strip(cell))[1])

function colourcell(cell, colour)
    m = match(r"^(\\multicolumn\{1\}\{[^}]*\}\{)(.*)\}$", strip(cell))
    isnothing(m) && return "\\cellcolor{$(colour)}" * strip(cell)
    return m[1] * "\\cellcolor{$(colour)}" * m[2] * "}"
end

# colour the cells of a row (system name excluded) against R, section by section
function compare_with_random(cells, sections)
    out = copy(cells)
    start = 1
    for (_, n) in sections
        r = cellvalue(cells[start + n - 1])
        for j in start:(start + n - 2)
            v = cellvalue(cells[j])
            v < r && (out[j] = colourcell(cells[j], "betterR"))
            v > r && (out[j] = colourcell(cells[j], "worseR"))
        end
        start += n
    end
    return out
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
                join(vcat(row[1:1], compare_with_random(row[2:end], sections)), " & ") *
                (i == length(rows) ? " \\\\ \\hline" : " \\\\"),
            )
        end
    end

    push!(lines, "")
    push!(lines, "\\end{tabular}")

    return join(lines, "\n")
end

# the newest table of every size, among those with the columns of the newest table
function newest_tables()
    files = filter(f -> occursin(r"^sat_eqv_ent_table_v2_.*_size_\d+_.*\.tex$", f), readdir(TABLES_PATH))
    isempty(files) && error("no table in $(TABLES_PATH): put the tables to merge in `tablenames`")
    stamp(f) = match(r"^sat_eqv_ent_table_v2_(\d\d_\d\d_\d\d_\d\d_\d\d)_", f)[1]
    columns(f) = match(r"_system_[^_]+_(.*)\.tex$", f)[1]
    newest = argmax(stamp, files)
    same = filter(f -> columns(f) == columns(newest), files)
    bysize = Dict{Int,String}()
    for f in same
        n = parse(Int, tablesize(f))
        (!haskey(bysize, n) || stamp(f) > stamp(bysize[n])) && (bysize[n] = f)
    end
    return [joinpath(TABLES_PATH, bysize[n]) for n in sort(collect(keys(bysize)))]
end

files = isempty(tablenames) ? newest_tables() : resolve.(tablenames)
println("Merging:\n  " * join(basename.(files), "\n  "))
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

# a complete document: the table alone on one landscape A4 page
landscape = replace(output, r"\.tex$" => "_landscape.tex")
open(landscape, "w") do io
    println(io, raw"""\documentclass{article}
\usepackage[a4paper,landscape,margin=0.8cm]{geometry}
\usepackage{multirow,graphicx,adjustbox}
\usepackage[table]{xcolor}
\definecolor{betterR}{RGB}{214,238,208}
\definecolor{worseR}{RGB}{250,214,200}
\pagestyle{empty}
\begin{document}
\noindent\centerline{\adjustbox{max width=\linewidth, max totalheight=0.95\textheight}{%""")
    println(io, table)
    println(io, raw"""}}\par\smallskip
\noindent{\footnotesize Errors on the test pairs: satisfiable formulae no model satisfies (Satisfiability), pairs the models wrongly
call equivalent or entailed (Equivalence, Entailment). Columns: similarity threshold $\sigma$ of the base, and $R$, a random base of
the same size. \colorbox{betterR}{fewer errors than $R$} \colorbox{worseR}{more errors than $R$} (same row and section; totals only,
no significance test).}
\end{document}""")
end
println("Saved: $(landscape)")
if !isnothing(Sys.which("pdflatex"))
    cd(dirname(landscape)) do
        run(pipeline(`pdflatex -interaction=nonstopmode $(basename(landscape))`; stdout=devnull))
    end
    println("Saved: $(replace(landscape, r"\.tex$" => ".pdf"))")
end
