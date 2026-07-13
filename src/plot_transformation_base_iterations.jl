# Usage:
# (or adapt the driver in driver/make_sigma_distribution_plots.jl)
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure cosine --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure euclid --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure manhattan --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure hamming --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure jaccard --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure sorensendice --size 1000
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.75 --sim_max 0.99 --sim_step 0.01 --sim_measure bhattacharyya --size 1000
# 
# julia --project=. -i src/plot_transformation_base_iterations.jl --sim_min 0.60 --sim_max 1.00 --sim_step 0.05 --sim_measure cosine --size 1000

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

        "--system", "-l"
        help = "Logical system; value con be K, T, S4, K4, B, D, S5."
        arg_type = Symbol
        default = :K
    end

    return parse_args(settings)
end

function save_png_and_latex(_plot, path_no_extension)
    savefig(_plot, path_no_extension * ".png")
    return savefig(_plot, path_no_extension * ".tex")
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

system = settings["system"]

# filled in the next if-else
SIM_RANGE = nothing

if SIM_MAX ≈ 1.0
    # edge case; e.g., when iterating between 0.6 to 0.99 with step 0.5
    _temp_sim_range = collect(SIM_MIN:SIM_STEP:SIM_MAX)
    _temp_sim_range[end] = 0.99
    SIM_RANGE = _temp_sim_range
else
    SIM_RANGE = collect(SIM_MIN:SIM_STEP:SIM_MAX)
end

SIM_LENGTH = length(SIM_RANGE)

data_dir = joinpath("data", "transformation_base")

iterations_matrix = zeros(Int, SIM_LENGTH, N)

for (i, σ) in enumerate(SIM_RANGE)
    filename = join(
        [
            "system_$(system)",
            "n_$(N)",
            "smeasure_$(string(SIM_MEASURE))_similarity",
            "sthreshold_$(Int(σ*1000))",
        ],
        "_",
    )

    # filename = "n_$(N)_smeasure_$(SIM_MEASURE)_similarity_sthreshold_$(Int(σ*1000))"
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
        title="σ=$(min(round(SIM_MIN + (i-1)*SIM_STEP, digits=2), SIM_RANGE[end]))",
        xlabel="Size",
        ylabel="Trials",
        legend=false,
        lw=1,
    ) for i in 1:length(SIM_RANGE)
]

p = plot(
    plots...;
    layout=(2, 5),
    size=(1600, 600),
    ylim=(0, 1000),
    plot_title="$SIM_MEASURE ($system)",
)

save_png_and_latex(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_grid_system_$(system)_smeasure_$(SIM_MEASURE)",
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
    ylabel="Cumulative Trials",
    label=permutedims([
        "σ=$(min(round(SIM_MIN + (i-1)*SIM_STEP, digits=2), SIM_RANGE[end]))"
        for i in 1:size(iterations_matrix, 1)
    ]),
    title="$(uppercasefirst(string(SIM_MEASURE))) Similarity",
)

save_png_and_latex(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_cumsum_smoothed_20_system_$(system)_smeasure_$(SIM_MEASURE)",
    ),
)

# As before but adding one symbol when the maximum threshold is reached
p = plot(
    [
        cumsum(moving_average(iterations_matrix[i, :], 20)) for
        i in 1:size(iterations_matrix, 1)
    ];
    lw=1,
    palette=:tab10,
    xlabel="Size",
    ylabel="Cumulative Trials",
    label=permutedims([
        "σ=$(min(round(SIM_MIN + (i-1)*SIM_STEP, digits=2), SIM_RANGE[end]))"
        for i in 1:size(iterations_matrix, 1)
    ]),
    title="$(uppercasefirst(string(SIM_MEASURE))) Similarity ($system)",
)

for i in 1:size(iterations_matrix, 1)
    cols = findall(x -> x == 1000, iterations_matrix[i, :])

    yline = cumsum(moving_average(iterations_matrix[i, :], 20))

    if !isempty(cols)
        plot!(
            p,
            cols,
            yline[cols];
            seriestype=:scatter,
            marker=(:+, 6),
            color=:auto,
            label="",
        )
    end
end

save_png_and_latex(
    p,
    joinpath(
        RESULTS_FOLDER,
        "transformation_base_creation_cumsum_smoothed_20_system_$(system)_smeasure_$(SIM_MEASURE)_crossed",
    ),
)
