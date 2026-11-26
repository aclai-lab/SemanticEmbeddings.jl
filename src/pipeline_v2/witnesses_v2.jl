# Category C, step 0: a store of "hard" models, the witnesses Spartacus builds
# for satisfiable random modal 3-CNF.
#
# Random 3-CNF formulae (N letters, L/N in --ratios, modal depth in --depths,
# pprop in --pprops, the generator of category B) are given to Spartacus with
# --showModel (timeout --sptimeout) in the logic --system. Every model returned
# for a satisfiable formula is reduced to its bisimulation quotient, closed for
# the logic (`spartacus_bitset_model`, src/studies/transition_common.jl) and
# kept when it has at most 64 worlds and the bitset checker confirms that it
# satisfies its formula, until --count models are stored. Witnesses whose
# quotient exceeds 64 worlds are dropped, so the store leans towards the
# smaller witnesses. The store is checkpointed every batch, so an interrupted
# run resumes where it stopped.
#
# Output: Dict("system", "settings", "models" => Vector{BitsetModel},
# "ratios" (the level each witness came from), "stats").
#
# julia --project=. -t 24 src/pipeline_v2/witnesses_v2.jl --system K --count 36000 --out data/witnesses/witnesses_K.jls

include(joinpath(@__DIR__, "..", "studies", "transition_common.jl"))

function parse_witnesses_commandline()
    s = ArgParseSettings(; description="Store of Spartacus witnesses of satisfiable random modal 3-CNF")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--letters"
        arg_type = Int
        default = 5
        "--count"
        arg_type = Int
        default = 36000
        "--ratios"
        arg_type = Float64
        nargs = '+'
        default = [2.0, 4.0, 8.0]
        "--depths"
        arg_type = Int
        nargs = '+'
        default = [1, 2, 3]
        "--pprops"
        arg_type = Float64
        nargs = '+'
        default = [0.0, 0.5]
        "--sptimeout"
        arg_type = Int
        default = 5
        "--batch"
        arg_type = Int
        default = 2000
        "--rng"
        arg_type = Int
        default = 2611
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

function witnesses_main()
    a = parse_witnesses_commandline()
    system = a["system"]
    AP = v2_alphabet(a["letters"])
    settings = Dict{String,Any}(k => a[k] for k in ("system", "letters", "ratios", "depths", "pprops", "sptimeout", "rng"))
    store = if isfile(a["out"])
        d = deserialize(a["out"])
        d["settings"] == settings || error("$(a["out"]) was built with other settings; move it away to rebuild")
        d
    else
        Dict{String,Any}("system" => system, "settings" => settings, "models" => BitsetModel[], "ratios" => Float64[],
                         "stats" => Dict{Symbol,Int}(), "batches" => 0)
    end
    mkpath(dirname(a["out"]))
    while length(store["models"]) < a["count"]
        b = store["batches"] + 1
        rng = Xoshiro(a["rng"] + 7919 * b)
        batch = [(r, cnf_formula(rng, AP, [r], a["depths"], a["pprops"])) for r in a["ratios"] for _ in 1:(a["batch"] ÷ length(a["ratios"]))]
        got = Vector{Union{Nothing,BitsetModel}}(nothing, length(batch))
        status = fill(:none, length(batch))
        t = @elapsed Threads.@threads :dynamic for k in eachindex(batch)
            φ = batch[k][2]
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
                    got[k] = m; status[k] = :witness
                else
                    status[k] = :rejected
                end
            end
        end
        for k in eachindex(batch)
            store["stats"][status[k]] = get(store["stats"], status[k], 0) + 1
            if !isnothing(got[k]) && length(store["models"]) < a["count"]
                push!(store["models"], got[k]); push!(store["ratios"], batch[k][1])
            end
        end
        store["batches"] = b
        serialize(a["out"] * ".partial", store)
        mv(a["out"] * ".partial", a["out"]; force=true)
        @printf("[%s] %s: batch %d in %.0fs, %d models stored (%s)\n", timestamp(), system, b, t,
                length(store["models"]), join(["$(k) $(v)" for (k, v) in store["stats"]], ", "))
        flush(stdout)
        b > 200 && error("too few witnesses after 200 batches: check the settings")
    end
    @printf("[%s] %s: done, %d witnesses, mean %.1f worlds\n", timestamp(), system, length(store["models"]),
            mean(m.n for m in store["models"]))
end

witnesses_main()
