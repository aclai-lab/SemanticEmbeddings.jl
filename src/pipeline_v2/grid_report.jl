# Experiment grid: the colour-coded LaTeX report of one grid run.
#
# Reads errors_<S>_<class>.jls and race_<S>_<class>.jls of every category of a
# run of driver/run_grid.sh and writes, under --out:
#   body.tex                 the report body, to be \input by a main file that
#                            defines \GRID (the path of --out) and loads the
#                            packages listed in the header of body.tex;
#   fig/<cat>_<class>.pdf    speedup against base size, one panel per question,
#                            one colour per logic;
#   fig/<cat>_<class>_<S>.pdf errors and speedup against base size of one logic;
#   csv/                     the race and error CSVs of the run;
#   parameters.txt, timings.txt of the run.
#
# Pages, per category: one overview page per question (every class and logic),
# one page per class (every logic), one page per class and logic. Every page
# restates its parameters. Colour code of a base cell (errors): compared with
# the five random model sets of the same size,
#   winS  fewer errors than every random set, exact McNemar p < alpha against each;
#   winW  fewer errors than the random mean;
#   loseW more errors than the random mean;
#   loseS more errors than every random set, McNemar p < alpha against each;
# white on ties. Race cells: base speedup over random speedup, >= 1.25 winS,
# > 1.02 winW, < 0.98 loseW, <= 0.8 loseS. A logic's name is coloured loseS when
# random wins significantly anywhere on its row, loseW when it only wins weakly.
# Hand-written readings are picked up through \gridnote{<cat>}{<class>}{<S or all>}
# (see the main file).
#
# julia --project=. src/pipeline_v2/grid_report.jl --run experiments/<run> --out ~/Desktop/AAAI2027/<run>

using ArgParse
using Printf
using Serialization
using Statistics
using Plots

gr()

const QUESTIONS = ["Satisfiability", "Equivalence", "Entailment"]
const QSHORT = Dict("Satisfiability" => "Sat.", "Equivalence" => "Equiv.", "Entailment" => "Ent.")
const POSITIVE = Dict("Satisfiability" => "satisfiable", "Equivalence" => "not equivalent",
                      "Entailment" => "not entailed")
const SYSTEM_ORDER = [:K, :K4, :T, :S4, :D, :D4, :S5]
const SYSTEM_TEX = Dict(:K => "K", :K4 => "K4", :T => "T", :S4 => "S4", :D => "D", :D4 => "D4", :S5 => "S5")
const COLORS = Dict(:K => :royalblue, :K4 => :darkorange, :T => :forestgreen, :S4 => :firebrick,
                    :D => :darkviolet, :D4 => :saddlebrown, :S5 => :darkcyan)

fmt_sigma(σ) = rstrip(rstrip(@sprintf("%.3f", σ), '0'), '.')
speedup(r) = r.spartacus_net / max(r.race_net, 1e-9)
"Pairs the times are summed over: those Spartacus solved (internal clock), or all pairs."
solvedpairs(r) = hasproperty(r, :solved) ? r.solved : r.pairs

function class_key(label)
    m = match(r"^ratio_([\d.]+)$", label)
    isnothing(m) || return (parse(Float64, m[1]), 0.0)
    m = match(r"^H(\d+)_D(\d+)$", label)
    isnothing(m) || return (parse(Float64, m[1]), parse(Float64, m[2]))
    return (Inf, Inf)
end

function class_title(cat, label)
    m = match(r"^ratio_([\d.]+)$", label)
    if !isnothing(m)
        r = parse(Float64, m[1])
        return "\$L/N = $(round(Int, r))\$ (\$L = $(round(Int, 5r))\$ clauses)"
    end
    m = match(r"^H(\d+)_D(\d+)$", label)
    isnothing(m) || return "\$H = $(m[1])\$, \$D = $(m[2])\$"
    return label
end

function class_settings(cat, label, ps)
    if get(ps, "family", "cnf") == "random"
        m = match(r"^H(\d+)_D(\d+)$", label)
        h, d = parse(Int, m[1]), parse(Int, m[2])
        band = get(ps, "band", 3)
        return "Random formulae over \$\\neg, \\wedge, \\vee, \\rightarrow, \\Diamond, \\Box\$, leaves " *
               "letters, \$\\top\$, \$\\bot\$; exact height uniform in \$$(h - band + 1)..$(h)\$, " *
               "modal depth at most \$$(d)\$. Pool: 10\\,000 formulae for each of the classes " *
               "$(join(["\$" * replace(c, ":" => "/") * "\$" for c in ps["classes"]], ", ")) (height/modal depth)."
    else
        r = parse(Float64, match(r"^ratio_([\d.]+)$", label)[1])
        return "Random modal 3-CNF, \$N = $(ps["letters"])\$ letters, \$L = $(round(Int, r * ps["letters"]))\$ " *
               "clauses of 3 literals, modal depth \$d\\in\\{$(join(ps["depths"], ","))\\}\$ and " *
               "\$p\\in\\{$(join(fmt_sigma.(ps["pprops"]), ","))\\}\$ drawn per formula. Pool: 30\\,000 formulae " *
               "evenly over \$L/N\\in\\{$(join(round.(Int, ps["ratios"]), ","))\\}\$."
    end
end

# -- colour classification -------------------------------------------------

"Colour of a base error cell against the random sets of its size."
function err_class(r, alpha)
    ismissing(r.pool) && return ""
    m = mean(r.random)
    sig = !isempty(r.pvalues) && all(<(alpha), r.pvalues)
    r.pool < minimum(r.random) && sig && return "winS"
    r.pool > maximum(r.random) && sig && return "loseS"
    r.pool < m - 1e-9 && return "winW"
    r.pool > m + 1e-9 && return "loseW"
    return ""
end

function race_class(sb, sr)
    (isnan(sb) || isnan(sr)) && return ""
    q = sb / sr
    q >= 1.25 && return "winS"
    q > 1.02 && return "winW"
    q <= 0.8 && return "loseS"
    q < 0.98 && return "loseW"
    return ""
end

cell(text, cls) = isempty(cls) ? text : "\\cellcolor{$(cls)}$(text)"

function row_label(name, classes)
    "loseS" in classes && return "\\cellcolor{loseS}\\textbf{$(name)}"
    "loseW" in classes && return "\\cellcolor{loseW}$(name)"
    return name
end

fmt_err(x) = x isa Integer ? string(x) : @sprintf("%.1f", x)
function fmt_speed(x)
    isnan(x) && return "--"
    x >= 1000 && return @sprintf("%.0f", x)
    x >= 100 && return @sprintf("%.0f", x)
    x >= 10 && return @sprintf("%.1f", x)
    return @sprintf("%.2f", x)
end
fmt_p(p) = p < 0.001 ? "\\textless.001" : @sprintf("%.3f", p)

# -- data --------------------------------------------------------------------

struct Grid
    errors::Vector{Any}
    race::Vector{Any}
    ps::Dict{String,Any}         # pool settings per category
    classes::Dict{String,Vector{String}}
    systems::Dict{String,Vector{Symbol}}
    sizes::Vector{Int}
    sigmas::Vector{Float64}
end

function load_grid(run, categories; clock="net")
    errors, race = [], []
    used = Dict{String,String}()
    ps = Dict{String,Any}()
    classes = Dict{String,Vector{String}}()
    systems = Dict{String,Vector{Symbol}}()
    for cat in categories
        dir = joinpath(run, cat, "tables")
        isdir(dir) || continue
        # Spartacus's own clock where its race files exist, otherwise the older estimate
        files = sort(readdir(dir))
        internal = clock == "internal" && any(f -> startswith(f, "race_int_"), files)
        prefix = internal ? "race_int_" : "race_"
        used[cat] = internal ? "internal" : "net"
        for f in files
            if startswith(f, "errors_") && endswith(f, ".jls")
                d = deserialize(joinpath(dir, f))
                ps[cat] = d["pool_settings"]
                for r in d["rows"]
                    push!(errors, (; r..., cat))
                end
            elseif startswith(f, prefix) && endswith(f, ".jls") && (internal || !startswith(f, "race_int_"))
                d = deserialize(joinpath(dir, f))
                for r in d["rows"]
                    push!(race, (; r..., cat))
                end
            end
        end
        classes[cat] = sort(unique(r.class for r in errors if r.cat == cat); by=class_key)
        systems[cat] = [s for s in SYSTEM_ORDER if any(r -> r.cat == cat && r.system == s, errors)]
        haskey(ps, cat) && (ps[cat] = merge(ps[cat], Dict{String,Any}("_clock" => used[cat])))
    end
    sizes = sort(unique(r.n for r in errors))
    sigmas = sort(unique(r.sigma for r in errors))
    return Grid(errors, race, ps, classes, systems, sizes, sigmas)
end

function err_row(g, cat, c, sys, q, n, σ)
    v = filter(r -> r.cat == cat && r.class == c && r.system == sys && r.problem == q && r.n == n && r.sigma == σ,
               g.errors)
    return isempty(v) ? nothing : v[1]
end
function race_rows(g, cat, c, sys, q, set, n; σ=NaN)
    return filter(r -> r.cat == cat && r.class == c && r.system == sys && r.question == q && r.set == set &&
                       r.n == n && (set == "random" || r.sigma == σ), g.race)
end
meanspeed(v) = isempty(v) ? NaN : mean(speedup.(v))
meancert(v) = isempty(v) ? NaN : mean(r.positives == 0 ? NaN : 100 * r.certified / r.positives for r in v)

# -- tables ------------------------------------------------------------------

const LEGEND = "\\colorbox{winS}{\\strut base wins (significant)} \\colorbox{winW}{\\strut base better} " *
               "\\colorbox{loseW}{\\strut random better} \\colorbox{loseS}{\\strut random wins (significant)}"

"Errors table of one class: rows question x logic, columns size x (sigma..., R)."
function errors_table(io, g, cat, c, systems; alpha)
    k = length(g.sigmas) + 1
    println(io, "\\begin{tabular}{ll" * repeat("|" * repeat("r", k), length(g.sizes)) * "}")
    println(io, "\\toprule")
    println(io, "& & " * join(["\\multicolumn{$k}{c}{\$n = $(n)\$}" for n in g.sizes], " & ") * " \\\\")
    println(io, "Q. & Logic & " * join([join(vcat(fmt_sigma.(g.sigmas), ["\$R\$"]), " & ") for _ in g.sizes], " & ") *
                " \\\\")
    for q in QUESTIONS
        println(io, "\\midrule")
        first = true
        for sys in systems
            cells, cls = String[], String[]
            for n in g.sizes
                rr = nothing
                for σ in g.sigmas
                    r = err_row(g, cat, c, sys, q, n, σ)
                    if isnothing(r) || ismissing(r.pool)
                        push!(cells, "--")
                    else
                        cl = err_class(r, alpha)
                        push!(cls, cl)
                        push!(cells, cell(string(r.pool), cl))
                        rr = r
                    end
                end
                push!(cells, isnothing(rr) ? "--" : "\\textit{" * @sprintf("%.1f", mean(rr.random)) * "}")
            end
            println(io, (first ? QSHORT[q] : "") * " & " * row_label(SYSTEM_TEX[sys], cls) * " & " *
                        join(cells, " & ") * " \\\\")
            first = false
        end
    end
    println(io, "\\bottomrule\n\\end{tabular}")
end

"Race table of one class: speedup over Spartacus, rows question x logic."
function race_table(io, g, cat, c, systems)
    k = length(g.sigmas) + 1
    println(io, "\\begin{tabular}{ll" * repeat("|" * repeat("r", k), length(g.sizes)) * "}")
    println(io, "\\toprule")
    println(io, "& & " * join(["\\multicolumn{$k}{c}{\$n = $(n)\$}" for n in g.sizes], " & ") * " \\\\")
    println(io, "Q. & Logic & " * join([join(vcat(fmt_sigma.(g.sigmas), ["\$R\$"]), " & ") for _ in g.sizes], " & ") *
                " \\\\")
    for q in QUESTIONS
        println(io, "\\midrule")
        first = true
        for sys in systems
            cells, cls = String[], String[]
            for n in g.sizes
                sr = meanspeed(race_rows(g, cat, c, sys, q, "random", n))
                for σ in g.sigmas
                    sb = meanspeed(race_rows(g, cat, c, sys, q, "base", n; σ))
                    cl = race_class(sb, sr)
                    push!(cls, cl)
                    push!(cells, cell(fmt_speed(sb), cl))
                end
                push!(cells, "\\textit{" * fmt_speed(sr) * "}")
            end
            println(io, (first ? QSHORT[q] : "") * " & " * row_label(SYSTEM_TEX[sys], cls) * " & " *
                        join(cells, " & ") * " \\\\")
            first = false
        end
    end
    println(io, "\\bottomrule\n\\end{tabular}")
end

"Per-logic statistics of one class: positives, Spartacus time, timeouts, base sizes."
function stats_table(io, g, cat, c, systems)
    ns = length(g.sigmas)
    println(io, "\\begin{tabular}{l|rrr|rrr|rrr|" * repeat("r", ns) * "}")
    println(io, "\\toprule")
    println(io, "& \\multicolumn{3}{c|}{Positive pairs (\\%)} & \\multicolumn{3}{c|}{Spartacus, ms per solved pair} & " *
                "\\multicolumn{3}{c|}{Spartacus timeouts} & \\multicolumn{$ns}{c}{Base models after separation} \\\\")
    println(io, "Logic & Sat. & Equiv. & Ent. & Sat. & Equiv. & Ent. & Sat. & Equiv. & Ent. & " *
                join(["\$\\sigma = $(fmt_sigma(σ))\$" for σ in g.sigmas], " & ") * " \\\\")
    println(io, "\\midrule")
    for sys in systems
        cells = String[]
        rs = [first(race_rows(g, cat, c, sys, q, "base", g.sizes[1]; σ=g.sigmas[1])) for q in QUESTIONS]
        append!(cells, [@sprintf("%.1f", 100 * r.positives / r.pairs) for r in rs])
        append!(cells, [@sprintf("%.1f", 1000 * r.spartacus_net / solvedpairs(r)) for r in rs])
        append!(cells, [string(r.timeouts) for r in rs])
        for σ in g.sigmas
            r = err_row(g, cat, c, sys, QUESTIONS[1], g.sizes[1], σ)
            push!(cells, isnothing(r) ? "--" : string(r.base_models))
        end
        println(io, SYSTEM_TEX[sys] * " & " * join(cells, " & ") * " \\\\")
    end
    println(io, "\\bottomrule\n\\end{tabular}")
end

"Overview of one category for one question: rows class x logic, errors and race side by side."
function overview_table(io, g, cat, q; alpha)
    k = length(g.sigmas) + 1
    nc = length(g.sizes) * k
    println(io, "\\begin{tabular}{ll" * repeat("|" * repeat("r", k), length(g.sizes)) * "||" *
                repeat(repeat("r", k) * "|", length(g.sizes) - 1) * repeat("r", k) * "}")
    println(io, "\\toprule")
    println(io, "& & \\multicolumn{$nc}{c||}{Errors on 10\\,000 pairs} & \\multicolumn{$nc}{c}{Speedup over Spartacus} \\\\")
    sizes_h = join(["\\multicolumn{$k}{c}{\$n = $(n)\$}" for n in g.sizes], " & ")
    println(io, "& & " * sizes_h * " & " * sizes_h * " \\\\")
    sig_h = join([join(vcat(fmt_sigma.(g.sigmas), ["\$R\$"]), " & ") for _ in g.sizes], " & ")
    println(io, "Class & Logic & " * sig_h * " & " * sig_h * " \\\\")
    for c in g.classes[cat]
        println(io, "\\midrule")
        first = true
        for sys in g.systems[cat]
            cells, cls = String[], String[]
            for n in g.sizes
                rr = nothing
                for σ in g.sigmas
                    r = err_row(g, cat, c, sys, q, n, σ)
                    if isnothing(r) || ismissing(r.pool)
                        push!(cells, "--")
                    else
                        cl = err_class(r, alpha)
                        push!(cls, cl)
                        push!(cells, cell(string(r.pool), cl))
                        rr = r
                    end
                end
                push!(cells, isnothing(rr) ? "--" : "\\textit{" * @sprintf("%.1f", mean(rr.random)) * "}")
            end
            for n in g.sizes
                sr = meanspeed(race_rows(g, cat, c, sys, q, "random", n))
                for σ in g.sigmas
                    sb = meanspeed(race_rows(g, cat, c, sys, q, "base", n; σ))
                    push!(cells, cell(fmt_speed(sb), race_class(sb, sr)))
                end
                push!(cells, "\\textit{" * fmt_speed(sr) * "}")
            end
            println(io, (first ? class_title(cat, c) : "") * " & " * row_label(SYSTEM_TEX[sys], cls) * " & " *
                        join(cells, " & ") * " \\\\")
            first = false
        end
    end
    println(io, "\\bottomrule\n\\end{tabular}")
end

"Detailed tables of one logic in one class."
function detail_tables(io, g, cat, c, sys; alpha)
    k = length(g.sigmas)
    # errors with the spread of the random sets and the largest p-value
    println(io, "\\begin{tabular}{l" * repeat("|" * repeat("r", k) * "rr", length(g.sizes)) * "}")
    println(io, "\\toprule")
    println(io, "& " * join(["\\multicolumn{$(k + 2)}{c}{\$n = $(n)\$}" for n in g.sizes], " & ") * " \\\\")
    println(io, "Errors & " * join([join(vcat(["\$\\sigma = $(fmt_sigma(σ))\$" for σ in g.sigmas],
                                              ["\$R\$ mean", "\$R\$ range"]), " & ") for _ in g.sizes], " & ") * " \\\\")
    println(io, "\\midrule")
    for q in QUESTIONS
        cells = String[]
        pcells = String[]
        for n in g.sizes
            rr = nothing
            for σ in g.sigmas
                r = err_row(g, cat, c, sys, q, n, σ)
                if isnothing(r) || ismissing(r.pool)
                    push!(cells, "--"); push!(pcells, "--")
                else
                    cl = err_class(r, alpha)
                    push!(cells, cell(string(r.pool), cl))
                    push!(pcells, isempty(r.pvalues) ? "--" : fmt_p(maximum(r.pvalues)))
                    rr = r
                end
            end
            if isnothing(rr)
                append!(cells, ["--", "--"])
            else
                append!(cells, ["\\textit{" * @sprintf("%.1f", mean(rr.random)) * "}",
                                "$(minimum(rr.random))--$(maximum(rr.random))"])
            end
            append!(pcells, ["", ""])
        end
        println(io, QSHORT[q] * " & " * join(cells, " & ") * " \\\\")
        println(io, "{\\tiny max \$p\$} & " * join(["{\\tiny $(x)}" for x in pcells], " & ") * " \\\\")
    end
    println(io, "\\bottomrule\n\\end{tabular}")
    println(io, "\\\\[8pt]")   # the two tables sit in the rows of an outer one-column tabular
    # race: speedup and share of the positive pairs certified by the set
    println(io, "\\begin{tabular}{ll" * repeat("|" * repeat("r", k + 1), length(g.sizes)) * "}")
    println(io, "\\toprule")
    println(io, "& & " * join(["\\multicolumn{$(k + 1)}{c}{\$n = $(n)\$}" for n in g.sizes], " & ") * " \\\\")
    println(io, "Race & & " * join([join(vcat(["\$\\sigma = $(fmt_sigma(σ))\$" for σ in g.sigmas], ["\$R\$"]), " & ")
                                     for _ in g.sizes], " & ") * " \\\\")
    for q in QUESTIONS
        println(io, "\\midrule")
        sp, ce, tm = String[], String[], String[]
        for n in g.sizes
            rv = race_rows(g, cat, c, sys, q, "random", n)
            sr = meanspeed(rv)
            for σ in g.sigmas
                rb = race_rows(g, cat, c, sys, q, "base", n; σ)
                sb = meanspeed(rb)
                push!(sp, cell(fmt_speed(sb), race_class(sb, sr)))
                push!(ce, @sprintf("%.1f", meancert(rb)))
                push!(tm, isempty(rb) ? "--" : @sprintf("%.2f", 1000 * rb[1].race_net / solvedpairs(rb[1])))
            end
            push!(sp, "\\textit{" * fmt_speed(sr) * "}")
            push!(ce, "\\textit{" * @sprintf("%.1f", meancert(rv)) * "}")
            push!(tm, isempty(rv) ? "--" : "\\textit{" * @sprintf("%.2f", 1000 * mean(r.race_net for r in rv) / solvedpairs(rv[1])) * "}")
        end
        println(io, "$(QSHORT[q]) & speedup & " * join(sp, " & ") * " \\\\")
        println(io, " & certified \\% & " * join(ce, " & ") * " \\\\")
        println(io, " & race ms/pair & " * join(tm, " & ") * " \\\\")
    end
    println(io, "\\bottomrule\n\\end{tabular}")
end

# -- figures -------------------------------------------------------------------

const PLOT_COMMON = (; grid=true, framestyle=:box, xtickfontsize=9, ytickfontsize=9, guidefontsize=10,
                     titlefontsize=11, legendfontsize=8, fontfamily="Computer Modern")

"Readable ticks on a logarithmic speedup axis covering the values `ys`."
function logticks!(p, ys)
    v = filter(y -> isfinite(y) && y > 0, collect(ys))
    isempty(v) && return p
    lo, hi = minimum(v) / 1.15, maximum(v) * 1.15
    cands = sort(unique([m * 10.0^e for e in -1:6 for m in (1, 1.5, 2, 3, 5, 7)]))
    t = filter(x -> lo <= x <= hi, cands)
    length(t) > 7 && (t = filter(x -> any(m -> isapprox(x / 10.0^floor(log10(x)), m), (1, 2, 5)), t))
    length(t) < 2 && (t = [lo * 1.15, hi / 1.15])
    plot!(p; ylims=(lo, hi), yticks=(t, [x >= 10 ? string(round(Int, x)) : string(round(x; sigdigits=2)) for x in t]))
end

function class_figure(path, g, cat, c, σ0)
    panels = []
    for (k, q) in enumerate(QUESTIONS)
        p = plot(; PLOT_COMMON..., title=q, xlabel="Base size n", ylabel=k == 1 ? "Speedup over Spartacus" : "",
                 xscale=:log2, yscale=:log10, xticks=(g.sizes, string.(g.sizes)),
                 legend=k == 1 ? :outertopright : :none)
        ys = Float64[]
        for sys in g.systems[cat]
            yb = [meanspeed(race_rows(g, cat, c, sys, q, "base", n; σ=σ0)) for n in g.sizes]
            yr = [meanspeed(race_rows(g, cat, c, sys, q, "random", n)) for n in g.sizes]
            append!(ys, yb, yr)
            plot!(p, g.sizes, yb; label=SYSTEM_TEX[sys], color=COLORS[sys], linewidth=2, marker=:circle, markersize=3)
            plot!(p, g.sizes, yr; label="", color=COLORS[sys], linewidth=1.3, linestyle=:dash, marker=:x, markersize=4)
        end
        logticks!(p, ys)
        push!(panels, p)
    end
    savefig(plot(panels...; layout=(1, 3), size=(1200, 330), left_margin=4Plots.mm, bottom_margin=5Plots.mm), path)
end

function logic_figure(path, g, cat, c, sys)
    shades = [:lightskyblue, :royalblue, :navy]
    panels = []
    for (k, q) in enumerate(QUESTIONS)
        p = plot(; PLOT_COMMON..., title=q, ylabel=k == 1 ? "Errors (10 000 pairs)" : "", xscale=:log2,
                 xticks=(g.sizes, string.(g.sizes)), legend=k == 1 ? :best : :none)
        rr = [err_row(g, cat, c, sys, q, n, g.sigmas[1]) for n in g.sizes]
        if all(!isnothing, rr)
            lo = [minimum(r.random) for r in rr]
            hi = [maximum(r.random) for r in rr]
            m = [mean(r.random) for r in rr]
            plot!(p, g.sizes, m; ribbon=(m .- lo, hi .- m), fillalpha=0.2, color=:gray30, linestyle=:dash,
                  linewidth=1.5, label="random (mean, range)")
        end
        for (j, σ) in enumerate(g.sigmas)
            y = [begin r = err_row(g, cat, c, sys, q, n, σ); (isnothing(r) || ismissing(r.pool)) ? NaN : r.pool end
                 for n in g.sizes]
            plot!(p, g.sizes, y; color=shades[mod1(j, 3)], linewidth=2, marker=:circle, markersize=3,
                  label="base σ = $(fmt_sigma(σ))")
        end
        push!(panels, p)
    end
    for (k, q) in enumerate(QUESTIONS)
        p = plot(; PLOT_COMMON..., xlabel="Base size n", ylabel=k == 1 ? "Speedup over Spartacus" : "",
                 xscale=:log2, yscale=:log10, xticks=(g.sizes, string.(g.sizes)), legend=:none)
        rv = [race_rows(g, cat, c, sys, q, "random", n) for n in g.sizes]
        m = [meanspeed(v) for v in rv]
        lo = [isempty(v) ? NaN : minimum(speedup.(v)) for v in rv]
        hi = [isempty(v) ? NaN : maximum(speedup.(v)) for v in rv]
        plot!(p, g.sizes, m; ribbon=(m .- lo, hi .- m), fillalpha=0.2, color=:gray30, linestyle=:dash, linewidth=1.5)
        ys = vcat(lo, hi)
        for (j, σ) in enumerate(g.sigmas)
            y = [meanspeed(race_rows(g, cat, c, sys, q, "base", n; σ)) for n in g.sizes]
            append!(ys, y)
            plot!(p, g.sizes, y; color=shades[mod1(j, 3)], linewidth=2, marker=:circle, markersize=3)
        end
        logticks!(p, ys)
        push!(panels, p)
    end
    savefig(plot(panels...; layout=(2, 3), size=(1200, 560), left_margin=4Plots.mm, bottom_margin=4Plots.mm), path)
end

# -- automatic facts -----------------------------------------------------------

"One sentence counting the coloured cells of a set of error rows."
function verdict(rows, alpha)
    cl = [err_class(r, alpha) for r in rows if !ismissing(r.pool)]
    n = length(cl)
    return "Of the $(n) base cells, the base wins significantly in $(count(==("winS"), cl)), " *
           "is better without significance in $(count(==("winW"), cl)), ties in $(count(==(""), cl)), " *
           "is worse without significance in $(count(==("loseW"), cl)) and loses significantly in " *
           "$(count(==("loseS"), cl))."
end

# -- document -----------------------------------------------------------------

function settings_box(io, g, cat, c; sys=nothing)
    ps = g.ps[cat]
    println(io, "\\begin{settingsbox}")
    println(io, "\\textbf{Formulae.} " * class_settings(cat, c, ps) * " \\quad")
    if get(ps, "modelgen", "") == "witnesses"
        println(io, "\\textbf{Models.} Pool of 30\\,000 per logic: one-world models and Spartacus's witnesses of " *
                    "satisfiable 3-CNF (\$L/N\$ 2--8), at most 64 worlds; \$R\$ draws from the same 36\\,000 witnesses. \\quad")
    else
        println(io, "\\textbf{Models.} Pool of 30\\,000 per logic: half random graphs (1--$(ps["graphworlds"]) worlds), " *
                    "half cluster trees (depth $(first(ps["treedepths"]))--$(last(ps["treedepths"])), " *
                    "0--$(ps["maxbranch"]) children, cluster probability $(ps["clusterq"])), at most $(ps["maxworlds"]) " *
                    "worlds, closed for the logic; the 32 one-world models come first in every base (\$\\min(32, n/2)\$). \\quad")
    end
    println(io, "\\textbf{Base.} Cosine similarity, alternating isolation at \$\\sigma\\in\\{" *
                join(fmt_sigma.(g.sigmas), ", ") * "\\}\$; farthest-first order; sizes \$n\\in\\{" *
                join(g.sizes, ", ") * "\\}\$. \\quad")
    println(io, "\\textbf{Test.} 10\\,000 pairs \$(\\varphi_1, \\varphi_2)\$ of this class; ground truth and race " *
                "against Spartacus (timeout 60\\,s); \$R\$: mean of 5 random model sets of size \$n\$ from the pool's generator." *
                (get(ps, "_clock", "internal") == "net" ? " \\textbf{Race priced with the older estimate} (wall-clock time minus start-up; timeouts count 60\\,s), not yet with Spartacus's own clock." : "") *
                (isnothing(sys) ? "" : " \\quad\\textbf{Logic.} $(SYSTEM_TEX[sys])."))
    println(io, "\\end{settingsbox}")
end

"Spartacus's timeouts per class, logic and question, and how many of them each set certifies."
function timeouts_page(io, g, cat)
    any(r -> r.cat == cat && hasproperty(r, :timeouts_certified), g.race) || return
    nmax = maximum(g.sizes)
    k = length(g.sigmas) + 2
    println(io, "\\clearpage\\subsection*{$(cat), Spartacus's timeouts}")
    println(io, "\\addcontentsline{toc}{subsection}{Timeouts}")
    println(io, "\\noindent Pairs on which Spartacus gave no answer within 60\\,s (\\emph{Sp.}), and how many of them the " *
                "model sets settle anyway at \$n = $(nmax)\$: the base at each \$\\sigma\$ and \$R\$ (mean of the 5 random sets). " *
                "A set settles a timed-out pair when one of its models is a certificate: a model of \$\\varphi_1\$ " *
                "(satisfiable), a model where \$\\varphi_1\$ and \$\\varphi_2\$ differ (not equivalent), a model of " *
                "\$\\varphi_1\\wedge\\neg\\varphi_2\$ (not entailed); the answer is then certain, found in microseconds. " *
                "These pairs are left out of every time and speedup in this report.\\par\\smallskip")
    println(io, "\\noindent\\centerline{\\adjustbox{max width=\\linewidth, max totalheight=0.8\\textheight}{%")
    println(io, "\\begin{tabular}{ll" * repeat("|" * repeat("r", k), 3) * "}")
    println(io, "\\toprule")
    println(io, "& & " * join(["\\multicolumn{$k}{c}{$(q)}" for q in QUESTIONS], " & ") * " \\\\")
    println(io, "Class & Logic & " * join([join(vcat(["Sp."], fmt_sigma.(g.sigmas), ["\$R\$"]), " & ") for _ in QUESTIONS], " & ") * " \\\\")
    for c in g.classes[cat]
        println(io, "\\midrule")
        first = true
        for sys in g.systems[cat]
            cells = String[]
            for q in QUESTIONS
                rb = [race_rows(g, cat, c, sys, q, "base", nmax; σ) for σ in g.sigmas]
                rv = race_rows(g, cat, c, sys, q, "random", nmax)
                t = isempty(rv) ? 0 : rv[1].timeouts
                push!(cells, t == 0 ? "0" : "\\textbf{$(t)}")
                append!(cells, [isempty(v) ? "--" : string(v[1].timeouts_certified) for v in rb])
                push!(cells, isempty(rv) ? "--" : "\\textit{" * @sprintf("%.1f", mean(r.timeouts_certified for r in rv)) * "}")
            end
            println(io, (first ? class_title(cat, c) : "") * " & $(SYSTEM_TEX[sys]) & " * join(cells, " & ") * " \\\\")
            first = false
        end
    end
    println(io, "\\bottomrule\n\\end{tabular}}}\\par")
    println(io, "\\gridnote{$(cat)}{timeouts}{all}")
end

function write_body(out, g; alpha, sigma, bodyname="body.tex")
    io = IOBuffer()
    println(io, "% generated by src/pipeline_v2/grid_report.jl; needs booktabs, xcolor[table], graphicx, adjustbox and the")
    println(io, "% environment settingsbox, the macros \\GRID and \\gridnote{cat}{class}{logic or all} of the main file")
    catnames = Dict("A" => "Category A: random modal formulae", "B" => "Category B: random modal 3-CNF",
                    "C" => "Category C: random formulae on hard models",
                    "D" => "Category D: random modal 3-CNF on hard models")
    for cat in sort(collect(keys(g.classes)))
        println(io, "\\clearpage\\section{$(catnames[cat])}")
        for (k, q) in enumerate(QUESTIONS)
            k == 1 || println(io, "\\clearpage")
            println(io, "\\subsection*{$(cat), overview: $(lowercase(q))}")
            println(io, "\\addcontentsline{toc}{subsection}{Overview: $(lowercase(q))}")
            settings_box(io, g, cat, g.classes[cat][1])
            println(io, "\\noindent All classes of category $(cat), question \\emph{$(lowercase(q))}: errors of the base " *
                        "at each \$\\sigma\$ and of the random sets (\$R\$, mean of 5), and speedup of the race over " *
                        "Spartacus alone. A positive pair is one the models can certify ($(POSITIVE[q]))." *
                        " Formula class settings change from block to block: see the class pages.\\par\\smallskip")
            println(io, "\\noindent\\centerline{\\adjustbox{max width=\\linewidth, max totalheight=0.6\\textheight}{%")
            overview_table(io, g, cat, q; alpha)
            println(io, "}}\\par\\smallskip")
            rows = filter(r -> r.cat == cat && r.problem == q, g.errors)
            println(io, "\\noindent{\\footnotesize $(LEGEND)\\quad $(verdict(rows, alpha))}\\par")
            println(io, "\\gridnote{$(cat)}{overview}{$(lowercase(q))}")
        end
        timeouts_page(io, g, cat)
        println(io, "\\clearpage\\subsection{Classes}")
        for (k, c) in enumerate(g.classes[cat])
            k == 1 || println(io, "\\clearpage")
            println(io, "\\subsubsection*{$(cat), $(class_title(cat, c)): all logics}")
            println(io, "\\addcontentsline{toc}{subsubsection}{$(class_title(cat, c)), all logics}")
            settings_box(io, g, cat, c)
            # statistics on the left, the speedup figure on the right
            println(io, "\\noindent\\begin{minipage}[c]{0.44\\linewidth}\\resizebox{\\linewidth}{!}{%")
            stats_table(io, g, cat, c, g.systems[cat])
            println(io, "}\\end{minipage}\\hfill\\begin{minipage}[c]{0.545\\linewidth}")
            println(io, "\\includegraphics[width=\\linewidth]{\\GRID/fig/$(cat)_$(c).pdf}\\\\")
            println(io, "{\\scriptsize Speedup against base size: solid the base at \$\\sigma = $(fmt_sigma(sigma))\$, " *
                        "dashed the random sets (mean).}\\end{minipage}\\par\\smallskip")
            println(io, "\\noindent\\begin{minipage}[t]{0.495\\linewidth}\\centering\\textbf{Errors on 10\\,000 pairs}\\\\[2pt]")
            println(io, "\\resizebox{\\linewidth}{!}{%")
            errors_table(io, g, cat, c, g.systems[cat]; alpha)
            println(io, "}\\end{minipage}\\hfill")
            println(io, "\\begin{minipage}[t]{0.495\\linewidth}\\centering\\textbf{Speedup of the race over Spartacus}\\\\[2pt]")
            println(io, "\\resizebox{\\linewidth}{!}{%")
            race_table(io, g, cat, c, g.systems[cat])
            println(io, "}\\end{minipage}\\par\\smallskip")
            rows = filter(r -> r.cat == cat && r.class == c, g.errors)
            println(io, "\\noindent{\\footnotesize $(LEGEND)\\quad $(verdict(rows, alpha))}\\par")
            println(io, "\\gridnote{$(cat)}{$(c)}{all}")
        end
        println(io, "\\clearpage\\subsection{Logics}")
        for (k, (c, sys)) in enumerate(Iterators.product(g.systems[cat], g.classes[cat]) .|> reverse)
            k == 1 || println(io, "\\clearpage")
            println(io, "\\subsubsection*{$(cat), $(class_title(cat, c)), $(SYSTEM_TEX[sys])}")
            println(io, "\\addcontentsline{toc}{subsubsection}{$(class_title(cat, c)), $(SYSTEM_TEX[sys])}")
            settings_box(io, g, cat, c; sys)
            # the detailed tables across the page, then the figure beside statistics, legend and reading
            println(io, "\\noindent\\centerline{\\adjustbox{max width=\\linewidth, max totalheight=0.41\\textheight}{\\begin{tabular}{c}")
            detail_tables(io, g, cat, c, sys; alpha)
            println(io, "\\end{tabular}}}\\par\\smallskip")
            println(io, "\\noindent\\begin{minipage}[t]{0.42\\linewidth}\\vspace{0pt}")
            println(io, "\\includegraphics[width=\\linewidth]{\\GRID/fig/$(cat)_$(c)_$(sys).pdf}\\par")
            println(io, "{\\scriptsize Top: errors against base size (base at each \$\\sigma\$, random mean with " *
                        "its range). Bottom: speedup of the race over Spartacus.}")
            println(io, "\\end{minipage}\\hfill\\begin{minipage}[t]{0.55\\linewidth}\\vspace{0pt}")
            println(io, "{\\footnotesize\\resizebox{\\linewidth}{!}{%")
            stats_table(io, g, cat, c, [sys])
            println(io, "}}\\par\\smallskip{\\footnotesize $(LEGEND)}")
            rows = filter(r -> r.cat == cat && r.class == c && r.system == sys, g.errors)
            println(io, "\\par\\smallskip{\\footnotesize $(verdict(rows, alpha)) \\emph{max p}: the largest exact McNemar " *
                        "p-value against the 5 random sets. \\emph{certified}: share of the positive pairs certified " *
                        "by the set. \\emph{race ms/pair}: mean time of the race per pair.}\\par")
            println(io, "\\gridnote{$(cat)}{$(c)}{$(sys)}")
            println(io, "\\end{minipage}")
        end
    end
    write(joinpath(out, bodyname), String(take!(io)))
end

function report_main()
    s = ArgParseSettings(; description="Colour-coded LaTeX report of a grid run")
    @add_arg_table s begin
        "--run"
        arg_type = String
        required = true
        "--categories"
        arg_type = String
        nargs = '+'
        default = ["A", "B", "C", "D"]
        "--alpha"
        arg_type = Float64
        default = 0.05
        "--sigma"
        help = "Sigma of the base drawn in the class figures."
        arg_type = Float64
        default = 0.8
        "--clock"
        help = "Spartacus time: internal (its own Total time, race_int_ files, timeouts left out) or net (wall minus start-up)."
        arg_type = String
        default = "internal"
        "--out"
        arg_type = String
        required = true
        "--body"
        help = "File name of the body, so that categories can be written to separate files (e.g. body_d.tex)."
        arg_type = String
        default = "body.tex"
    end
    a = parse_args(s)
    g = load_grid(a["run"], a["categories"]; clock=a["clock"])
    out = a["out"]
    mkpath(joinpath(out, "fig"))
    mkpath(joinpath(out, "csv"))
    for f in ("parameters.txt", "timings.txt")
        isfile(joinpath(a["run"], f)) && cp(joinpath(a["run"], f), joinpath(out, f); force=true)
    end
    for cat in keys(g.classes)
        art = joinpath(a["run"], cat, "article")
        for f in ("race.csv", "giant_errors.csv")
            isfile(joinpath(art, f)) && cp(joinpath(art, f), joinpath(out, "csv", "$(cat)_$(f)"); force=true)
        end
        if a["clock"] == "internal"
            tab = joinpath(a["run"], cat, "tables")
            for f in readdir(tab)
                startswith(f, "race_int_") && endswith(f, ".csv") &&
                    cp(joinpath(tab, f), joinpath(out, "csv", "$(cat)_$(f)"); force=true)
            end
        end
        for c in g.classes[cat]
            el = joinpath(art, c, "errors_long.csv")
            isfile(el) && cp(el, joinpath(out, "csv", "$(cat)_$(c)_errors_long.csv"); force=true)
            class_figure(joinpath(out, "fig", "$(cat)_$(c).pdf"), g, cat, c, a["sigma"])
            for sys in g.systems[cat]
                logic_figure(joinpath(out, "fig", "$(cat)_$(c)_$(sys).pdf"), g, cat, c, sys)
            end
        end
    end
    write_body(out, g; alpha=a["alpha"], sigma=a["sigma"], bodyname=a["body"])
    println("saved the report body, figures and CSVs under $(out)")
end

report_main()
