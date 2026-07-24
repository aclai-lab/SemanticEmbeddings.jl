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
    # tables_uniform_until_30
    # "sat_eqv_ent_table_07_21_17_05_30_size_8_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_07_02_size_16_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_09_30_size_32_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_15_24_size_64_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_27_01_size_128_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_36_17_size_192_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_43_38_size_256_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_15_47_size_320_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_20_29_size_384_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_24_44_size_448_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_28_18_size_512_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_33_36_size_576_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_36_05_size_640_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_38_59_size_704_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_44_52_size_832_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_49_28_size_896_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_52_46_size_960_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    # "sat_eqv_ent_table_07_21_17_57_08_size_1024_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",

    # tables_uniform_until_15
    "sat_eqv_ent_table_07_21_14_41_36_size_8_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_42_41_size_16_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_27_02_size_32_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_29_27_size_64_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_34_45_size_128_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_40_05_size_192_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_44_18_size_256_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_48_05_size_320_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_51_44_size_384_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_55_36_size_448_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_14_59_01_size_512_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_15_05_15_size_576_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_15_07_51_size_640_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_15_11_32_size_704_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_15_19_38_size_832_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_15_21_47_size_896_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_15_24_07_size_960_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
    "sat_eqv_ent_table_07_21_15_27_48_size_1024_nformulae_10000_system_KK4TS4_0.6_0.7_0.8_0.9_0.95_0.99_cosine_cosine_cosine_cosine_cosine_cosine.jls",
]

tables = deserialize.(joinpath.("data", "tables_uniform_until_15", tablenames))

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
    # the ylabel is changed here because we are already fixing sigma=0.6
    plot!(p; xlabel="Size", ylabel="\\# of errors")
end

fig_sigma06 = plot(first_row...; layout=(1, 3), link=:x, size=(1400, 450))

savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.png"))
savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.pdf"))
savefig(fig_sigma06, joinpath(SAVE_PATH, "errors_matrix_sigma_0.6.tex"))
