# Probe: are separated models better starting points for MWalkSAT than random ones?
#
# A fair version of the start comparison of repair_probe.jl. There, only the
# base's errors were searched, so the random sets were compared on formulae the
# base had already failed on, while some of them were solved by a random model
# outright. Here every start set gets the same formulae: a sample of all the
# satisfiable φ1 of the grid's 3-CNF test pairs (kind "sat"), and of the φ1
# Spartacus timed out on (kind "timeout"). For each formula and each set:
#   - if a model of the set satisfies φ1, it is solved at once (budget 0);
#   - otherwise MWalkSAT starts from the --starts models of the set that satisfy
#     the most clauses, with the same random seed for every set, up to the
#     largest budget.
#
# Start sets, all of --size models:
#   genbase  the grid's category B base (generic models, separated on 3-CNF);
#   genrand  --reps random sets from the same generator as genbase's pool;
#   witbase  the grid's category C base (Spartacus witnesses of satisfiable
#            3-CNF, separated on category A's formulae), or --witbase;
#   witrand  --reps random sets of distinct models from the same witness store.
# Each base is compared with the random sets of its own pool: the share solved
# within each budget, and the exact McNemar test on the same formulae.
#
# Writes <out>_formulae.csv (one row per formula and set), <out>_shares.csv (one
# row per set, budget) and <out>_compare.csv (base against its random sets).
#
# julia --project=. -t 24 src/studies/start_compare.jl --run experiments/2026-11-17_21-06-00_grid --system K --out results/start_compare/K

const REPAIR_NO_MAIN = true
include(joinpath(@__DIR__, "repair_probe.jl"))

function parse_start_commandline()
    s = ArgParseSettings(; description="Separated against random start sets for MWalkSAT")
    @add_arg_table s begin
        "--run"
        arg_type = String
        required = true
        "--system"
        arg_type = Symbol
        required = true
        "--ratios"
        arg_type = Float64
        nargs = '+'
        default = [8.0, 12.0, 16.0, 20.0, 24.0]
        "--sets"
        help = "Start sets to compare, among genbase genrand witbase witrand."
        nargs = '+'
        default = ["genbase", "genrand", "witbase", "witrand"]
        "--witbase"
        help = "Base of witnesses (default: <run>/C/bases/base_<system>_sigma_<sigma>.jls)."
        arg_type = String
        default = ""
        "--sigma"
        arg_type = Float64
        default = 0.8
        "--size"
        arg_type = Int
        default = 512
        "--oneworld"
        arg_type = Int
        default = 32
        "--reps"
        help = "Random sets per pool."
        arg_type = Int
        default = 5
        "--sample"
        help = "Formulae searched per class and kind, the same for every set."
        arg_type = Int
        default = 500
        "--budgets"
        arg_type = Float64
        nargs = '+'
        default = [0.001, 0.01, 0.1, 1.0]
        "--starts"
        arg_type = Int
        default = 10
        "--noise"
        arg_type = Float64
        default = 0.2
        "--restart"
        arg_type = Int
        default = 300
        "--maxworlds"
        arg_type = Int
        default = 64
        "--nformulae"
        help = "Test pairs per class at the grid's levels (its ground truth is reused)."
        arg_type = Int
        default = 10000
        "--nformulae-high"
        help = "Test pairs per class at the other levels (the ground truth of repair_probe.jl, L/N 20-28)."
        arg_type = Int
        default = 2000
        "--gridratios"
        arg_type = Float64
        nargs = '+'
        default = [2.0, 4.0, 8.0, 12.0, 16.0]
        "--timeout"
        arg_type = Int
        default = 60
        "--gtcachedir"
        arg_type = String
        default = joinpath("data", "ground_truth_grid")
        "--rng"
        arg_type = Int
        default = 3029
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

"The first `size` models of a base (one-world models first, then farthest-first), and its pool's settings."
function base_models(basefile, system, sigma, size, oneworld)
    b = deserialize(basefile)
    pool = deserialize(b["pool"])
    ps = pool["settings"]
    cachefile = joinpath(dirname(basefile), "selection_$(system)_sigma_$(sigma)_n_$(size)_k_$(oneworld).jls")
    idx = if isfile(cachefile)
        deserialize(cachefile)
    else
        sel = v2_selection(pool["A"], b["rows"], b["cols"], pool["M"], b["simmeasure"], size, oneworld)
        x = v2_models_at(sel, size); serialize(cachefile, x); x
    end
    return pool["M"][idx], ps
end

function start_main()
    a = parse_start_commandline()
    system, size, reps = a["system"], a["size"], a["reps"]
    # the formulae and the generic pool come from category B
    genbase, psB = base_models(joinpath(a["run"], "B", "bases", "base_$(system)_sigma_$(a["sigma"]).jls"),
                               system, a["sigma"], size, a["oneworld"])
    N = psB["letters"]
    AP = v2_alphabet(N)
    letter_of = Dict(p => i for (i, p) in enumerate(AP))
    sets = Tuple{String,Int,Vector{BitsetModel}}[]
    "genbase" in a["sets"] && push!(sets, ("genbase", 0, genbase))
    if "genrand" in a["sets"]
        for r in 1:reps
            rr = Xoshiro(a["rng"] + 2000 + r)
            push!(sets, ("genrand", r, [pool_model(rr, N, system, psB) for _ in 1:size]))
        end
    end
    if "witbase" in a["sets"] || "witrand" in a["sets"]
        wfile = isempty(a["witbase"]) ? joinpath(a["run"], "C", "bases", "base_$(system)_sigma_$(a["sigma"]).jls") :
                a["witbase"]
        witbase, psC = base_models(wfile, system, a["sigma"], size, a["oneworld"])
        "witbase" in a["sets"] && push!(sets, ("witbase", 0, witbase))
        if "witrand" in a["sets"]
            store = witness_store(psC["witnessfile"], system)
            for r in 1:reps
                idx = randperm(Xoshiro(a["rng"] + 3000 + r), length(store))[1:size]
                push!(sets, ("witrand", r, store[idx]))
            end
        end
    end
    for (name, r, M) in sets
        println("[$(timestamp())] $(system): set $(name)$(r == 0 ? "" : " $(r)") of $(length(M)) models")
    end
    flush(stdout)
    budgets = sort(a["budgets"])
    mkpath(dirname(a["out"]))
    shares = []
    compare = []
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,class,kind,id,set,rep,direct,found,seconds")
        for ρ in a["ratios"]
            label = class_label(ρ)
            nf = ρ in a["gridratios"] ? a["nformulae"] : a["nformulae-high"]
            rng = Xoshiro(a["rng"] + round(Int, 100 * ρ))
            pairs = [(test_formula(rng, AP, psB, ρ), test_formula(rng, AP, psB, ρ)) for _ in 1:nf]
            tag = "depths_$(join(psB["depths"], "-"))_pprops_$(join(psB["pprops"], "-"))"
            gtpath = joinpath(a["gtcachedir"], "gtt_v2_system_$(system)_N_$(N)_$(label)_$(tag)_" *
                                               "n_$(nf)_t_$(a["timeout"])_rng_$(a["rng"]).jls")
            gt = isfile(gtpath) ? cached_ground_truth_timed(gtpath, pairs, system; timeout=a["timeout"]) :
                 cached_sat_ground_truth(replace(gtpath, "gtt_v2_" => "gts_v2_"), [p[1] for p in pairs], system;
                                         timeout=a["timeout"])
            F1 = [p[1] for p in pairs]
            srng = Xoshiro(29 + round(Int, ρ))
            for (kind, pick) in (("sat", x -> x === true), ("timeout", isnothing))
                pool_ids = findall(i -> pick(gt.sat[i]), eachindex(F1))
                isempty(pool_ids) && continue
                chosen = length(pool_ids) <= a["sample"] ? pool_ids : sort(shuffle(srng, pool_ids)[1:a["sample"]])
                F = F1[chosen]
                # compile the search before anything is timed (otherwise the first set pays for it)
                warm = ClauseSet(F[1], AP)
                walk_search(Xoshiro(1), warm, [parse_clause(C, letter_of) for C in cnf_clauses(F[1])],
                            BitsetFormula(F[1], AP), sets[1][3][1:min(a["starts"], end)], system, N, a, 0.05)
                # solved[set][k] = seconds to a witness (0 = a model of the set already is one), Inf = not found
                solved = Dict{Tuple{String,Int},Vector{Float64}}()
                for (name, r, M) in sets
                    T = check_matrix(F, M, AP)
                    secs = fill(Inf, length(chosen)); direct = fill(false, length(chosen))  # Vector{Bool}: a BitVector is not safe to write from threads
                    Threads.@threads :dynamic for k in eachindex(chosen)
                        if any(view(T, k, :))
                            direct[k] = true; secs[k] = 0.0
                            continue
                        end
                        i = chosen[k]
                        cs = ClauseSet(F[k], AP)
                        order = sortperm([nsat(cs, m) for m in M]; rev=true)
                        starts = M[order[1:min(a["starts"], length(order))]]
                        f, t = walk_search(Xoshiro(1000 + i), cs, [parse_clause(C, letter_of) for C in cnf_clauses(F[k])],
                                           BitsetFormula(F[k], AP), starts, system, N, a, maximum(budgets))
                        f && (secs[k] = t)
                    end
                    for k in eachindex(chosen)
                        println(io, join([system, label, kind, chosen[k], name, r, direct[k], isfinite(secs[k]), secs[k]], ","))
                    end
                    solved[(name, r)] = secs
                    for β in vcat(0.0, budgets)
                        push!(shares, (; system, class=label, kind, set=name, rep=r, budget=β,
                                       solved=count(<=(β), secs), total=length(chosen)))
                    end
                    @printf("[%s] %s %s %s %s%s: %d formulae, solved at once %.0f%%, within %s s: %s\n", timestamp(), system,
                            label, kind, name, r == 0 ? "" : " $(r)", length(chosen), 100 * count(direct) / length(chosen),
                            join(budgets, "/"), join([@sprintf("%.0f%%", 100 * count(<=(β), secs) / length(chosen)) for β in budgets], " / "))
                    flush(stdout)
                end
                # each base against the random sets of its own pool, on the same formulae
                for (bname, rname) in (("genbase", "genrand"), ("witbase", "witrand"))
                    haskey(solved, (bname, 0)) || continue
                    rkeys = [k for k in keys(solved) if k[1] == rname]
                    isempty(rkeys) && continue
                    for β in vcat(0.0, budgets)
                        fail_b = solved[(bname, 0)] .> β
                        fails_r = [solved[k] .> β for k in sort(rkeys)]
                        sb = 1 - count(fail_b) / length(chosen)
                        sr = [1 - count(f) / length(chosen) for f in fails_r]
                        ps_ = [mcnemar_exact(fail_b, f) for f in fails_r]
                        verdict = sb > maximum(sr) && maximum(ps_) < 0.05 ? "base strongly better" :
                                  sb < minimum(sr) && maximum(ps_) < 0.05 ? "random strongly better" :
                                  sb > mean(sr) ? "base better" : sb < mean(sr) ? "random better" : "equal"
                        push!(compare, (; system, class=label, kind, pool=bname == "genbase" ? "generic" : "witnesses",
                                        budget=β, total=length(chosen), base_share=sb, random_mean=mean(sr),
                                        random_min=minimum(sr), random_max=maximum(sr), pvalue_max=maximum(ps_), verdict))
                    end
                end
            end
        end
    end
    for (file, rows) in (("_shares.csv", shares), ("_compare.csv", compare))
        isempty(rows) && continue
        open(a["out"] * file, "w") do io
            println(io, join(string.(keys(first(rows))), ","))
            foreach(s -> println(io, join(values(s), ",")), rows)
        end
    end
    println("saved $(a["out"])_formulae.csv, _shares.csv and _compare.csv")
end

start_main()
