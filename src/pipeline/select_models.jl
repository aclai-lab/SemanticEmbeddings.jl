# Pipeline stage: write the n models a pool base uses at size n (the same
# selection of the error tables: dead-end models, if any, then farthest-first
# base models), as a serialized Vector of Kripke models.
#
# julia --project=. src/pipeline/select_models.jl --base pool_emb_...jls --size 64 --deadends 0 --out models.jls

include(joinpath(@__DIR__, "common.jl"))

function select_main()
    s = ArgParseSettings(; description="Select the n models of a pool base")
    @add_arg_table s begin
        "--base"
        arg_type = String
        required = true
        "--size"
        arg_type = Int
        required = true
        "--deadends"
        arg_type = Int
        default = 0
        "--out"
        arg_type = String
        required = true
    end
    a = parse_args(s)

    base = load_pool_base(a["base"])
    idx = models_at(base_selection(base, a["size"], a["deadends"]), a["size"])
    isnothing(idx) && error(
        "$(a["base"]) has only $(length(base.cols)) models, fewer than $(a["size"])",
    )

    mkpath(dirname(a["out"]))
    serialize(a["out"], Vector{SoleLogics.KripkeStructure}(base.E[idx]))
    println("[$(timestamp())] saved $(length(idx)) models to $(a["out"])")
    return nothing
end

select_main()
