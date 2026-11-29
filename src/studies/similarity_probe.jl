# Similarity of formulae through a representation base (grid report, section
# "Similarity of formulae"): the examples of Table 2 of the AAAI 2026 paper,
# generated at scale, and the perturbation experiment of its Figure 6.
#
# The similarity of two formulae is the cosine similarity of their embeddings:
# the 0/1 vectors of their truth values at the root of the models of a base
# (the grid's base of the logic at --sigma, size --n, one-world models first).
# Two all-zero vectors (both formulae false in every model) count as
# similarity 1, one all-zero vector as 0.
#
# Examples (categories A and C, which share their formulae; small random formulae of height --exheight, modal depth
# --exdepth; category B, 3-CNF of the smallest level): for a random φ1, three
# companions, each rewritten by --rewrites random equivalence-preserving rules
# (¬¬X, ◊X ↔ ¬□¬X, □X ↔ ¬◊¬X, X→Y ↔ ¬X∨Y, De Morgan), as φ2 in Table 2:
#   equivalent   the rewriting only (similarity must be 1);
#   small change one leaf changed (a letter replaced by another), then rewritten;
#   negated      ¬φ1 with one leaf changed, then rewritten.
# The changed leaf is printed in purple. Similarities in every logic.
#
# Perturbations (as Figure 6): one node of φ1 is replaced (a letter by another
# letter, a unary connective by another unary, a binary by another binary, as
# src/perturbations.jl). Category A: the node is at depth 2i-1 or 2i from the
# root in bin i (bin 1 next to the root), on the grid's test formulae of each
# class. Category B: the node is inside a clause (never a conjunction of
# clauses) at modal depth k = 0..3 (the number of boxes and diamonds above it).
#
# Writes <out>/similarity.tex (examples and figures), <out>/fig/sim_*.pdf and
# <out>/csv/similarity_*.csv.
#
# julia --project=. -t auto src/studies/similarity_probe.jl --run experiments/<run> --out ~/Desktop/AAAI2027/<run>

include(joinpath(@__DIR__, "..", "pipeline_v2", "common_v2.jl"))
using StatsPlots
gr()

function parse_sim_commandline()
    s = ArgParseSettings(; description="Similarity examples and perturbation experiment")
    @add_arg_table s begin
        "--run"
        arg_type = String
        required = true
        "--categories"
        arg_type = String
        nargs = '+'
        default = ["A", "B"]
        "--systems"
        arg_type = Symbol
        nargs = '+'
        default = [:K, :K4, :T, :S4, :D, :D4]
        "--sigma"
        arg_type = Float64
        default = 0.8
        "--n"
        arg_type = Int
        default = 512
        "--oneworld"
        arg_type = Int
        default = 32
        "--examples"
        help = "Formulae φ1 of the example tables, per category (3 pairs each)."
        arg_type = Int
        default = 12
        "--exheight"
        arg_type = Int
        default = 5
        "--exdepth"
        arg_type = Int
        default = 3
        "--rewrites"
        arg_type = Int
        default = 3
        "--perbin"
        help = "Perturbed pairs per bin."
        arg_type = Int
        default = 1000
        "--rng"
        arg_type = Int
        default = 3029
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

# -- a small formula tree with a mark on the changed node -----------------------

struct FNode
    op::Symbol          # :atom :top :bot :not :dia :box :and :or :imp
    name::String
    kids::Vector{FNode}
    mark::Bool
end
FNode(op::Symbol, kids::FNode...; mark=false) = FNode(op, "", collect(kids), mark)
leaf(name) = FNode(:atom, name, FNode[], false)
withmark(n::FNode) = FNode(n.op, n.name, n.kids, true)
withkids(n::FNode, kids) = FNode(n.op, n.name, kids, n.mark)

const UNARY = (:not, :dia, :box)
const BINARY = (:and, :or, :imp)

function fromsole(φ)
    tok = SoleLogics.token(φ)
    ch = collect(SoleLogics.children(φ))
    if isempty(ch)
        tok == (⊤) && return FNode(:top, "", FNode[], false)
        tok == (⊥) && return FNode(:bot, "", FNode[], false)
        return leaf(syntaxstring(φ))
    end
    op = tok == (¬) ? :not : tok == (◊) ? :dia : tok == (□) ? :box : tok == (∧) ? :and : tok == (∨) ? :or :
         tok == (→) ? :imp : error("unknown connective $(tok)")
    return FNode(op, "", [fromsole(c) for c in ch], false)
end

function tosole(n::FNode)
    n.op == :atom && return Atom(n.name)
    n.op == :top && return ⊤
    n.op == :bot && return ⊥
    k = [tosole(c) for c in n.kids]
    n.op == :not && return ¬(k[1])
    n.op == :dia && return ◊(k[1])
    n.op == :box && return □(k[1])
    n.op == :and && return ∧(k[1], k[2])
    n.op == :or && return ∨(k[1], k[2])
    return →(k[1], k[2])
end

"Every path (child indices from the root) with the node's depth and modal depth."
function nodes_with_depths(n::FNode)
    out = Tuple{Vector{Int},Int,Int,FNode}[]
    function walk(m, path, depth, mdepth)
        push!(out, (copy(path), depth, mdepth, m))
        for (i, c) in enumerate(m.kids)
            push!(path, i)
            walk(c, path, depth + 1, mdepth + (m.op in (:dia, :box) ? 1 : 0))
            pop!(path)
        end
    end
    walk(n, Int[], 0, 0)
    return out
end

function replace_at(n::FNode, path, f)
    isempty(path) && return f(n)
    kids = copy(n.kids)
    kids[path[1]] = replace_at(kids[path[1]], path[2:end], f)
    return withkids(n, kids)
end

"The node changed as in src/perturbations.jl, marked."
function mutate_node(rng, n::FNode, letters)
    if n.op == :atom
        return withmark(leaf(rand(rng, filter(!=(n.name), letters))))
    elseif n.op in UNARY
        return FNode(rand(rng, filter(!=(n.op), collect(UNARY))), "", n.kids, true)
    elseif n.op in BINARY
        return FNode(rand(rng, filter(!=(n.op), collect(BINARY))), "", n.kids, true)
    end
    return n
end
mutable_node(n) = n.op != :top && n.op != :bot

"One random equivalence-preserving rewriting at a random node."
function rewrite_once(rng, φ::FNode)
    cands = nodes_with_depths(φ)
    path, _, _, n = rand(rng, cands)
    f = m -> begin
        rules = Function[x -> FNode(:not, FNode(:not, x))]
        m.op == :dia && push!(rules, x -> FNode(:not, FNode(:box, FNode(:not, x.kids[1]))))
        m.op == :box && push!(rules, x -> FNode(:not, FNode(:dia, FNode(:not, x.kids[1]))))
        m.op == :imp && push!(rules, x -> FNode(:or, FNode(:not, x.kids[1]), x.kids[2]))
        m.op == :or && push!(rules, x -> FNode(:not, FNode(:and, FNode(:not, x.kids[1]), FNode(:not, x.kids[2]))))
        m.op == :and && push!(rules, x -> FNode(:not, FNode(:or, FNode(:not, x.kids[1]), FNode(:not, x.kids[2]))))
        # prefer a rule other than the double negation when there is one
        r = length(rules) > 1 ? rand(rng, rules[2:end]) : rules[1]
        out = r(m)
        m.mark ? withmark(out) : out
    end
    return replace_at(φ, path, f)
end
rewrite(rng, φ, k) = foldl((ψ, _) -> rewrite_once(rng, ψ), 1:k; init=φ)

const OPTEX = Dict(:and => "\\wedge", :or => "\\vee", :imp => "\\rightarrow")
function totex(n::FNode; top=true)
    s = if n.op == :atom
        n.name
    elseif n.op == :top
        "\\top"
    elseif n.op == :bot
        "\\bot"
    elseif n.op in UNARY
        (n.op == :not ? "\\neg " : n.op == :dia ? "\\Diamond " : "\\Box ") * totex(n.kids[1]; top=false)
    else
        inner = totex(n.kids[1]; top=false) * " " * OPTEX[n.op] * " " * totex(n.kids[2]; top=false)
        top ? inner : "(" * inner * ")"
    end
    return n.mark ? "\\textcolor{purple}{" * s * "}" : s
end

# -- embeddings ------------------------------------------------------------------

function cosine01(a::AbstractVector{Bool}, b::AbstractVector{Bool})
    na, nb = count(a), count(b)
    (na == 0 && nb == 0) && return 1.0
    (na == 0 || nb == 0) && return 0.0
    return count(a .& b) / sqrt(na * nb)
end

"For every logic of a category: the base models at size n, and the letters."
function load_bases(a, cat)
    out = Dict{Symbol,Any}()
    ps = nothing
    for sys in a["systems"]
        dir = joinpath(a["run"], cat, "bases")
        b = deserialize(joinpath(dir, "base_$(sys)_sigma_$(a["sigma"]).jls"))
        pool = deserialize(b["pool"])
        ps = pool["settings"]
        # the farthest-first order of a large base takes minutes: cache the chosen models
        cachefile = joinpath(dir, "selection_$(sys)_sigma_$(a["sigma"])_n_$(a["n"])_k_$(a["oneworld"]).jls")
        idx = if isfile(cachefile)
            deserialize(cachefile)
        else
            sel = v2_selection(pool["A"], b["rows"], b["cols"], pool["M"], b["simmeasure"], a["n"], a["oneworld"])
            x = v2_models_at(sel, a["n"])
            serialize(cachefile, x)
            x
        end
        out[sys] = pool["M"][idx]
        pool = nothing; GC.gc()
        println("[$(timestamp())] $(cat), $(sys): base of $(length(out[sys])) models")
        flush(stdout)
    end
    return out, ps
end

"Similarities of the pairs (F1[i], F2[i]) through the models M."
function similarities(F1, F2, M, AP)
    T1 = check_matrix(F1, M, AP)
    T2 = check_matrix(F2, M, AP)
    return [cosine01(view(T1, i, :), view(T2, i, :)) for i in axes(T1, 1)]
end

# -- examples --------------------------------------------------------------------

function examples(a, cat, models, ps, io, csvio)
    rng = Xoshiro(a["rng"] + (cat in ("A", "C") ? 1 : 2))
    N = ps["letters"]
    AP = v2_alphabet(N)
    letters = [syntaxstring(x) for x in AP]
    rows = []
    for _ in 1:a["examples"]
        φ = cat in ("A", "C") ? random_formula(rng, AP, a["exheight"], a["exdepth"]; band=1) :
            cnf_formula(rng, AP, [minimum(ps["ratios"])], [1], [0.0])
        f1 = fromsole(φ)
        leaves = [p for (p, _, _, n) in nodes_with_depths(f1) if n.op == :atom]
        p = rand(rng, leaves)
        changed = replace_at(f1, p, n -> mutate_node(rng, n, letters))
        for (kind, f2) in (("equivalent", rewrite(rng, f1, a["rewrites"])),
                           ("small change", rewrite(rng, changed, a["rewrites"])),
                           ("negated", rewrite(rng, FNode(:not, changed), a["rewrites"])))
            push!(rows, (; kind, f1, f2))
        end
    end
    F1 = [tosole(r.f1) for r in rows]
    F2 = [tosole(r.f2) for r in rows]
    sims = Dict(sys => similarities(F1, F2, models[sys], AP) for sys in a["systems"])

    title = cat in ("A", "C") ? "random formulae of height $(a["exheight"]), modal depth at most $(a["exdepth"])" :
            "3-CNF with \$L/N = $(round(Int, minimum(ps["ratios"])))\$, modal depth 1, \$p = 0\$"
    nsys = length(a["systems"])
    println(io, "\\clearpage\\subsection*{Category $(cat): examples}")
    println(io, "\\addcontentsline{toc}{subsection}{Category $(cat): examples}")
    println(io, "\\noindent $(a["examples"]) random \$\\varphi_1\$ ($(title)), each with three \$\\varphi_2\$ built as in " *
                "Table~2 of the paper, by $(a["rewrites"]) random equivalence-preserving rewritings: \\emph{eq.}, the rewriting " *
                "alone; \\emph{ch.}, one letter changed (in \\textcolor{purple}{purple}), then rewritten; \\emph{neg.}, the " *
                "negation of the changed formula, rewritten. Columns: the cosine similarity through the base of each logic " *
                "(\$\\sigma = $(a["sigma"])\$, \$n = $(a["n"])\$).\\par\\smallskip")
    println(io, "{\\footnotesize\\setlength{\\tabcolsep}{3pt}\\renewcommand{\\arraystretch}{1.15}")
    println(io, "\\begin{longtable}{p{0.33\\linewidth}lp{0.36\\linewidth}" * repeat("r", nsys) * "}")
    println(io, "\\toprule \$\\varphi_1\$ & & \$\\varphi_2\$ & " * join(string.(a["systems"]), " & ") * " \\\\ \\midrule\\endhead")
    for (k, r) in enumerate(rows)
        first = (k - 1) % 3 == 0
        kindtex = r.kind == "equivalent" ? "eq." : r.kind == "small change" ? "ch." : "neg."
        println(io, (first ? "\$" * totex(r.f1) * "\$" : "") * " & \\emph{$(kindtex)} & \$" * totex(r.f2) * "\$ & " *
                    join([@sprintf("%.2f", sims[sys][k]) for sys in a["systems"]], " & ") * " \\\\")
        k % 3 == 0 && k < length(rows) && println(io, "\\midrule")
        println(csvio, join([cat, k, r.kind, "\"" * syntaxstring(F1[k]) * "\"", "\"" * syntaxstring(F2[k]) * "\"",
                             [sims[sys][k] for sys in a["systems"]]...], ","))
    end
    println(io, "\\bottomrule\\end{longtable}}")
    for kind in ("equivalent", "small change", "negated")
        sel = findall(r -> r.kind == kind, rows)
        println("$(cat) $(kind): mean similarity " *
                join(["$(sys) $(round(mean(sims[sys][sel]); digits=2))" for sys in a["systems"]], ", "))
    end
end

# -- perturbations -----------------------------------------------------------------

function perturbations(a, cat, models, ps, io, csvio)
    N = ps["letters"]
    AP = v2_alphabet(N)
    letters = [syntaxstring(x) for x in AP]
    family = Symbol(get(ps, "family", "cnf"))
    classes = family == :cnf ? Any[r for r in ps["ratios"]] : Any[c for c in parse_classes(ps["classes"])]
    println(io, "\\clearpage\\subsection*{Category $(cat): similarity after one perturbation}")
    println(io, "\\addcontentsline{toc}{subsection}{Category $(cat): perturbations}")
    if cat in ("A", "C")
        println(io, "\\noindent As Figure~6 of the paper: for $(a["perbin"]) test formulae \$\\varphi_1\$ of the class " *
                    "per bin, \$\\varphi_2\$ is \$\\varphi_1\$ with one node replaced (a letter by another letter, a unary " *
                    "connective by another unary, a binary by another binary). In bin \$i\$ the node is at depth \$2i-1\$ " *
                    "or \$2i\$ from the root: bin 1 changes the formula next to its root, the last bins next to its leaves. " *
                    "Box: quartiles of the cosine similarity; whiskers: 1.5 interquartile ranges; the line joins the means.\\par")
    else
        println(io, "\\noindent The 3-CNF version of Figure~6 of the paper: for $(a["perbin"]) test formulae \$\\varphi_1\$ " *
                    "of the class per level, \$\\varphi_2\$ is \$\\varphi_1\$ with one node replaced inside one clause (a " *
                    "letter, a negation, a box or diamond, or a disjunction), at modal depth \$k\$: \$k = 0\$ changes a " *
                    "top-level clause, \$k = 3\$ a clause under three modal operators (only formulae of modal depth at least " *
                    "\$k\$ can be changed there). Box: quartiles; whiskers: 1.5 interquartile ranges; line: means.\\par")
    end
    for c in classes
        label = class_label(c)
        rng = Xoshiro(a["rng"] + 7 + (c isa Tuple ? 100 * c[1] + c[2] : round(Int, 100 * c)))
        bins = cat in ("A", "C") ? collect(1:(c[1] ÷ 2)) : collect(0:maximum(ps["depths"]))
        F1, F2, B = [], [], Int[]
        for bi in bins
            made = 0
            tries = 0
            while made < a["perbin"] && tries < 50 * a["perbin"]
                tries += 1
                φ = test_formula(rng, AP, ps, c)
                f = fromsole(φ)
                cands = if cat in ("A", "C")
                    [p for (p, d, _, n) in nodes_with_depths(f) if d in (2bi - 1, 2bi) && mutable_node(n)]
                else
                    [p for (p, _, md, n) in nodes_with_depths(f) if md == bi && mutable_node(n) && n.op != :and]
                end
                isempty(cands) && continue
                p = rand(rng, cands)
                push!(F1, φ); push!(F2, tosole(replace_at(f, p, n -> mutate_node(rng, n, letters)))); push!(B, bi)
                made += 1
            end
        end
        sims = Dict(sys => similarities(F1, F2, models[sys], AP) for sys in a["systems"])
        for sys in a["systems"], k in eachindex(B)
            println(csvio, join([cat, label, sys, B[k], sims[sys][k]], ","))
        end
        panels = []
        for (j, sys) in enumerate(a["systems"])
            # numeric positions keep bin 10 after bin 9 (string labels sort as text)
            p = boxplot(B, sims[sys]; legend=false, outliers=true, markersize=1.5, fillalpha=0.5, color=:steelblue,
                        xticks=(bins, string.(bins)),
                        title=string(sys), ylims=(-0.02, 1.02), xlabel=cat in ("A", "C") ? "bin (depth 2i-1, 2i)" : "modal depth k",
                        ylabel=j == 1 ? "cosine similarity" : "", titlefontsize=11, guidefontsize=9, tickfontsize=8)
            means = [mean(sims[sys][B .== bi]) for bi in bins if any(==(bi), B)]
            plot!(p, [bi for bi in bins if any(==(bi), B)], means; color=:firebrick, linewidth=1.5, marker=:circle,
                  markersize=3)
            push!(panels, p)
        end
        figname = "sim_$(cat)_$(label).pdf"
        savefig(plot(panels...; layout=(2, 3), size=(1200, 620), left_margin=4Plots.mm, bottom_margin=4Plots.mm),
                joinpath(a["out"], "fig", figname))
        title = cat in ("A", "C") ? "\$H = $(c[1])\$, \$D = $(c[2])\$" : "\$L/N = $(round(Int, c))\$"
        println(io, "\\par\\medskip\\noindent\\textbf{$(title).}\\par\\noindent\\includegraphics[width=\\linewidth,height=0.4\\textheight,keepaspectratio]{\\GRID/fig/$(figname)}\\par")
        println("[$(timestamp())] $(cat), $(label): perturbation figure ($(length(B)) pairs)")
        flush(stdout)
    end
end

function sim_main()
    a = parse_sim_commandline()
    mkpath(joinpath(a["out"], "fig")); mkpath(joinpath(a["out"], "csv"))
    io = IOBuffer()
    println(io, "% generated by src/studies/similarity_probe.jl")
    println(io, "\\clearpage\\section{Similarity of formulae}")
    println(io, "\\IfFileExists{grid_similarity_intro.tex}{\\input{grid_similarity_intro}}{}")
    open(joinpath(a["out"], "csv", "similarity_examples.csv"), "w") do exio
        open(joinpath(a["out"], "csv", "similarity_perturbations.csv"), "w") do pio
            println(exio, "category,id,kind,phi1,phi2," * join(string.(a["systems"]), ","))
            println(pio, "category,class,system,bin,similarity")
            for cat in a["categories"]
                models, ps = load_bases(a, cat)
                examples(a, cat, models, ps, io, exio)
                perturbations(a, cat, models, ps, io, pio)
            end
        end
    end
    write(joinpath(a["out"], "similarity.tex"), String(take!(io)))
    println("saved $(joinpath(a["out"], "similarity.tex"))")
end

sim_main()
