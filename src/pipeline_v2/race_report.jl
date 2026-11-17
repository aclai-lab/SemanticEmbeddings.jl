# Experiment grid: tables and figures of the race against Spartacus.
#
# From every race_<S>_<class>.jls of a category (errors_v2.jl). The speedup of
# a model set is Spartacus's total net time divided by the total time of the
# race (the set's scan and Spartacus side by side, first certain answer wins);
# net time = wall-clock time of the call minus the program's start-up.
#   <out>_giant_<question>.tex  longtable per question: a row per class and
#                               logic, Spartacus's mean net time per pair, then
#                               per base size one column per sigma and R (mean
#                               over the random sets) with the speedup;
#   <out>_<class>.{tex,pdf,png} one figure per class: a panel per question,
#                               speedup against the base size, one colour per
#                               logic, solid the base at --sigma, dashed the
#                               random sets (mean);
#   <out>_summary_<question>.{tex,pdf,png} one figure per question across the
#                               classes: share of pairs with a certifiable
#                               answer, mean time per pair (Spartacus solid,
#                               race dashed), share of those pairs certified
#                               by the set (base solid, random dashed), speedup
#                               (base at --sigma and the largest size);
#   <out>.csv                   every race row.
#
# julia --project=. src/pipeline_v2/race_report.jl --race experiments/<run>/A/tables/race_*.jls --sigma 0.8 --out experiments/<run>/A/article/race

using ArgParse
using Printf
using Serialization
using Statistics
using Plots
using PGFPlotsX

pgfplotsx()

const QUESTIONS = ["Satisfiability", "Equivalence", "Entailment"]
const SYSTEM_ORDER = [:K, :K4, :T, :S4, :D, :D4, :S5]
const CERTIFIES = Dict("Satisfiability" => "satisfiable", "Equivalence" => "not equivalent",
                       "Entailment" => "not entailed")

fmt_sigma(σ) = rstrip(rstrip(@sprintf("%.3f", σ), '0'), '.')
speedup(r) = r.spartacus_net / max(r.race_net, 1e-9)

function class_tex(label::AbstractString)
    m = match(r"^ratio_([\d.]+)$", label)
    isnothing(m) || return "\$L/N = $(rstrip(rstrip(m[1], '0'), '.'))\$"
    m = match(r"^H(\d+)_D(\d+)$", label)
    isnothing(m) || return "\$H = $(m[1]), D = $(m[2])\$"
    return label
end
function class_short(label::AbstractString)
    m = match(r"^ratio_([\d.]+)$", label)
    isnothing(m) || return rstrip(rstrip(m[1], '0'), '.')
    m = match(r"^H(\d+)_D(\d+)$", label)
    isnothing(m) || return "$(m[1])/$(m[2])"
    return label
end
function class_key(label::AbstractString)
    m = match(r"^ratio_([\d.]+)$", label)
    isnothing(m) || return (parse(Float64, m[1]), 0.0)
    m = match(r"^H(\d+)_D(\d+)$", label)
    isnothing(m) || return (parse(Float64, m[1]), parse(Float64, m[2]))
    return (Inf, Inf)
end

addline!(p, xs, ys; kw...) = isempty(xs) ? p : plot!(p, xs, ys; kw...)

function save_all(fig, base)
    for ext in ("tex", "pdf", "png")
        try
            savefig(fig, base * "." * ext)
        catch e
            @warn "could not save $(base).$(ext)" exception = e
        end
    end
end

function race_main()
    s = ArgParseSettings(; description="Race against Spartacus: tables and figures")
    @add_arg_table s begin
        "--race"
        arg_type = String
        nargs = '+'
        required = true
        "--sigma"
        help = "Sigma of the base drawn in the figures."
        arg_type = Float64
        default = 0.8
        "--caption"
        arg_type = String
        default = ""
        "--xlabel"
        arg_type = String
        default = "Test class"
        "--out"
        arg_type = String
        required = true
    end
    a = parse_args(s)

    rows = []
    for f in a["race"]
        append!(rows, deserialize(f)["rows"])
    end
    isempty(rows) && error("no race rows")
    classes = sort(unique(r.class for r in rows); by=class_key)
    systems = [s for s in SYSTEM_ORDER if any(r -> r.system == s, rows)]
    sizes = sort(unique(r.n for r in rows))
    sigmas = sort(unique(r.sigma for r in rows if r.set == "base"))
    nmax = maximum(sizes)
    palette = Plots.palette(:tab10)
    color_of(sys) = palette[findfirst(==(sys), SYSTEM_ORDER)]
    mkpath(dirname(a["out"]))

    open(a["out"] * ".csv", "w") do io
        println(io, join(string.(keys(first(rows))), ",") * ",speedup")
        for r in rows
            println(io, join(values(r), ",") * "," * string(speedup(r)))
        end
    end

    pick(c, sys, q, set, n; σ=NaN) = filter(r -> r.class == c && r.system == sys && r.question == q &&
                                                 r.set == set && r.n == n &&
                                                 (set == "random" || r.sigma == σ), rows)
    meanspeed(v) = isempty(v) ? NaN : mean(speedup.(v))

    # giant tables
    ncol = length(sizes) * (length(sigmas) + 1)
    for q in QUESTIONS
        io = IOBuffer()
        println(io, "% generated by src/pipeline_v2/race_report.jl; needs \\usepackage{longtable,booktabs}")
        println(io, "{\\scriptsize\\setlength{\\tabcolsep}{3pt}")
        println(io, "\\begin{longtable}{llr" * repeat("r", ncol) * "}")
        println(io, "\\caption{$(strip(a["caption"] * " " * q)): speedup of the race over Spartacus alone " *
                    "(total net time of Spartacus divided by total time of the race; net time = wall-clock time minus " *
                    "the start-up of the program). \\emph{Sp.}: Spartacus's mean net time per pair, in ms. For each base " *
                    "size, one column per \$\\sigma\$ and \$R\$, the mean over the random model sets.}\\\\")
        println(io, "\\toprule")
        h1 = "& & & " * join(["\\multicolumn{$(length(sigmas) + 1)}{c}{\$n = $(n)\$}" for n in sizes], " & ") * " \\\\"
        h2 = "Class & Logic & Sp. & " * join([join(vcat(fmt_sigma.(sigmas), ["\$R\$"]), " & ") for _ in sizes], " & ") * " \\\\"
        println(io, h1); println(io, h2); println(io, "\\midrule\n\\endfirsthead")
        println(io, h1); println(io, h2); println(io, "\\midrule\n\\endhead")
        for c in classes
            first_row = true
            for sys in systems
                any_row = filter(r -> r.class == c && r.system == sys && r.question == q, rows)
                isempty(any_row) && continue
                sp = 1000 * any_row[1].spartacus_net / any_row[1].pairs
                cells = String[@sprintf("%.2f", sp)]
                for n in sizes
                    for σ in sigmas
                        v = meanspeed(pick(c, sys, q, "base", n; σ))
                        push!(cells, isnan(v) ? "--" : @sprintf("%.1f", v))
                    end
                    v = meanspeed(pick(c, sys, q, "random", n))
                    push!(cells, isnan(v) ? "--" : @sprintf("%.1f", v))
                end
                println(io, (first_row ? class_tex(c) : "") * " & $(sys) & " * join(cells, " & ") * " \\\\")
                first_row = false
            end
            c == classes[end] || println(io, "\\midrule")
        end
        println(io, "\\bottomrule\n\\end{longtable}}")
        write(a["out"] * "_giant_" * lowercase(q) * ".tex", String(take!(io)))
    end

    common = (; grid=true, framestyle=:box, legend=:none, xtickfontsize=11, ytickfontsize=11,
              guidefontsize=14, titlefontsize=14, legendfontsize=10)

    # one figure per class: speedup against the base size, a panel per question
    for c in classes
        panels = []
        for (k, q) in enumerate(QUESTIONS)
            p = plot(; common..., title=q, xlabel="Base size n", ylabel=k == 1 ? "Speedup over Spartacus" : "",
                     xscale=:log2, yscale=:log10, xticks=(sizes, string.(sizes)),
                     legend=k == 1 ? :topleft : :none)
            for sys in systems
                xs = Int[]; ys = Float64[]; xr = Int[]; yr = Float64[]
                for n in sizes
                    v = meanspeed(pick(c, sys, q, "base", n; σ=a["sigma"]))
                    isnan(v) || (push!(xs, n); push!(ys, v))
                    w = meanspeed(pick(c, sys, q, "random", n))
                    isnan(w) || (push!(xr, n); push!(yr, w))
                end
                addline!(p, xs, ys; label=string(sys), color=color_of(sys), linewidth=2.5, marker=:circle, markersize=3)
                addline!(p, xr, yr; label="", color=color_of(sys), linewidth=1.8, linestyle=:dash, marker=:xcross, markersize=4)
            end
            hline!(p, [1.0]; color=:black, linewidth=1, label="")
            push!(panels, p)
        end
        save_all(plot(panels...; layout=(1, 3), size=(1500, 430)), a["out"] * "_" * c)
    end

    # one summary figure per question across the classes
    xs_all = collect(eachindex(classes))
    xt = (xs_all, class_short.(classes))
    for q in QUESTIONS
        ppos = plot(; common..., title="Pairs that are $(CERTIFIES[q]) (\\%)", xlabel=a["xlabel"], xticks=xt,
                    ylims=(-3, 103), legend=:bottomleft)
        ptime = plot(; common..., title="Mean time per pair (s)", xlabel=a["xlabel"], xticks=xt, yscale=:log10)
        pcert = plot(; common..., title="Certified by the set (\\%)", xlabel=a["xlabel"], xticks=xt, ylims=(-3, 103))
        pspeed = plot(; common..., title="Speedup over Spartacus", xlabel=a["xlabel"], xticks=xt, yscale=:log10)
        for sys in systems
            col = color_of(sys)
            bx = Int[]; pos = Float64[]; tsp = Float64[]; trace = Float64[]; cb = Float64[]; sb = Float64[]
            rx = Int[]; cr = Float64[]; sr = Float64[]
            for (k, c) in enumerate(classes)
                b = pick(c, sys, q, "base", nmax; σ=a["sigma"])
                if !isempty(b)
                    r = b[1]
                    push!(bx, k)
                    push!(pos, 100 * r.positives / r.pairs)
                    push!(tsp, r.spartacus_net / r.pairs)
                    push!(trace, r.race_net / r.pairs)
                    push!(cb, r.positives == 0 ? NaN : 100 * r.certified / r.positives)
                    push!(sb, speedup(r))
                end
                rr = pick(c, sys, q, "random", nmax)
                if !isempty(rr)
                    push!(rx, k)
                    p0 = rr[1].positives
                    push!(cr, p0 == 0 ? NaN : 100 * mean(x.certified for x in rr) / p0)
                    push!(sr, mean(speedup.(rr)))
                end
            end
            addline!(ppos, bx, pos; label=string(sys), color=col, linewidth=2.5, marker=:circle, markersize=3)
            keep = findall(t -> t > 0, tsp)
            addline!(ptime, bx[keep], tsp[keep]; label="", color=col, linewidth=2.5, marker=:circle, markersize=3)
            keep = findall(t -> t > 0, trace)
            addline!(ptime, bx[keep], trace[keep]; label="", color=col, linewidth=1.8, linestyle=:dash)
            keep = findall(!isnan, cb)
            addline!(pcert, bx[keep], cb[keep]; label="", color=col, linewidth=2.5, marker=:circle, markersize=3)
            keep = findall(!isnan, cr)
            addline!(pcert, rx[keep], cr[keep]; label="", color=col, linewidth=1.8, linestyle=:dash)
            addline!(pspeed, bx, sb; label="", color=col, linewidth=2.5, marker=:circle, markersize=3)
            addline!(pspeed, rx, sr; label="", color=col, linewidth=1.8, linestyle=:dash)
        end
        hline!(pspeed, [1.0]; color=:black, linewidth=1, label="")
        fig = plot(ppos, ptime, pcert, pspeed; layout=(1, 4), size=(1800, 430))
        save_all(fig, a["out"] * "_summary_" * lowercase(q))
    end
    println("saved the race tables and figures under $(a["out"])")
    return nothing
end

race_main()
