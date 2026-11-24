# Probe P3: can local search find witnesses where Spartacus is slow?
#
# A minimal stochastic local search over small tree models, the modal
# analogue of WalkSAT, run on the formulae of a pipeline-v2 Spartacus sweep
# (regenerated from its seed) at the constraint levels in --ratios, skipping
# the formulae Spartacus proved unsatisfiable (a model search cannot settle
# them). The state is a tree model within the pool's envelope (depth <= 2 in
# K/T, <= 3 in K4/S4, at most --maxbranch children per node, at most
# --maxworlds worlds), closed for the system; the score is the number of
# clauses true at the root (bitset checker, clause by clause). A step draws
# --candidates random moves (flip a letter at a world, give a world a fresh
# valuation, add a child, delete a leaf), applies the best one, or with
# probability --noise a random one. The search starts from the model of the
# base (the --size models of the sigma --sigma base, as in the error tables)
# that satisfies the most clauses, restarts from the next best base models
# after --restart steps without improvement, then from random trees, and
# stops at a witness (confirmed by the full check) or after --budget seconds.
# For every formula it records whether a witness was found and when, against
# Spartacus's recorded time; the summary gives, per level, the share of
# satisfiable formulae settled, the time, and the total of a race (the
# minimum of the two for every formula, Spartacus alone for the unsatisfiable
# ones). Writes <out>_formulae.csv and <out>_summary.csv.
#
# julia --project=. -t auto src/studies/local_witness_search.jl --system K --run experiments/2026-11-11_22-15-31_v2 --out results/transition/K_localsearch

include(joinpath(@__DIR__, "transition_common.jl"))

function parse_ls_commandline()
    s = ArgParseSettings(; description="Local search for witnesses on the hard band of a v2 sweep")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--run"
        arg_type = String
        required = true
        "--ratios"
        arg_type = Float64
        nargs = '+'
        default = [16.0, 24.0, 32.0, 48.0]
        "--sigma"
        arg_type = Float64
        default = 0.8
        "--size"
        arg_type = Int
        default = 512
        "--oneworld"
        arg_type = Int
        default = 16
        "--budget"
        help = "Seconds of search per formula."
        arg_type = Float64
        default = 2.0
        "--candidates"
        arg_type = Int
        default = 8
        "--noise"
        arg_type = Float64
        default = 0.2
        "--restart"
        help = "Steps without improvement before a restart."
        arg_type = Int
        default = 2000
        "--starts"
        help = "How many of the best base models serve as starting points before random trees."
        arg_type = Int
        default = 20
        "--maxbranch"
        arg_type = Int
        default = 8
        "--maxworlds"
        arg_type = Int
        default = 64
        "--timeout"
        help = "The sweep's timeout (the time counted for its timed-out formulae)."
        arg_type = Float64
        default = 60.0
        "--searchrng"
        arg_type = Int
        default = 7
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

# A mutable tree model: `kids[w]` the children of w (tree edges), `succ` the
# closed successor masks, `atoms` the letter masks, `depth[w]` the tree depth.
mutable struct TreeState
    n::Int
    kids::Vector{UInt64}
    succ::Vector{UInt64}
    atoms::Vector{UInt64}
    depth::Vector{Int}
    parent::Vector{Int}
end

"""
The tree children of `u` in a closed bitset model: successors v of u (not u
itself, not reaching back to u) with no other world strictly between u and v.
"""
function tree_children(m::BitsetModel, u::Int)
    cs = Int[]
    for v in 1:m.n
        v == u && continue
        (m.succ[u] & bit(v)) == 0 && continue
        (m.succ[v] & bit(u)) != 0 && continue
        direct = true
        for x in 1:m.n
            (x == u || x == v) && continue
            if (m.succ[u] & bit(x)) != 0 && (m.succ[x] & bit(v)) != 0 &&
               (m.succ[v] & bit(x)) == 0 && (m.succ[x] & bit(u)) == 0
                direct = false
                break
            end
        end
        direct && push!(cs, v)
    end
    return cs
end

function TreeState(m::BitsetModel, system::Symbol)
    # recover the tree edges of a closed bitset model by breadth-first search
    n = m.n
    kids = zeros(UInt64, n)
    depth = fill(-1, n)
    parent = zeros(Int, n)
    depth[1] = 0
    queue = [1]
    k = 1
    while k <= length(queue)
        u = queue[k]; k += 1
        for v in tree_children(m, u)
            depth[v] >= 0 && continue
            depth[v] = depth[u] + 1
            parent[v] = u
            kids[u] |= bit(v)
            push!(queue, v)
        end
    end
    # worlds not reached (none, for pool trees) are dropped
    keep = [w for w in 1:n if depth[w] >= 0]
    s = TreeState(0, UInt64[], UInt64[], zeros(UInt64, length(m.atoms)), Int[], Int[])
    index = Dict(w => i for (i, w) in enumerate(keep))
    s.n = length(keep)
    s.kids = [reduce(|, (bit(index[v]) for v in keep if (kids[w] & bit(v)) != 0); init=UInt64(0)) for w in keep]
    s.depth = [depth[w] for w in keep]
    s.parent = [w == 1 ? 0 : index[parent[w]] for w in keep]
    for a in eachindex(m.atoms)
        s.atoms[a] = reduce(|, (bit(index[w]) for w in keep if (m.atoms[a] & bit(w)) != 0); init=UInt64(0))
    end
    s.succ = copy(s.kids)
    close_for_system!(s.succ, system)
    return s
end

Base.copy(s::TreeState) = TreeState(s.n, copy(s.kids), copy(s.succ), copy(s.atoms), copy(s.depth), copy(s.parent))
asmodel(s::TreeState) = BitsetModel(s.n, s.succ, s.atoms)

function reclose!(s::TreeState, system::Symbol)
    copyto!(s.succ, s.kids)
    close_for_system!(s.succ, system)
    return s
end

function setvaluation!(s::TreeState, w::Int, v::Int)
    for a in eachindex(s.atoms)
        if ((v >> (a - 1)) & 1) == 1
            s.atoms[a] |= bit(w)
        else
            s.atoms[a] &= ~bit(w)
        end
    end
end

function addchild!(s::TreeState, w::Int, v::Int, system::Symbol)
    s.n += 1
    c = s.n
    push!(s.kids, UInt64(0)); push!(s.succ, UInt64(0))
    push!(s.depth, s.depth[w] + 1); push!(s.parent, w)
    s.kids[w] |= bit(c)
    setvaluation!(s, c, v)
    return reclose!(s, system)
end

function deleteleaf!(s::TreeState, c::Int, system::Symbol)
    n = s.n
    p = s.parent[c]
    s.kids[p] &= ~bit(c)
    if c != n
        # move world n into slot c
        q = s.parent[n]
        s.kids[q] = (s.kids[q] & ~bit(n)) | bit(c)
        s.kids[c] = s.kids[n]
        for a in eachindex(s.atoms)
            s.atoms[a] = ((s.atoms[a] & bit(n)) != 0) ? (s.atoms[a] | bit(c)) : (s.atoms[a] & ~bit(c))
        end
        s.depth[c] = s.depth[n]
        s.parent[c] = q
        for w in 1:n
            s.parent[w] == n && (s.parent[w] = c)
        end
    end
    s.n -= 1
    pop!(s.kids); pop!(s.succ); pop!(s.depth); pop!(s.parent)
    for a in eachindex(s.atoms)
        s.atoms[a] &= ~bit(n)
    end
    return reclose!(s, system)
end

"Apply a random move to a copy of `s`; returns the new state or `nothing`."
function random_move(rng, s::TreeState, system::Symbol, N::Int, maxdepth::Int, maxbranch::Int, maxworlds::Int)
    t = copy(s)
    u = rand(rng)
    if u < 0.5
        w = rand(rng, 1:t.n)
        a = rand(rng, 1:N)
        t.atoms[a] ⊻= bit(w)
    elseif u < 0.65
        setvaluation!(t, rand(rng, 1:t.n), rand(rng, 0:((1 << N) - 1)))
    elseif u < 0.85
        t.n >= maxworlds && return nothing
        cands = [w for w in 1:t.n if t.depth[w] < maxdepth && count_ones(t.kids[w]) < maxbranch]
        isempty(cands) && return nothing
        addchild!(t, rand(rng, cands), rand(rng, 0:((1 << N) - 1)), system)
    else
        leaves = [w for w in 2:t.n if t.kids[w] == 0]
        isempty(leaves) && return nothing
        deleteleaf!(t, rand(rng, leaves), system)
    end
    return t
end

"""
Search a witness of the clause set `cs` for at most `budget` seconds.
Returns (found, seconds, steps, restarts, best score).
"""
function local_search(rng, cs::ClauseSet, full::BitsetFormula, starts::Vector{BitsetModel}, system, N, a)
    maxdepth = envelope_depth(system)
    t0 = time_ns()
    elapsed() = (time_ns() - t0) / 1e9
    L = length(cs)
    fullstack = Vector{UInt64}(undef, full.depth)
    steps = 0
    restarts = 0
    best = 0
    k = 0
    while elapsed() < a["budget"]
        k += 1
        s = k <= length(starts) ? TreeState(starts[k], system) :
            TreeState(tree_model(rng, N, system; depths=1:maxdepth, maxworlds=a["maxworlds"], maxbranch=a["maxbranch"]), system)
        score = nsat(cs, asmodel(s))
        stale = 0
        while elapsed() < a["budget"]
            best = max(best, score)
            if score == L && bitset_check(full, asmodel(s), fullstack)
                return true, elapsed(), steps, restarts, L
            end
            cands = TreeState[]
            scores = Int[]
            for _ in 1:a["candidates"]
                t = random_move(rng, s, system, N, maxdepth, a["maxbranch"], a["maxworlds"])
                isnothing(t) && continue
                push!(cands, t); push!(scores, nsat(cs, asmodel(t)))
            end
            isempty(cands) && break
            j = rand(rng) < a["noise"] ? rand(rng, eachindex(cands)) : argmax(scores)
            stale = scores[j] > score ? 0 : stale + 1
            s, score = cands[j], scores[j]
            steps += 1
            stale >= a["restart"] && break
        end
        restarts += 1
    end
    return false, elapsed(), steps, restarts, best
end

function ls_main()
    a = parse_ls_commandline()
    system = a["system"]
    run = a["run"]
    bp = load_base_and_pool(run, system, a["sigma"], a["size"], a["oneworld"])
    AP, B = bp.AP, bp.B
    N = length(AP)
    sweep = read_sweep_csv(joinpath(run, "spartacus", "$(system)_formulae.csv"))
    ss = sweep_settings(run, system)
    F = replay_sweep_formulae(AP, bp.ps; ratios=ss.ratios, samples=ss.samples, rng=ss.rng)
    jobs = [(r, i) for r in a["ratios"] for i in 1:ss.samples if sweep[(r, i)].answer !== false]
    println("[$(timestamp())] $(system): base $(length(B)) models, $(length(jobs)) formulae not known unsatisfiable, " *
            "budget $(a["budget"]) s each, $(nthreads()) threads")

    res = Vector{Any}(undef, length(jobs))
    done = Threads.Atomic{Int}(0)
    Threads.@threads :greedy for k in eachindex(jobs)
        r, i = jobs[k]
        φ = F[r][i]
        rng = Xoshiro(hash((a["searchrng"], r, i)))
        cs = ClauseSet(φ, AP)
        full = BitsetFormula(φ, AP)
        t0 = time_ns()
        scores = [nsat(cs, m) for m in B]
        order = sortperm(scores; rev=true)
        starts = B[order[1:min(a["starts"], length(B))]]
        tbase = (time_ns() - t0) / 1e9
        found, t, steps, restarts, best = local_search(rng, cs, full, starts, system, N, a)
        rec = sweep[(r, i)]
        res[k] = (; ratio=r, i, answer=rec.answer, spartacus=rec.spartacus, base_witness=rec.base_witness,
                  L=length(cs), bestbase=scores[order[1]], found, t=t + tbase, steps, restarts, best)
        c = Threads.atomic_add!(done, 1) + 1
        c % 50 == 0 && (println("[$(timestamp())]   $(c)/$(length(jobs))"); flush(stdout))
    end

    mkpath(dirname(a["out"]))
    ans(x) = isnothing(x) ? "timeout" : string(x)
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,ratio,i,answer,spartacus_s,base_witness,clauses,best_base_clauses,found,search_s,steps,restarts,best_clauses")
        for x in sort(res; by=y -> (y.ratio, y.i))
            println(io, join([system, x.ratio, x.i, ans(x.answer), x.spartacus, x.base_witness, x.L, x.bestbase,
                              x.found, x.t, x.steps, x.restarts, x.best], ","))
        end
    end
    med(v) = isempty(v) ? NaN : median(v)
    open(a["out"] * "_summary.csv", "w") do io
        println(io, "system,ratio,n,sat,timeouts,base_witnesses,found_sat,found_timeouts,search_median_s," *
                    "spartacus_median_s_on_found,steps_median,spartacus_total_s,race_total_s,speedup")
        @printf("\n%-5s %4s %4s %4s %5s | %-11s | %-22s | %-24s\n", "L/N", "n", "sat", "t/o", "base",
                "found s/t.o.", "median s: search/Spart.", "total s: Spart./race (x)")
        for r in a["ratios"]
            rows = filter(x -> x.ratio == r, res)
            sat = filter(x -> x.answer === true, rows)
            tos = filter(x -> isnothing(x.answer), rows)
            fs = filter(x -> x.found, sat)
            ft = count(x -> x.found, tos)
            # totals over the whole level: unsatisfiable formulae cost Spartacus's time in both
            unsat_t = sum(sweep[(r, i)].spartacus for i in 1:ss.samples if sweep[(r, i)].answer === false; init=0.0)
            spart = unsat_t + sum(isnothing(x.answer) ? a["timeout"] : x.spartacus for x in rows; init=0.0)
            race = unsat_t + sum(x.found ? min(x.t, isnothing(x.answer) ? a["timeout"] : x.spartacus) :
                                 (isnothing(x.answer) ? a["timeout"] : x.spartacus) for x in rows; init=0.0)
            vals = [system, r, ss.samples, length(sat), length(tos), count(x -> x.base_witness, rows),
                    length(fs), ft, med([x.t for x in fs]), med([x.spartacus for x in fs]),
                    med([x.steps for x in fs]), spart, race, spart / race]
            println(io, join(vals, ","))
            @printf("%-5.0f %4d %4d %4d %5d | %4d / %4d | %s / %s | %8.1f / %8.1f (%.2fx)\n", r, ss.samples,
                    length(sat), length(tos), vals[6], length(fs), ft, fmt_time(vals[9]), fmt_time(vals[10]),
                    spart, race, spart / race)
        end
    end
    println("[$(timestamp())] saved $(a["out"])_formulae.csv and _summary.csv")
    return nothing
end

# other probes include this file for its search functions: set LS_NO_MAIN before including
isdefined(Main, :LS_NO_MAIN) || ls_main()
