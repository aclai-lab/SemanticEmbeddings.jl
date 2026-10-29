using Dates
using Serialization
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

using LaTeXStrings
using Plots
using StatsPlots
using PGFPlotsX

pgfplotsx()

SAVE_PATH = joinpath("results", "errors")

# each table is shaped as follows:
# 1st index: system (default order is K, K4, T, S4)
# 2st index: type of problem (sat=1, equiv=2, entail=3)
# 3rd index: models (sigma 0.6, 0.7, 0.8, 0.9, 0.95, then 0.99 or R, which is ignored)
# 4th index: tp, tn, fp, fn
tablenames = [
    # put your tables here; similarly to the following
    # "sat_eqv_ent_table_07_27_16_09_17_size_8_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_09_24_size_16_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_09_42_size_32_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_10_13_size_64_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_11_14_size_128_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_12_07_size_192_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_13_04_size_256_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_13_58_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_14_10_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_14_59_size_384_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_15_44_size_448_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_16_31_size_512_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_17_24_size_576_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_17_59_size_640_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_18_24_size_704_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_20_07_size_832_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_20_51_size_896_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_21_12_size_960_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_27_16_21_42_size_1024_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",

    # "sat_eqv_ent_table_10_29_10_52_52_size_8_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_53_00_size_16_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_53_17_size_32_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_53_39_size_64_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_54_27_size_128_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_55_22_size_192_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_56_14_size_256_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_56_57_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_57_10_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_57_55_size_384_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_58_41_size_448_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_10_59_25_size_512_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_11_00_09_size_576_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_11_00_51_size_640_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_11_01_22_size_704_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_11_02_58_size_832_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_11_03_43_size_896_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_11_04_04_size_960_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_10_29_11_04_43_size_1024_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
]

tables = deserialize.(joinpath.("data", "tables", tablenames))

# the last column (0.99, or R in the v2 tables) is ignored
thresholds = [0.60, 0.70, 0.80, 0.90, 0.95] # 0.99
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

problems = ["Satisfiability", "Equivalence", "Entailment"]
systems = [:K, :K4, :T, :S4]

subplots = Any[]

palette = Plots.palette(:tab10)

# These must be changed manually!
# ylims_dict = Dict("Satisfiability" => (0, 100), "Equivalence" => (0, 100), "Entailment" => (0, 200))
ylims_dict = Dict(
    "Satisfiability" => (0, 500),
    "Equivalence" => (0, 500),
    "Entailment" => (0, 1500),
)

for (thresholdid, threshold) in enumerate(thresholds)
    for (problemid, problem) in enumerate(problems)
        p = plot(;
            xlims=(0, 1100),
            ylims=ylims_dict[problem],
            # legend=false,
            legend=:none,
            grid=true,
            framestyle=:box,
            legendfontsize=20,
            xtickfontsize=14,
            ytickfontsize=14,
            guidefontsize=22,
            titlefontsize=22,
            left_margin=0Plots.mm,
            right_margin=0Plots.mm,
            top_margin=0Plots.mm,
            bottom_margin=0Plots.mm,
        )

        # column titles only on the first row
        if thresholdid == 1
            plot!(p; title=problem, titlefont=font(22, "Computer Modern"))
        end

        # x labels only on the bottom row
        if thresholdid == length(thresholds)
            plot!(p; xlabel="Size")
        end

        # y labels only on the first column
        if problemid == 1
            plot!(p; ylabel=latexstring("\\sigma = $(threshold)"))
        end

        for (systemid, system) in enumerate(systems)
            ys = [
                tables[xid][
                    systemid,
                    problemid,
                    thresholdid,
                    problem == "Satisfiability" ? 4 : 3,
                ] for xid in eachindex(xs)
            ]

            plot!(
                p,
                xs,
                ys;
                label=string(system),
                color=palette[systemid],
                linewidth=2.5,
                marker=:circle,
                markersize=2.5,
                markerstrokewidth=0.5,
            )
        end

        push!(subplots, p)
    end
end

# Final combined figure

fig = plot(
    subplots...;
    layout=(length(thresholds), length(problems)),

    # same scale across all panels
    link=:x,
    # legend=:top,
    legend=:none,
    legendcolumns=4,
    size=(1400, 1600),
    # the default is way too high
    bottom_margin=0Plots.mm,
)

# Save

savefig(fig, joinpath(SAVE_PATH, "errors_matrix.png"))
savefig(fig, joinpath(SAVE_PATH, "errors_matrix.pdf"))
savefig(fig, joinpath(SAVE_PATH, "errors_matrix.tex"))

# Now, generate the first row only
first_row = subplots[1:3]

for p in first_row
    # the ylabel is changed here because we are already fixing sigma=0.6
    plot!(p; xlabel="Size", ylabel="\\# of errors")
end

fig_sigma06 = plot(first_row...; layout=(1, 3), link=:x, size=(1400, 450))

savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.png"))
savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.pdf"))
savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.tex"))
