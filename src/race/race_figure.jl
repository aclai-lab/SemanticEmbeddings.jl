# Fig. 4 of the paper: the race against Spartacus as ONE tikzpicture, three panels side
# by side and one shared legend below, sized to fit the 7in text width of the AAAI
# two-column format (figure*). It needs nothing beyond pgfplots.
#
# It reads the CSV files written by src/race/race.jl (driver/race.sh) in results/race
# and writes results/paper/fig4_race_sigma_0.9.tex. From the root of the project:
#   julia --project=. src/race/race_figure.jl
# Each panel shows Spartacus (black diamonds) and the hybrid with the 0.9-separated
# base (squares), coloured by logic as in Fig. 3.

using Printf

const RESULTS = joinpath("results", "race")
const OUT = joinpath("results", "paper")
const SIGMA = "0.9"

# logic, base size, problem, panel title, colour of the hybrid curves
const PANELS = [("S4", 32, "SAT", "Satisfiability", "red"),
                ("T", 32, "EQUIV", "Equivalence", "green!60!black"),
                ("K4", 32, "ENTAIL", "Entailment", "orange")]
# cm: width and height of each plotting area, distance between panels; the figure is
# then 504pt wide, within the 7in (506pt) text width
const WIDTH, HEIGHT, SHIFT = 4.9, 3.4, 5.65

"The rows of a race CSV file, as dictionaries from column name to text."
function load(dir, logic, sigma, size, problem)
    lines = readlines(joinpath(dir, "$(logic)_sigma_$(sigma)_size_$(size)_$(problem).csv"))
    header = split(lines[1], ",")
    return [Dict(zip(header, split(l, ","))) for l in lines[2:end] if !isempty(l)]
end

coords(rows, col) = join(@sprintf("(%s,%.4g)", r["height"], parse(Float64, r[col])) for r in rows)

function race_figure()
    tex = [@sprintf("""\\begin{tikzpicture}[font=\\footnotesize]
        \\pgfplotsset{every axis/.append style={width=%scm, height=%scm, scale only axis=true,
            xlabel={Formula height}, xmin=1, ymin=0, ymajorgrids=true, grid style=dashed,
            title style={yshift=-1ex}, tick label style={font=\\scriptsize}}}""", WIDTH, HEIGHT)]
    for (i, (logic, size, problem, title, colour)) in enumerate(PANELS)
        rows = load(RESULTS, logic, SIGMA, size, problem)
        ymax = 1.08 * maximum(parse(Float64, r[c]) for r in rows for c in ("spartacus_ms", "hybrid_ms"))
        timeouts = sum(parse(Int, r["timeouts"]) for r in rows)
        opts = @sprintf("name=P%d, at={(%.2fcm,0)}, title={%s (%s, \$n=2^{%d}\$)}, xmax=%s, ymax=%.3g",
                        i - 1, (i - 1) * SHIFT, title, logic, Int(log2(size)), rows[end]["height"], ymax)
        i == 1 && (opts *= ", ylabel={Time (ms)}")
        if i == 2
            # the one legend of the figure, centred below the middle panel; the markers are
            # gray because the colour of the hybrid curves changes with the logic
            opts *= ", legend columns=2, legend style={at={(0.5,-0.32)}, anchor=north, draw=none," *
                    " /tikz/every even column/.append style={column sep=0.5cm}}"
        end
        push!(tex, "\\begin{axis}[$(opts)]")
        if i == 2
            push!(tex, "\\addlegendimage{black, mark=diamond*}\\addlegendentry{Pure reasoning}")
            push!(tex, "\\addlegendimage{gray, mark=square}\\addlegendentry{Hybrid, \$\\sigma=$(SIGMA)\$}")
        end
        push!(tex, "\\addplot[black, mark=diamond*, mark size=1.5pt, forget plot] coordinates {% Spartacus, its own total time\n" *
                   "    $(coords(rows, "spartacus_ms"))};")
        push!(tex, "\\addplot[$(colour), mark=square, mark size=1.5pt, forget plot] coordinates " *
                   "{% hybrid, sigma = $(SIGMA) ($(timeouts) Spartacus timeouts, left out)\n" *
                   "    $(coords(rows, "hybrid_ms"))};")
        push!(tex, "\\end{axis}")
    end
    push!(tex, "\\end{tikzpicture}")
    mkpath(OUT)
    out = joinpath(OUT, "fig4_race_sigma_$(SIGMA).tex")
    write(out, join(tex, "\n") * "\n")
    println("saved $(out)")
end

race_figure()
