# README
# This file differs substantially w.r.t sat_equiv_ent_table_old.
# Now, the generated table has only one row for each system, and formulae are 
# not divided in group: they only have a maximum height (20 by default) and 
# modal height (10 by default)
#
# Example of usage
# julia --project=. -i -t8 src/sat_equiv_ent_table.jl --size 1000 --subsize 64 --simthresholds 0.60 0.7 0.8 0.9 0.95 0.99 --simmeasures cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 1000  --rng 8329

using Dates
using Serialization
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

using Plots
using StatsPlots
using PGFPlotsX

pgfplotsx()

SAVE_PATH = joinpath("results", "errors")

# each table is shaped as follows:
# 1st index: system (default order is K, K4, T, S4)
# 2st index: type of problem (sat=1, equiv=2, entail=3)
# 3rd index: models (sigma 0.6, 0.7, 0.8, 0.9, 0.99)
# 4th index: tp, tn, fp, fn
tablenames = [
    "sat_eqv_ent_table_07_14_22_07_27_size_64_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_14_22_11_05_size_128_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_14_22_15_10_size_256_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_14_22_38_47_size_512_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_14_22_44_17_size_1024_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
]

tables = deserialize.(joinpath.("data", "tables", tablenames))

dimensions = [64, 128, 256, 512, 1024]

xs = [0.6, 0.7, 0.8, 0.9, 0.95, 0.99]

offsets = [-0.02, -0.01, 0, 0.01, 0.02, 0.03]
offsets_mul = 0.4

# SAT errors
for (problemid, problem) in enumerate(["SAT", "EQUIV", "ENTAIL"])
    for (dimid, dim) in enumerate(dimensions)
        # these thresholds are obtained experimentally, and are useful to 
        # help the eye comparing the various plots across the same problem
        ylimr = if problem == "SAT"
            return 30
        elseif problem == "EQUIV"
            return 20
        else 
            return 60
        end

        p = plot(;
            xlabel="Similarity threshold",
            ylabel="Errors",
            xlims=(0.55, 1.00),
            ylims=(0, ylimr),
        )

        for (systemid, system) in enumerate([:K, :K4, :T, :S4])
            # e.g.: tables[1, :K, 1, 0.6, 4]
            # is: dim=64, system=K, problem=SAT, threshold=0.6, error=false positive
            ys = []

            for xid in eachindex(xs)
                push!(
                    ys,
                    tables[dimid][
                        systemid, problemid, xid, problem == "SAT" ? 4 : 3
                    ],
                )
            end

            scatter!(
                xs .+ (offsets_mul * offsets[systemid]),
                ys;
                title="Errors for $(problem) with $(dim) models",
                label=string(system),
                ms=3,
            )
        end

        filename = "errors_plot_problem_$(problem)_n_$(dim)"

        savefig(p, joinpath(SAVE_PATH, filename * ".png"))
        savefig(p, joinpath(SAVE_PATH, filename * ".tex"))
    end
end
