# Probe: repair the closest base model by local search (direction 1).
#
# On the grid's 3-CNF test pairs, the satisfiable φ1 that the base (sigma
# --sigma, --size models, one-world models first) cannot certify are its
# errors. For a sample of them, a local search starts from the base models
# that satisfy the most clauses of φ1 and edits the model, keeping the change
# that satisfies the most clauses: flip a letter at a world, give a world a new
# valuation, add or remove an edge, add a world (reached from an existing one).
# The model is closed for the logic after every change. With probability
# --noise a random candidate is taken instead of the best; after --restart
# steps without improvement the search restarts from the next start model.
# It stops at a witness (confirmed by the full bitset check) or after
# --budget seconds.
#
# The same is done on a sample of the pairs Spartacus timed out on and the
# base could not certify: a witness found there settles a question Spartacus
# left open.
#
# Reports, per class: the base's errors, the share of the sampled errors the
# search repairs within each of --budgets, the errors left (estimated on the
# whole class), and the race on the repaired formulae (Spartacus's own time
# against the scan of the base plus the search).
#
# julia --project=. -t auto src/studies/repair_probe.jl --run experiments/2026-11-17_21-06-00_grid --system K --out results/repair/K

include(joinpath(@__DIR__, "transition_common.jl"))

function parse_repair_commandline()
    s = ArgParseSettings(; description="Repair the closest base model by local search")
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
        default = [8.0, 12.0, 16.0]
        "--sigma"
        arg_type = Float64
        default = 0.8
        "--size"
        arg_type = Int
        default = 512
        "--oneworld"
        arg_type = Int
        default = 32
        "--sample"
        help = "Errors (and timed-out pairs) searched per class."
        arg_type = Int
        default = 300
        "--budgets"
        help = "Time budgets reported, in seconds; the search runs up to the largest."
        arg_type = Float64
        nargs = '+'
        default = [0.001, 0.01, 0.1, 1.0]
        "--starts"
        arg_type = Int
        default = 10
        "--strategy"
        help = "mgsat: blind edits anywhere, keep the best (Model GSAT); mwalksat: repair one violated clause at a time (Model WalkSAT); mmix: each step is a MWalkSAT step with probability --mixq, otherwise a MGSAT step."
        arg_type = String
        default = "mgsat"
        "--mixq"
        help = "mmix: probability that a step is focused (MWalkSAT) rather than blind (MGSAT)."
        arg_type = Float64
        default = 0.7
        "--startmode"
        help = "base: start from the base models that satisfy the most clauses; randompool: the same from a random set of as many models from the pool's generator (the grid's R); random: from --starts fresh random models, best first."
        arg_type = String
        default = "base"
        "--candidates"
        arg_type = Int
        default = 8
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
        arg_type = Int
        default = 10000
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

# -- a graph model under edit ------------------------------------------------------

"Raw (unclosed) successor masks and letter masks; the model is their closure."
mutable struct GraphState
    n::Int
    raw::Vector{UInt64}
    atoms::Vector{UInt64}
end
Base.copy(s::GraphState) = GraphState(s.n, copy(s.raw), copy(s.atoms))
function asmodel(s::GraphState, system)
    succ = copy(s.raw)
    close_for_system!(succ, system)
    return BitsetModel(s.n, succ, s.atoms)
end
GraphState(m::BitsetModel) = GraphState(m.n, copy(m.succ), copy(m.atoms))

function random_edit(rng, s::GraphState, N::Int, maxworlds::Int)
    t = copy(s)
    u = rand(rng)
    if u < 0.40
        t.atoms[rand(rng, 1:N)] ⊻= bit(rand(rng, 1:t.n))
    elseif u < 0.50
        w = rand(rng, 1:t.n); v = rand(rng, 0:((1 << N) - 1))
        for a in 1:N
            t.atoms[a] = ((v >> (a - 1)) & 1) == 1 ? (t.atoms[a] | bit(w)) : (t.atoms[a] & ~bit(w))
        end
    elseif u < 0.70
        t.raw[rand(rng, 1:t.n)] |= bit(rand(rng, 1:t.n))
    elseif u < 0.85
        ws = [w for w in 1:t.n if t.raw[w] != 0]
        isempty(ws) && return nothing
        w = rand(rng, ws)
        vs = [v for v in 1:t.n if (t.raw[w] & bit(v)) != 0]
        t.raw[w] &= ~bit(rand(rng, vs))
    else
        t.n >= maxworlds && return nothing
        t.n += 1
        push!(t.raw, UInt64(0))
        t.raw[rand(rng, 1:(t.n - 1))] |= bit(t.n)
        v = rand(rng, 0:((1 << N) - 1))
        for a in 1:N
            ((v >> (a - 1)) & 1) == 1 && (t.atoms[a] |= bit(t.n))
        end
    end
    return t
end

"Search a witness for at most `budget` seconds: (found, seconds)."
function repair_search(rng, cs::ClauseSet, full::BitsetFormula, starts, system, N, a, budget)
    t0 = time_ns()
    elapsed() = (time_ns() - t0) / 1e9
    L = length(cs)
    stack = Vector{UInt64}(undef, full.depth)
    k = 0
    while elapsed() < budget
        k += 1
        s = GraphState(starts[mod1(k, length(starts))])
        score = nsat(cs, asmodel(s, system))
        stale = 0
        while elapsed() < budget
            if score == L && bitset_check(full, asmodel(s, system), stack)
                return true, elapsed()
            end
            best_t, best_score = nothing, -1
            cands = []
            for _ in 1:a["candidates"]
                t = random_edit(rng, s, N, a["maxworlds"])
                isnothing(t) && continue
                sc = nsat(cs, asmodel(t, system))
                push!(cands, (t, sc))
                sc > best_score && (best_t = t; best_score = sc)
            end
            isempty(cands) && break
            t, sc = rand(rng) < a["noise"] ? rand(rng, cands) : (best_t, best_score)
            stale = sc > score ? 0 : stale + 1
            s, score = t, sc
            stale >= a["restart"] && break
        end
    end
    return false, elapsed()
end

# -- MWalkSAT: repair one violated clause at a time ----------------------------------

"A literal of a modal 3-CNF: p, ¬p, □C, ¬□C (C a clause, as a vector of literals)."
struct ModalLit
    kind::Symbol            # :pos :neg :box :negbox
    letter::Int
    sub::Vector{ModalLit}
end

function parse_literal(ψ, letter_of)
    ψ isa Atom && return ModalLit(:pos, letter_of[ψ], ModalLit[])
    tok = token(ψ)
    c = first(children(ψ))
    if tok == NEGATION
        c isa Atom && return ModalLit(:neg, letter_of[c], ModalLit[])
        token(c) == BOX && return ModalLit(:negbox, 0, parse_clause(first(children(c)), letter_of))
    elseif tok == BOX
        return ModalLit(:box, 0, parse_clause(c, letter_of))
    end
    error("not a modal 3-CNF literal: $(syntaxstring(ψ))")
end
parse_clause(C, letter_of) = [parse_literal(l, letter_of) for l in disjuncts(C)]

"Worlds of `m` where the literal (clause) holds, as a mask."
function lit_worlds(l::ModalLit, m::BitsetModel)
    full = m.n == 64 ? typemax(UInt64) : (UInt64(1) << m.n) - 1
    l.kind == :pos && return m.atoms[l.letter]
    l.kind == :neg && return ~m.atoms[l.letter] & full
    x = clause_worlds(l.sub, m)
    r = UInt64(0)
    for w in 1:m.n
        (m.succ[w] & ~x & full) == 0 && (r |= bit(w))
    end
    return l.kind == :box ? r : (~r & full)
end
clause_worlds(C::Vector{ModalLit}, m::BitsetModel) = reduce(|, (lit_worlds(l, m) for l in C); init=UInt64(0))

function setletter!(s::GraphState, a::Int, w::Int, value::Bool)
    s.atoms[a] = value ? (s.atoms[a] | bit(w)) : (s.atoms[a] & ~bit(w))
end

"Edit `s` so that the literal holds at world w (randomised, may fail; the caller scores the result)."
function make_true!(rng, s::GraphState, l::ModalLit, w::Int, system, N, maxworlds)
    if l.kind == :pos
        setletter!(s, l.letter, w, true)
    elseif l.kind == :neg
        setletter!(s, l.letter, w, false)
    elseif l.kind == :box
        m = asmodel(s, system)
        x = clause_worlds(l.sub, m)
        for v in 1:m.n
            ((m.succ[w] & bit(v)) != 0 && (x & bit(v)) == 0) || continue
            if (s.raw[w] & bit(v)) != 0 && v != w && rand(rng) < 0.5
                s.raw[w] &= ~bit(v)
            else
                make_true!(rng, s, rand(rng, l.sub), v, system, N, maxworlds)
            end
        end
    else # :negbox, a successor where every literal of the clause is false
        m = asmodel(s, system)
        succs = [v for v in 1:m.n if (m.succ[w] & bit(v)) != 0]
        if (isempty(succs) || rand(rng) < 0.5) && s.n < maxworlds
            s.n += 1
            push!(s.raw, UInt64(0))
            s.raw[w] |= bit(s.n)
            for a in 1:N
                setletter!(s, a, s.n, rand(rng, Bool))
            end
            v = s.n
        elseif isempty(succs)
            return s
        else
            v = rand(rng, succs)
        end
        for lit in l.sub
            make_false!(rng, s, lit, v, system, N, maxworlds)
        end
    end
    return s
end

function make_false!(rng, s::GraphState, l::ModalLit, w::Int, system, N, maxworlds)
    l.kind == :pos && return setletter!(s, l.letter, w, false)
    l.kind == :neg && return setletter!(s, l.letter, w, true)
    dual = ModalLit(l.kind == :box ? :negbox : :box, 0, l.sub)
    return make_true!(rng, s, dual, w, system, N, maxworlds)
end

"MWalkSAT: pick a violated clause, try to make each of its literals true at the root, keep the best."
function walk_search(rng, cs::ClauseSet, lits::Vector{Vector{ModalLit}}, full::BitsetFormula, starts, system, N, a, budget)
    t0 = time_ns()
    elapsed() = (time_ns() - t0) / 1e9
    L = length(cs)
    stack = Vector{UInt64}(undef, full.depth)
    k = 0
    while elapsed() < budget
        k += 1
        s = GraphState(starts[mod1(k, length(starts))])
        m = asmodel(s, system)
        score = nsat(cs, m)
        stale = 0
        while elapsed() < budget
            if score == L && bitset_check(full, m, stack)
                return true, elapsed()
            end
            viol = unsat_clauses(cs, m)
            isempty(viol) && break
            c = rand(rng, viol)
            cands = []
            for lit in lits[c], _ in 1:2
                t = make_true!(rng, copy(s), lit, 1, system, N, a["maxworlds"])
                tm = asmodel(t, system)
                push!(cands, (t, tm, nsat(cs, tm)))
            end
            if rand(rng) < a["noise"]
                t, tm, sc = rand(rng, cands)
            else
                bestsc = maximum(x[3] for x in cands)
                t, tm, sc = rand(rng, [x for x in cands if x[3] == bestsc])
            end
            stale = sc > score ? 0 : stale + 1
            s, m, score = t, tm, sc
            stale >= a["restart"] && break
        end
    end
    return false, elapsed()
end

"MMix: each step focused (MWalkSAT) with probability mixq, otherwise blind (MGSAT)."
function mix_search(rng, cs::ClauseSet, lits::Vector{Vector{ModalLit}}, full::BitsetFormula, starts, system, N, a, budget)
    t0 = time_ns()
    elapsed() = (time_ns() - t0) / 1e9
    L = length(cs)
    stack = Vector{UInt64}(undef, full.depth)
    k = 0
    while elapsed() < budget
        k += 1
        s = GraphState(starts[mod1(k, length(starts))])
        m = asmodel(s, system)
        score = nsat(cs, m)
        stale = 0
        while elapsed() < budget
            if score == L && bitset_check(full, m, stack)
                return true, elapsed()
            end
            cands = []
            if rand(rng) < a["mixq"]
                viol = unsat_clauses(cs, m)
                isempty(viol) && break
                for lit in lits[rand(rng, viol)], _ in 1:2
                    t = make_true!(rng, copy(s), lit, 1, system, N, a["maxworlds"])
                    tm = asmodel(t, system)
                    push!(cands, (t, tm, nsat(cs, tm)))
                end
            else
                for _ in 1:a["candidates"]
                    t = random_edit(rng, s, N, a["maxworlds"])
                    isnothing(t) && continue
                    tm = asmodel(t, system)
                    push!(cands, (t, tm, nsat(cs, tm)))
                end
            end
            isempty(cands) && break
            if rand(rng) < a["noise"]
                t, tm, sc = rand(rng, cands)
            else
                bestsc = maximum(x[3] for x in cands)
                t, tm, sc = rand(rng, [x for x in cands if x[3] == bestsc])
            end
            stale = sc > score ? 0 : stale + 1
            s, m, score = t, tm, sc
            stale >= a["restart"] && break
        end
    end
    return false, elapsed()
end

"""
Satisfiability of the formulae `F` by Spartacus (its own clock, timeouts as
`nothing`), in the shape of the timed ground truth (`sat`, `internal[1, i]`),
checkpointed at `path`.
"""
function cached_sat_ground_truth(path, F, system; timeout=60)
    if isfile(path)
        c = deserialize(path)
        c["n"] == length(F) && c["system"] == system && return c["gt"]
        error("$(path) was computed for other formulae; move it away to recompute")
    end
    n = length(F)
    sat = Vector{Union{Nothing,Bool}}(undef, n)
    internal = zeros(1, n)
    done = Threads.Atomic{Int}(0)
    Threads.@threads :greedy for i in 1:n
        r = spartacus_stats(F[i]; system, timeout)
        sat[i] = r.answer
        internal[1, i] = isnothing(r.answer) ? Float64(timeout) : r.internal
        c = Threads.atomic_add!(done, 1) + 1
        c % max(1, n ÷ 10) == 0 && (println("  Spartacus: $(c)/$(n) formulae"); flush(stdout))
    end
    gt = (; sat, internal)
    mkpath(dirname(path))
    serialize(path * ".partial", Dict("system" => system, "n" => n, "gt" => gt))
    mv(path * ".partial", path; force=true)
    return gt
end

function repair_main()
    a = parse_repair_commandline()
    system = a["system"]
    dir = joinpath(a["run"], "B", "bases")
    b = deserialize(joinpath(dir, "base_$(system)_sigma_$(a["sigma"]).jls"))
    pool = deserialize(b["pool"])
    ps = pool["settings"]
    N = ps["letters"]
    AP = v2_alphabet(N)
    cachefile = joinpath(dir, "selection_$(system)_sigma_$(a["sigma"])_n_$(a["size"])_k_$(a["oneworld"]).jls")
    idx = if isfile(cachefile)
        deserialize(cachefile)
    else
        sel = v2_selection(pool["A"], b["rows"], b["cols"], pool["M"], b["simmeasure"], a["size"], a["oneworld"])
        x = v2_models_at(sel, a["size"]); serialize(cachefile, x); x
    end
    base = pool["M"][idx]
    pool = nothing; GC.gc()
    println("[$(timestamp())] $(system): base of $(length(base)) models"); flush(stdout)
    # randompool: the grid's first random set R of the same size, from the pool's generator
    randpool = BitsetModel[]
    if a["startmode"] == "randompool"
        rr = Xoshiro(a["rng"] + 1000)
        randpool = [pool_model(rr, N, system, ps) for _ in 1:length(base)]
    end
    budgets = sort(a["budgets"])
    letter_of = Dict(p => i for (i, p) in enumerate(AP))
    mkpath(dirname(a["out"]))
    summary = []
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,class,kind,id,found,seconds,spartacus,base_scan")
        for r in a["ratios"]
            label = class_label(r)
            rng = Xoshiro(a["rng"] + round(Int, 100 * r))
            pairs = [(test_formula(rng, AP, ps, r), test_formula(rng, AP, ps, r)) for _ in 1:a["nformulae"]]
            tag = "depths_$(join(ps["depths"], "-"))_pprops_$(join(ps["pprops"], "-"))"
            gtpath = joinpath(a["gtcachedir"], "gtt_v2_system_$(system)_N_$(N)_$(label)_$(tag)_" *
                                               "n_$(a["nformulae"])_t_$(a["timeout"])_rng_$(a["rng"]).jls")
            # the grid's ground truth when it exists (L/N 2..16); for new levels only the
            # satisfiability of φ1 is needed, so only that is asked of Spartacus
            gt = isfile(gtpath) ? cached_ground_truth_timed(gtpath, pairs, system; timeout=a["timeout"]) :
                 cached_sat_ground_truth(replace(gtpath, "gtt_v2_" => "gts_v2_"), [p[1] for p in pairs], system;
                                         timeout=a["timeout"])
            F1 = [p[1] for p in pairs]
            T, tcheck = check_matrix_timed(F1, base, AP)
            covered = vec(any(T; dims=2))
            errors = findall(i -> gt.sat[i] === true && !covered[i], eachindex(F1))
            opened = findall(i -> isnothing(gt.sat[i]) && !covered[i], eachindex(F1))
            srng = Xoshiro(17 + round(Int, r))
            nscan = a["startmode"] in ("base", "randompool") ? length(base) : a["starts"]
            for (kind, set) in (("error", errors), ("timeout", opened))
                isempty(set) && continue
                chosen = length(set) <= a["sample"] ? set : sort(shuffle(srng, set)[1:a["sample"]])
                found = fill(false, length(chosen)); secs = zeros(length(chosen))  # Vector{Bool}: a BitVector is not safe to write from threads
                Threads.@threads :dynamic for k in eachindex(chosen)
                    i = chosen[k]
                    cs = ClauseSet(F1[i], AP)
                    cands = a["startmode"] == "base" ? base : a["startmode"] == "randompool" ? randpool :
                            [pool_model(Xoshiro(500_000 + i), N, system, ps) for _ in 1:a["starts"]]
                    order = sortperm([nsat(cs, m) for m in cands]; rev=true)
                    starts = cands[order[1:min(a["starts"], length(order))]]
                    f, t = a["strategy"] == "mmix" ?
                           mix_search(Xoshiro(1000 + i), cs, [parse_clause(C, letter_of) for C in cnf_clauses(F1[i])],
                                      BitsetFormula(F1[i], AP), starts, system, N, a, maximum(budgets)) :
                           a["strategy"] == "mwalksat" ?
                           walk_search(Xoshiro(1000 + i), cs, [parse_clause(C, letter_of) for C in cnf_clauses(F1[i])],
                                       BitsetFormula(F1[i], AP), starts, system, N, a, maximum(budgets)) :
                           repair_search(Xoshiro(1000 + i), cs, BitsetFormula(F1[i], AP), starts, system, N, a,
                                         maximum(budgets))
                    found[k] = f; secs[k] = t
                end
                for (k, i) in enumerate(chosen)
                    sp = isnothing(gt.sat[i]) ? Float64(a["timeout"]) : max(gt.internal[1, i], 0.0005)
                    println(io, join([system, label, kind, i, found[k], secs[k], sp, nscan * tcheck[i]], ","))
                end
                for β in budgets
                    ok = [found[k] && secs[k] <= β for k in eachindex(chosen)]
                    share = count(ok) / length(chosen)
                    # race on the sampled formulae: Spartacus alone against min(Spartacus, base scan + search)
                    sp_tot = 0.0; race_tot = 0.0
                    for (k, i) in enumerate(chosen)
                        sp = isnothing(gt.sat[i]) ? Float64(a["timeout"]) : max(gt.internal[1, i], 0.0005)
                        scan = nscan * tcheck[i]
                        sp_tot += sp
                        race_tot += ok[k] ? min(sp, scan + secs[k]) : sp
                    end
                    push!(summary, (; system, class=label, kind, strategy=a["strategy"], startmode=a["startmode"], budget=β, total=length(set), sampled=length(chosen),
                                    repaired_share=share, left_estimate=round(Int, length(set) * (1 - share)),
                                    satisfiable=count(==(true), gt.sat), speedup=sp_tot / race_tot))
                end
                @printf("[%s] %s %s %s: %d of the class, %d searched; repaired within %s s: %s\n", timestamp(), system,
                        label, kind, length(set), length(chosen), join(budgets, "/"),
                        join([@sprintf("%.0f%%", 100 * s.repaired_share) for s in summary[(end - length(budgets) + 1):end]], " / "))
                flush(stdout)
            end
        end
    end
    open(a["out"] * "_summary.csv", "w") do io
        println(io, join(string.(keys(first(summary))), ","))
        for s in summary
            println(io, join(values(s), ","))
        end
    end
    println("saved $(a["out"])_formulae.csv and $(a["out"])_summary.csv")
end

# other probes include this file for its search functions: set REPAIR_NO_MAIN before including
isdefined(Main, :REPAIR_NO_MAIN) || repair_main()
