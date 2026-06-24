using Serialization
using Statistics
using Plots

using SoleLogics
using SoleReasoners

include(joinpath("src", "utilities", "similarities.jl"))

data_dir = joinpath("data", "transformation_base")

RESULTS_FOLDER = joinpath(@__DIR__, "results", "similarity_distributions")
mkpath(RESULTS_FOLDER)

# boolean matrix
M = deserialize(
    joinpath(
        @__DIR__,
        data_dir,
        "adv_matrix_n_1000_smeasure_cosine_similarity_sthreshold_750.jls",
    ),
)

NROWS, NCOLS = size(M)

# for each measure, print generic quantitative statistics over M;
# moreover, save two plots about similarity distributions in the RESULTS_FOLDER;
# the first one considers all the possible row/col pairs i,j, with i!=j;
# the second one considers a random sampling of NSAMP pairs (this variable
# is defined within the loop).
for sim in [
    cosine_similarity,
    manhattan_similarity,
    euclid_similarity,
    hamming_similarity,
    jaccard_similarity,
    sorensendice_similarity,
    bhattacharyya_similarity,
]
    # pairs for avoiding to compare i and j when i=j
    row_pairs = [(i, j) for i in 1:(NROWS - 1) for j in (i + 1):NROWS]
    col_pairs = [(i, j) for i in 1:(NCOLS - 1) for j in (i + 1):NCOLS]

    row_similarities = [sim(M[i, :], M[j, :]) for (i, j) in row_pairs]
    col_similarities = [sim(M[:, i], M[:, j]) for (i, j) in col_pairs]

    println("-------------------------------------------------------------")

    println("Minimum $(sim) across rows: $(minimum(row_similarities))")
    println("Average $(sim) across rows: $(mean(row_similarities))")
    println("Maximum $(sim) across rows: $(maximum(row_similarities))")
    println()

    println("Minimum $(sim) across columns: $(minimum(col_similarities))")
    println("Average $(sim) across columns: $(mean(col_similarities))")
    println("Maximum $(sim) across columns: $(maximum(col_similarities))")
    println()

    println("Unique rows: $(length(unique(eachrow(M))))")
    println("Unique cols: $(length(unique(eachcol(M))))")

    println()

    # plot distributions (all pairs)
    p1 = histogram(
        row_similarities;
        bins=30,
        # normalize=:pdf,
        title="Rows",
        xlabel="similarity",
        # ylabel="pdf",
        legend=false,
    )

    p2 = histogram(
        col_similarities;
        bins=30,
        # normalize=:pdf,
        title="Columns",
        xlabel="similarity",
        # ylabel="pdf",
        legend=false,
    )

    current_plot = plot(
        p1, p2; layout=(1, 2), size=(1000, 400), plot_title="$(sim), all pairs"
    )

    savefig(
        current_plot,
        joinpath(RESULTS_FOLDER, "$(sim)_distributions_all_pairs.png"),
    )

    # plot distributions (randomly sampled)
    NSAMP = 1000

    row_similarities = [
        sim(M[i, :], M[j, :]) for
        (i, j) in zip(rand(1:NROWS, NSAMP), rand(1:NROWS, NSAMP)) if i != j
    ]
    col_similarities = [
        sim(M[:, i], M[:, j]) for
        (i, j) in zip(rand(1:NCOLS, NSAMP), rand(1:NCOLS, NSAMP)) if i != j
    ]

    p1 = histogram(
        row_similarities;
        bins=30,
        # normalize=:pdf,
        title="Rows",
        xlabel="similarity",
        # ylabel="pdf",
        legend=false,
    )

    p2 = histogram(
        col_similarities;
        bins=30,
        # normalize=:pdf,
        title="Columns",
        xlabel="similarity",
        # ylabel="pdf",
        legend=false,
    )

    current_plot = plot(
        p1,
        p2;
        layout=(1, 2),
        size=(1000, 400),
        plot_title="$(sim), $NSAMP samples",
    )

    savefig(
        current_plot,
        joinpath(RESULTS_FOLDER, "$(sim)_distributions_$(NSAMP)_sampling.png"),
    )
end
