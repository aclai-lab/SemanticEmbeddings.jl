# Probe: a pool made of real witnesses (direction 2).
#
# The grid's pools are random graphs and cluster trees; on 3-CNF many
# satisfiable formulae have no witness among them. Here the candidate models
# are the models Spartacus itself builds: for --ntrain fresh 3-CNF formulae per
# level (a seed different from the test pairs), Spartacus is asked for a model
# (--showModel, timeout --sptimeout); each model it returns is reduced to its
# bisimulation quotient and closed for the logic (`spartacus_bitset_model`),
# kept when it has at most 64 worlds and the bitset checker confirms it
# satisfies its formula. Call this set W.
#
# On the grid's test pairs of every level, the satisfiable φ1 certified by:
#   base      the grid's base (sigma --sigma, --size models, one-world first);
#   random    --size models from the grid's generator;
#   W_all     every model of W (the ceiling of a base drawn from W);
#   W_random  --size models of W drawn uniformly;
#   W_cover   --size models of W chosen by greedy maximum coverage of the
#             training formulae (each step adds the model satisfying the most
#             training formulae not yet covered).
#
# julia --project=. -t auto src/studies/witness_pool_probe.jl --run experiments/2026-11-17_21-06-00_grid --system K --out results/witness_pool/K

include(joinpath(@__DIR__, "transition_common.jl"))

function parse_wp_commandline()
    s = ArgParseSettings(; description="A pool of witnesses built by Spartacus")
    @add_arg_table s begin
        "--run"
        arg_type = String
        required = true
        "--system"
        arg_type = Symbol
        required = true
        "--ntrain"
        help = "Training formulae per level."
        arg_type = Int
        default = 1000
        "--sptimeout"
        arg_type = Int
        default = 10
        "--sigma"
        arg_type = Float64
        default = 0.8
        "--size"
        arg_type = Int
        default = 512
        "--oneworld"
        arg_type = Int
        default = 32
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

function count_and(u::BitVector, v::BitVector)
    c = 0
    @inbounds for k in eachindex(u.chunks)
        c += count_ones(u.chunks[k] & v.chunks[k])
    end
    return c
end

"Greedy maximum coverage: `cols[j]` the items model j covers; n models."
function greedy_cover(cols::Vector{BitVector}, n::Int)
    uncovered = trues(length(cols[1]))
    taken = falses(length(cols))
    chosen = Int[]
    gain = zeros(Int, length(cols))
    while length(chosen) < min(n, length(cols))
        Threads.@threads for j in eachindex(cols)
            gain[j] = taken[j] ? -1 : count_and(uncovered, cols[j])
        end
        best = argmax(gain)
        gain[best] <= 0 && break
        push!(chosen, best); taken[best] = true
        uncovered .&= .!cols[best]
    end
    rest = sort(findall(!, taken); by=j -> -count(cols[j]))
    append!(chosen, rest[1:max(0, min(n, length(cols)) - length(chosen))])
    return chosen
end

function wp_main()
    a = parse_wp_commandline()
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
    rr = Xoshiro(a["rng"] + 1000)
    randomset = [pool_model(rr, N, system, ps) for _ in 1:a["size"]]

    # training formulae and Spartacus's witnesses
    ratios = ps["ratios"]
    trng = Xoshiro(a["rng"] + 555)
    train = [(r, test_formula(trng, AP, ps, r)) for r in ratios for _ in 1:a["ntrain"]]
    W = Vector{Union{Nothing,BitsetModel}}(nothing, length(train))
    status = fill(:none, length(train))
    t = @elapsed Threads.@threads :dynamic for k in eachindex(train)
        φ = train[k][2]
        st = try
            spartacus_stats(φ; system, timeout=a["sptimeout"], showmodel=true)
        catch
            nothing
        end
        if isnothing(st) || st.answer === nothing
            status[k] = :timeout
        elseif st.answer === false
            status[k] = :unsat
        elseif isnothing(st.model)
            status[k] = :nomodel
        else
            m = spartacus_bitset_model(st.model, AP, system).model
            if isnothing(m)
                status[k] = :toolarge
            elseif bitset_check(BitsetFormula(φ, AP), m)
                W[k] = m; status[k] = :witness
            else
                status[k] = :rejected
            end
        end
    end
    keep = findall(!isnothing, W)
    Wm = BitsetModel[W[k] for k in keep]
    @printf("[%s] %s: %d training formulae in %.0fs: %s; W has %d models (mean %.1f worlds)\n", timestamp(), system,
            length(train), t, join(["$(s) $(count(==(s), status))" for s in unique(status)], ", "), length(Wm),
            mean(m.n for m in Wm))
    flush(stdout)

    # greedy coverage of the training formulae by W
    Ttrain = check_matrix([x[2] for x in train], Wm, AP)
    cols = [BitVector(view(Ttrain, :, j)) for j in axes(Ttrain, 2)]
    cover = Wm[greedy_cover(cols, a["size"])]
    wrandom = Wm[randperm(Xoshiro(91), length(Wm))[1:min(a["size"], length(Wm))]]

    rows = []
    for r in ratios
        label = class_label(r)
        rng = Xoshiro(a["rng"] + round(Int, 100 * r))
        pairs = [(test_formula(rng, AP, ps, r), test_formula(rng, AP, ps, r)) for _ in 1:a["nformulae"]]
        tag = "depths_$(join(ps["depths"], "-"))_pprops_$(join(ps["pprops"], "-"))"
        gtpath = joinpath(a["gtcachedir"], "gtt_v2_system_$(system)_N_$(N)_$(label)_$(tag)_" *
                                           "n_$(a["nformulae"])_t_$(a["timeout"])_rng_$(a["rng"]).jls")
        gt = cached_ground_truth_timed(gtpath, pairs, system; timeout=a["timeout"])
        F1 = [p[1] for p in pairs]
        sat = findall(==(true), gt.sat)
        opened = findall(isnothing, gt.sat)
        line = @sprintf("%s %-10s satisfiable %5d |", system, label, length(sat))
        for (name, M) in (("base", base), ("random", randomset), ("W_all", Wm), ("W_random", wrandom), ("W_cover", cover))
            T = check_matrix(F1, M, AP)
            cov = vec(any(T; dims=2))
            c = count(cov[sat]); ct = count(cov[opened])
            push!(rows, (; system, class=label, set=name, models=length(M), satisfiable=length(sat), certified=c,
                         timeouts=length(opened), timeouts_settled=ct))
            line *= @sprintf(" %s %5d (%4.1f%%)", name, c, 100 * c / max(1, length(sat)))
        end
        println(line); flush(stdout)
    end
    mkpath(dirname(a["out"]))
    open(a["out"] * ".csv", "w") do io
        println(io, join(string.(keys(first(rows))), ","))
        for r in rows
            println(io, join(values(r), ","))
        end
    end
    println("saved $(a["out"]).csv")
end

wp_main()
