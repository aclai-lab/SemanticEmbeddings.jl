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
# 3rd index: models (sigma 0.6, 0.7, 0.8, 0.9, 0.99)
# 4th index: tp, tn, fp, fn
tablenames = [
    # "sat_eqv_ent_table_07_16_09_05_36_size_8_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_04_20_size_16_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_04_29_size_32_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_04_41_size_64_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_05_06_size_128_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_05_25_size_192_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_09_50_size_256_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_10_06_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_10_21_size_320_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_10_40_size_384_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_11_10_size_448_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_16_44_size_512_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_17_12_size_576_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_17_32_size_640_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_40_06_size_832_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_40_36_size_896_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_40_52_size_1024_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_41_02_size_960_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_16_09_47_41_size_704_nformulae_1000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",

      "sat_eqv_ent_table_07_16_23_37_53_size_8_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_16_23_39_34_size_16_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_16_23_42_01_size_32_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_16_23_46_17_size_64_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_16_23_53_34_size_128_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_00_06_size_192_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_04_33_size_256_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_10_20_size_320_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_10_22_size_320_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_16_03_size_384_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_22_19_size_448_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_25_05_size_512_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_31_38_size_576_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_34_57_size_640_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_37_44_size_704_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_48_27_size_832_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_53_45_size_896_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_00_57_32_size_960_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
      "sat_eqv_ent_table_07_17_01_06_00_size_1024_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
]

tables = deserialize.(joinpath.("data", "tables", tablenames))

thresholds = [0.60, 0.70, 0.80, 0.90, 0.95, 0.99]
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

# ------------------------------------------------------------------------------
# Build scientific-paper style subplot matrix
# ------------------------------------------------------------------------------
problems = ["Satisfiability", "Equivalence", "Entailment"]
systems = [:K, :K4, :T, :S4]

subplots = Any[]

palette = Plots.palette(:tab10)

# ylims_dict = Dict("Satisfiability" => (0, 100), "Equivalence" => (0, 100), "Entailment" => (0, 200))
ylims_dict = Dict("Satisfiability" => (0, 500), "Equivalence" => (0, 500), "Entailment" => (0, 1500))

for (thresholdid, threshold) in enumerate(thresholds)
    for (problemid, problem) in enumerate(problems)
        p = plot(;
            xlims=(0, 1050),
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
                    systemid, problemid, thresholdid, problem == "Satisfiability" ? 4 : 3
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
    legend=:top,
    legendcolumns=4,
    size=(1400, 1900),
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
    plot!(p; xlabel = "Size")
end

fig_sigma06 = plot(
    first_row...;
    layout = (1, 3),
    link = :x,
    size = (1400, 450),
)

savefig(
    fig_sigma06,
    joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.png")
)

savefig(
    fig_sigma06,
    joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.pdf")
)

savefig(
    fig_sigma06,
    joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.tex")
)
