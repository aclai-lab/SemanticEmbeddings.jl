# Usage:
# (or adapt the driver in driver/make_sigma_distribution_plots.jl)
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure cosine --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure euclid --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure manhattan --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure hamming --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure jaccard --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure sorensendice --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure bhattacharyya --size 1000

using ArgParse
using Serialization
using Statistics

using Plots
using StatsPlots
using PGFPlotsX

# backend for plotting with l_smeasure_$(SIM_MEASURE).tex
pgfplotsx()

RESULTS_FOLDER = joinpath(@__DIR__, "..", "results", "transformation_base")
mkpath(RESULTS_FOLDER)

function parse_commandline()
    settings = ArgParseSettings(;
        description="Generate plots related to the transformation base"
    )

    ArgParse.@add_arg_table settings begin
        "--sim_min", "-s"
        help = "Minimum similarity threshold"
        arg_type = Float64
        default = 0.90

        "--sim_max", "-S"
        help = "Maximum similarity threshold"
        arg_type = Float64
        default = 0.99

        "--sim_step", "-i"
        help = "Step between sim_min and sim_max"
        arg_type = Float64
        default = 0.01

        "--sim_measure", "-m"
        help =
            "Similarity measure; value can be cosine, manhattan, euclid, " *
            "hamming, jaccard, sorensendice, bhattacharyya"
        arg_type = Symbol
        default = :cosine

        "--size", "-N"
        help = "Transformation base size"
        arg_type = Int
        default = 1000
    end

    return parse_args(settings)
end

# Sliding window with mean
function moving_average(x, n=20)
    return [mean(@view x[max(1, i - n + 1):i]) for i in eachindex(x)]
end

# Initializations and data loading

settings = parse_commandline()

SIM_MIN = settings["sim_min"]
SIM_MAX = settings["sim_max"]
SIM_STEP = settings["sim_step"]
SIM_MEASURE = settings["sim_measure"]

N = settings["size"]

SIM_RANGE = SIM_MIN:SIM_STEP:SIM_MAX
SIM_LENGTH = length(SIM_RANGE)

data_dir = joinpath("data", "transformation_base")

iterations_matrix = zeros(Int, SIM_LENGTH, N)

for (i, σ) in enumerate(SIM_RANGE)
    filename = "n_$(N)_smeasure_$(SIM_MEASURE)_similarity_sthreshold_$(Int(σ*1000))"
    fullpath = joinpath(data_dir, "adv_iterations_" * filename * ".jls")

    println("Loading $(fullpath)")

    iterations_matrix[i, :] = deserialize(fullpath)
end

# Plotting part of the script

# Plots size vs trials/iterations at each size when creating a transformation
# base with a certain similarity threshold σ
plots = [
    plot(
        moving_average(iterations_matrix[i, :], 1);
        title="σ=$(round(SIM_MIN + (i-1)*SIM_STEP, digits=2))",
        xlabel="Size",
        ylabel="Trials",
        legend=false,
        lw=1,
    ) for i in 1:10
]

p = plot(
    plots...;
    layout=(2, 5),
    size=(1600, 600),
    ylim=(0, 1000),
    plot_title="$SIM_MEASURE",
)
savefig(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_grid_smeasure_$(SIM_MEASURE).png",
    ),
)
savefig(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_grid_smeasure_$(SIM_MEASURE).tex",
    ),
)

# Same plot as before, but smoothed with mean sliding window on 20 samples
plots = [
    plot(
        moving_average(iterations_matrix[i, :], 20);
        title="σ=$(round(SIM_MIN + (i-1)*SIM_STEP, digits=2))",
        xlabel="Size",
        ylabel="Trials",
        legend=false,
        lw=1,
    ) for i in 1:10
]

p = plot(
    plots...;
    layout=(2, 5),
    size=(1600, 600),
    ylim=(0, 1000),
    plot_title="$(SIM_MEASURE)",
)
savefig(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_grid_smoothing_20_smeasure_$(SIM_MEASURE).png",
    ),
)
savefig(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_grid_smoothing_20_smeasure_$(SIM_MEASURE).tex",
    ),
)

# Cumulative sum with no smoothing
p = plot(
    [
        cumsum(moving_average(iterations_matrix[i, :], 1)) for
        i in 1:size(iterations_matrix, 1)
    ];
    lw=1,
    palette=:tab10,
    xlabel="Size",
    ylabel="Cumulative trials",
    label=permutedims([
        "σ=$(round(SIM_MIN + (i-1)*SIM_STEP, digits=2))" for
        i in 1:size(iterations_matrix, 1)
    ]),
    title="$SIM_MEASURE"
)

savefig(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_cumsum_smeasure_$(SIM_MEASURE).png",
    ),
)
savefig(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_cumsum_smeasure_$(SIM_MEASURE).tex",
    ),
)

# Cumulative sum but smoothed with mean sliding window of 20 samples
p = plot(
    [
        cumsum(moving_average(iterations_matrix[i, :], 20)) for
        i in 1:size(iterations_matrix, 1)
    ];
    lw=1,
    palette=:tab10,
    xlabel="Size",
    ylabel="Cumulative trials",
    label=permutedims([
        "σ=$(round(SIM_MIN + (i-1)*SIM_STEP, digits=2))" for
        i in 1:size(iterations_matrix, 1)
    ]),
    title="$SIM_MEASURE"
)

savefig(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_cumsum_smoothed_20_smeasure_$(SIM_MEASURE).png",
    ),
)
savefig(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_cumsum_smoothed_20_smeasure_$(SIM_MEASURE).tex",
    ),
)

# Very ugly boxplot
# boxplot(
#     [
#         "σ$(round(SIM_MIN + (i-1)*SIM_STEP, digits=2))" for
#         i in 1:size(iterations_matrix, 1)
#     ],
#     eachrow(iterations_matrix);
#     xlabel="Size",
#     ylabel="Trials",
#     legend=false,
# )
#
# savefig(
#     joinpath(
#         RESULTS_FOLDER,
#         "transformation_base_creation_boxplot_smeasure_$(SIM_MEASURE).png",
#     ),
# )
# savefig(
#     joinpath(
#         RESULTS_FOLDER,
#         "transformation_base_creation_boxplot_smeasure_$(SIM_MEASURE).tex",
#     ),
# )
