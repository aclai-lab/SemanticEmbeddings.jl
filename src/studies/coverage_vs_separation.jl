# Probe: do bases chosen for coverage certify more than sigma-separated bases?
#
# Reuses a run of driver/run_grid.sh (pools, bases, test pairs) and needs no
# Spartacus: a certificate (a model of φ1, a model separating φ1 and φ2, a
# model of φ1 ∧ ¬φ2) is always correct, so on the same test pairs the set that
# certifies more pairs is exactly the set that makes fewer errors.
#
# Model sets compared at every size n (scan order = the order below):
#   sep_<σ>     the grid's base: one-world models first (min(K, n/2)), then the
#               base's models farthest-first (the sets of errors_v2.jl);
#   rand_gen    5 sets drawn from the pool's generator (the grid's R);
#   rand_pool   5 sets of n pool models drawn uniformly;
#   cover       greedy max coverage of the pool formulae: each step adds the pool
#               model satisfying the most pool formulae no model chosen so far
#               satisfies;
#   cover_1w    the same, after the one-world models of sep (fair to sep);
#   cover2_1w   the same, covering the pool formulae and 30 000 pool items
#               φi ∧ ¬φj (random pairs i ≠ j), so models useful for entailment
#               and equivalence count too.
# Pool formulae none of whose pool models satisfies them cannot be covered;
# when nothing left is coverable the greedy pads with the models satisfying the
# most pool formulae.
#
# Outputs under --out: coverage_<cat>.csv (every set, size, question: pairs
# certified and mean position of the first certificate), coverage_<cat>_density.csv
# (satisfiability certified by "witness density", the share of 2 000 random pool
# models satisfying φ1), and a summary on stdout. Each class's sep rows are
# checked against the grid's own race counts.
#
# julia --project=. -t auto src/studies/coverage_vs_separation.jl --run experiments/2026-11-17_21-06-00_grid --category A --systems K S4 --out ~/Desktop/AAAI2027/coverage_probe

include(joinpath(@__DIR__, "..", "pipeline_v2", "common_v2.jl"))

function parse_cov_commandline()
    s = ArgParseSettings(; description="Coverage-chosen bases against sigma-separated bases")
    @add_arg_table s begin
        "--run"
        arg_type = String
        required = true
        "--category"
        arg_type = String
        default = "A"
        "--systems"
        arg_type = Symbol
        nargs = '+'
        default = [:K, :K4, :T, :S4, :D, :D4]
        "--sizes"
        arg_type = Int
        nargs = '+'
        default = [16, 256, 512]
        "--oneworld"
        arg_type = Int
        default = 32
        "--randreps"
        arg_type = Int
        default = 5
        "--nformulae"
        help = "Test pairs per class (the first ones of the grid's pairs)."
        arg_type = Int
        default = 10000
        "--densitysample"
        arg_type = Int
        default = 2000
        "--rng"
        help = "Seed of the grid's test pairs (errors_v2.jl --rng)."
        arg_type = Int
        default = 3029
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

# -- greedy max coverage -------------------------------------------------------

"Number of positions true in both `u` and `v`."
function count_and(u::BitVector, v::BitVector)
    c = 0
    uc, vc = u.chunks, v.chunks
    @inbounds for k in eachindex(uc)
        c += count_ones(uc[k] & vc[k])
    end
    return c
end

"""
    greedy_cover(cols, n; start=Int[]) -> Vector{Int}

The `start` models, then greedily the model covering the most items not yet
covered, until `n` models. `cols[j]` is the set of items model j covers.
When no model covers anything new, the rest is filled with the models covering
the most items overall.
"""
function greedy_cover(cols::Vector{BitVector}, n::Int; start::Vector{Int}=Int[])
    uncovered = trues(length(cols[1]))
    chosen = copy(start)
    for j in chosen
        uncovered .&= .!cols[j]
    end
    taken = falses(length(cols))
    taken[chosen] .= true
    gain = zeros(Int, length(cols))
    while length(chosen) < n
        Threads.@threads for j in eachindex(cols)
            gain[j] = taken[j] ? -1 : count_and(uncovered, cols[j])
        end
        best = argmax(gain)
        gain[best] <= 0 && break
        push!(chosen, best)
        taken[best] = true
        uncovered .&= .!cols[best]
    end
    if length(chosen) < n
        rest = sort(findall(!, taken); by=j -> -count(cols[j]))
        append!(chosen, rest[1:(n - length(chosen))])
    end
    return chosen
end

# -- one system ----------------------------------------------------------------

function run_system(a, cat, system, rows, densrows, check_rows)
    dir = joinpath(a["run"], cat, "bases")
    bases = [deserialize(joinpath(dir, f)) for f in readdir(dir)
             if startswith(f, "base_$(system)_sigma_") && endswith(f, ".jls")]
    sort!(bases; by=b -> b["sigma"])
    t = @elapsed pool = deserialize(joinpath(dir, "pool_$(system).jls"))
    @printf("[%s] %s: pool loaded in %.0fs\n", timestamp(), system, t); flush(stdout)
    ps = pool["settings"]
    A, M = pool["A"], pool["M"]
    N = ps["letters"]
    AP = v2_alphabet(N)
    sizes = sort(a["sizes"])
    nmax = maximum(sizes)
    K = a["oneworld"]

    # the sets, as pool indices per size (random generator sets separately)
    sets = Dict{Tuple{String,Int,Int},Vector{Int}}()   # (method, rep, n) => pool indices
    for b in bases
        sel = v2_selection(A, b["rows"], b["cols"], M, b["simmeasure"], nmax, K)
        for n in sizes
            idx = v2_models_at(sel, n)
            isnothing(idx) || (sets[("sep_$(b["sigma"])", 0, n)] = idx)
        end
    end
    oneworld = v2_selection(A, bases[1]["rows"], bases[1]["cols"], M, bases[1]["simmeasure"], nmax, K).oneworld
    for r in 1:a["randreps"]
        perm = randperm(Xoshiro(7000 + r), length(M))
        for n in sizes
            sets[("rand_pool", r, n)] = perm[1:n]
        end
    end
    t = @elapsed begin
        cols = [BitVector(view(A, :, j)) for j in axes(A, 2)]
        cover = greedy_cover(cols, nmax)
        for n in sizes
            sets[("cover", 0, n)] = cover[1:n]
            q = min(length(oneworld), n ÷ 2)
            sets[("cover_1w", 0, n)] = greedy_cover(cols, n; start=oneworld[1:q])
        end
        # pool entailment items φi ∧ ¬φj
        prng = Xoshiro(4242)
        F = size(A, 1)
        I = rand(prng, 1:F, F)
        J = [mod1(i + rand(prng, 1:(F - 1)), F) for i in I]
        cols2 = [vcat(cols[j], BitVector(view(A, I, j) .& .!view(A, J, j))) for j in axes(A, 2)]
        for n in sizes
            q = min(length(oneworld), n ÷ 2)
            sets[("cover2_1w", 0, n)] = greedy_cover(cols2, n; start=oneworld[1:q])
        end
        cols = nothing; cols2 = nothing
    end
    uncoverable = count(i -> !any(view(A, i, :)), axes(A, 1))
    @printf("[%s] %s: coverage sets in %.0fs; %d of %d pool formulae have no model in the pool\n",
            timestamp(), system, t, uncoverable, size(A, 1)); flush(stdout)

    needed = sort(unique(vcat(values(sets)...)))
    dens_idx = randperm(Xoshiro(99), length(M))[1:min(a["densitysample"], length(M))]
    random_models = [begin
                         rr = Xoshiro(a["rng"] + 1000 * r)
                         [pool_model(rr, N, system, ps) for _ in 1:nmax]
                     end for r in 1:a["randreps"]]
    family = Symbol(get(ps, "family", "cnf"))
    classes = family == :cnf ? Any[r for r in ps["ratios"]] : Any[c for c in parse_classes(ps["classes"])]

    racedir = joinpath(a["run"], cat, "tables")
    for c in classes
        label = class_label(c)
        seed = c isa Tuple ? a["rng"] + 100 * c[1] + c[2] : a["rng"] + round(Int, 100 * c)
        rng = Xoshiro(seed)
        pairs = [(test_formula(rng, AP, ps, c), test_formula(rng, AP, ps, c)) for _ in 1:a["nformulae"]]
        F1 = [p[1] for p in pairs]
        F2 = [p[2] for p in pairs]
        t = @elapsed begin
            T1 = check_matrix(F1, M[needed], AP)
            T2 = check_matrix(F2, M[needed], AP)
            R = [(check_matrix(F1, Rm, AP), check_matrix(F2, Rm, AP)) for Rm in random_models]
            D = check_matrix(F1, M[dens_idx], AP)
        end
        density = vec(sum(D; dims=2)) ./ size(D, 2)
        col = Dict(j => k for (k, j) in enumerate(needed))
        npairs = length(pairs)

        function record(method, rep, n, X1, X2, idx)
            for q in 1:3
                certified = 0
                possum = 0
                hits = falses(npairs)
                for i in 1:npairs
                    pos = first_certificate(X1, X2, i, idx, q)
                    if pos > 0
                        certified += 1
                        possum += pos
                        hits[i] = true
                    end
                end
                push!(rows, (; category=cat, system, class=label, method, rep, n, question=QUESTIONS_COV[q],
                             pairs=npairs, certified, mean_position=certified == 0 ? NaN : possum / certified))
                if q == 1 && n == nmax
                    for (lo, hi, name) in DENSITY_BUCKETS
                        sel = findall(d -> lo <= d < hi, density)
                        push!(densrows, (; category=cat, system, class=label, method, rep, n, bucket=name,
                                         formulae=length(sel), certified=count(hits[sel])))
                    end
                end
            end
        end
        for ((method, rep, n), idx) in sets
            record(method, rep, n, T1, T2, [col[j] for j in idx])
        end
        for (r, (X1, X2)) in enumerate(R), n in sizes
            record("rand_gen", r, n, X1, X2, collect(1:n))
        end

        # the sep sets must reproduce the grid's race counts
        racefile = joinpath(racedir, "race_$(system)_$(label).jls")
        if a["nformulae"] == 10000 && isfile(racefile)
            for g in deserialize(racefile)["rows"]
                g.set == "base" || continue
                mine = filter(r -> r.system == system && r.class == label && r.method == "sep_$(g.sigma)" &&
                                   r.n == g.n && r.question == g.question, rows)
                isempty(mine) && continue
                push!(check_rows, mine[1].certified == g.certified)
            end
        end
        @printf("[%s] %s, %s: checked in %.0fs\n", timestamp(), system, label, t); flush(stdout)
    end
    return nothing
end

const QUESTIONS_COV = ["Satisfiability", "Equivalence", "Entailment"]
const DENSITY_BUCKETS = [(0.0, 1e-9, "0"), (1e-9, 0.01, "<1%"), (0.01, 0.1, "1-10%"), (0.1, 0.5, "10-50%"),
                         (0.5, 1.01, ">=50%")]

function summary(rows, densrows, nmax)
    methods = ["sep_0.7", "sep_0.8", "sep_0.9", "rand_gen", "rand_pool", "cover", "cover_1w", "cover2_1w"]
    keyf(r) = (r.system, r.class)
    for (sys, c) in sort(unique(keyf.(rows)))
        println("\n== $(sys), $(c): pairs certified at n = $(nmax) (random: mean of the sets)")
        @printf("%-10s %10s %10s %10s\n", "", "Sat.", "Equiv.", "Ent.")
        for m in methods
            cells = String[]
            for q in QUESTIONS_COV
                v = [r.certified for r in rows if r.system == sys && r.class == c && r.method == m && r.n == nmax &&
                                                  r.question == q]
                push!(cells, isempty(v) ? "--" : @sprintf("%.1f", mean(v)))
            end
            @printf("%-10s %10s %10s %10s\n", m, cells...)
        end
        println("   satisfiability certified by witness density (share of pool models satisfying φ1):")
        buckets = [b[3] for b in DENSITY_BUCKETS]
        @printf("   %-10s %s\n", "density", join([@sprintf("%10s", b) for b in buckets], ""))
        @printf("   %-10s %s\n", "formulae", join([@sprintf("%10d", first(r.formulae for r in densrows
            if r.system == sys && r.class == c && r.bucket == b)) for b in buckets], ""))
        for m in methods
            cells = [begin
                         v = [r for r in densrows if r.system == sys && r.class == c && r.method == m && r.bucket == b]
                         (isempty(v) || v[1].formulae == 0) ? "--" : @sprintf("%.1f%%", 100 * mean(x.certified for x in v) / v[1].formulae)
                     end for b in buckets]
            @printf("   %-10s %s\n", m, join([@sprintf("%10s", x) for x in cells], ""))
        end
    end
end

function cov_main()
    a = parse_cov_commandline()
    mkpath(a["out"])
    # one set of files per logic, written as soon as the logic is done
    for system in a["systems"]
        rows, densrows, check_rows = [], [], Bool[]
        run_system(a, a["category"], system, rows, densrows, check_rows)
        tag = "$(a["category"])_$(system)"
        for (name, rr) in (("coverage_$(tag).csv", rows), ("coverage_$(tag)_density.csv", densrows))
            open(joinpath(a["out"], name), "w") do io
                println(io, join(string.(keys(first(rr))), ","))
                for r in rr
                    println(io, join(values(r), ","))
                end
            end
        end
        serialize(joinpath(a["out"], "coverage_$(tag).jls"), Dict("settings" => a, "rows" => rows, "density" => densrows))
        summary(rows, densrows, maximum(a["sizes"]))
        if !isempty(check_rows)
            println("\nsanity check: $(count(check_rows)) of $(length(check_rows)) sep counts equal the grid's race counts")
        end
        flush(stdout)
        GC.gc()
    end
end

cov_main()
