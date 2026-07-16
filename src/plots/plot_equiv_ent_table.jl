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
    "sat_eqv_ent_table_07_16_09_05_36_size_8_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_04_20_size_16_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_04_29_size_32_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_04_41_size_64_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_05_06_size_128_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_05_25_size_192_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_09_50_size_256_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_10_06_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_10_21_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_10_40_size_384_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_11_10_size_448_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_16_44_size_512_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_17_12_size_576_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_17_32_size_640_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_40_06_size_832_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_40_36_size_896_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_40_52_size_1024_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_41_02_size_960_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_16_09_47_41_size_704_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
]

tables = deserialize.(joinpath.("data", "tables", tablenames))

thresholds = [0.6, 0.7, 0.8, 0.9, 0.95, 0.99]
xs = [
    8,
    16,
    32,
    64,
    128,
    192,
    256,
    320,
    384,
    448,
    512,
    576,
    640,
    704,
    832,
    896,
    960,
    1024,
]

offsets = [-0.02, -0.01, 0, 0.01, 0.02, 0.03]
offsets_mul = 0.0

# SAT errors
for (problemid, problem) in enumerate(["SAT", "EQUIV", "ENTAIL"])
    for (thresholdid, threshold) in enumerate(thresholds)
        # these thresholds are obtained experimentally, and are useful to 
        # help the eye comparing the various plots across the same problem
        # ylimr = if problem == "SAT"
        #     30
        # elseif problem == "EQUIV"
        #     20
        # else
        #     60
        # end

        p = plot(;
            xlabel="# Models",
            ylabel="Errors",
            xlims=(0, 1100),
            # ylims=(0, ylimr),
            size=(1200, 800),
            xguidefontsize=18,   # x-axis label
            yguidefontsize=18,   # y-axis label
            xtickfontsize=14,    # x-axis tick labels
            ytickfontsize=14,    # y-axis tick labels
            titlefontsize=20,
            legendfontsize=14,
        )

        for (systemid, system) in enumerate([:K, :K4, :T, :S4])
            # e.g.: tables[1, :K, 1, 0.6, 4]
            # is: dim=64, system=K, problem=SAT, threshold=0.6, error=false positive
            ys = []

            for xid in eachindex(xs)
                push!(
                    ys,
                    tables[xid][
                        systemid,
                        problemid,
                        findfirst(x -> x == threshold, thresholds),
                        problem == "SAT" ? 4 : 3,
                    ],
                )
            end

            plot!(
                xs,
                ys .+ (offsets_mul * offsets[systemid]);
                title="Errors for $(problem) with \$\\sigma = $(threshold)\$",
                label=string(system),
                ms=5,
                marker=:circle,
                markersize=5,
            )
        end

        filename = "errors_plot_problem_$(problem)_sigma_$(threshold)"

        savefig(p, joinpath(SAVE_PATH, filename * ".png"))
        savefig(p, joinpath(SAVE_PATH, filename * ".tex"))
    end
end
