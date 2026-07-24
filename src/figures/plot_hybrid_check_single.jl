LOGS_PATH = joinpath("logs", "hybrid_check_10000")

OUTPUT_PATH = joinpath("results", "hybrid_check_10000")
mkpath(OUTPUT_PATH)

# set your size and threshold here;
system = "S4"
size = 32
sigma = 0.99

# log files containing all the elapsed time are generated;
# apart the size and threshold set above, all the three problems SAT, EQUIV,
# and ENTAIL are considered
logfiles = [
    "hc_system_$(system)_size_$(size)_threshold_$(round(sigma, digits=2))_maxheight_20_nformulae_10000_problem_$(problem)_file_transformation_base_uniform_until_15.log"
    for problem in ["SAT", "EQUIV", "ENTAIL"]
]

# data, retrieved in the order specified of logfiles
# 1st value: embedding
# 2nd value: spartacus
# 3rd value: hybrid
data = []

function fill_plot(
    embedding_data, spartacus_data, hybrid_data; problem="Satisfiability"
)
    return """
           \\begin{tikzpicture}
           	\\centering
           	\\begin{axis}[
            title={$(problem)},
           			xlabel={Formula height},
           			ylabel={Time (ns)},
           			xmin=1, xmax=20,
           			legend pos=north west,
           			ymajorgrids=true,
           			grid style=dashed,
           		]

           		\\addplot[
           			color=blue,
           			mark=square
           		] coordinates {
                        % Embedding:
                        $(embedding_data)
           			};

           		\\addplot[
           			color=red,
           			mark=square
           		] coordinates {

           				% Spartacus:
                        $(spartacus_data)

           			};

           		\\addplot[
           			color=green,
           			mark=square
           		] coordinates {
           				% Hybrid:
                        $(hybrid_data)
           			};
           %		\\legend{embedding, spartacus, hybrid}

           	\\end{axis}
           \\end{tikzpicture}
           """
end

for (problem, filename) in
    zip(["Satisfiability", "Equivalence", "Entailment"], logfiles)
    filepath = joinpath(LOGS_PATH, filename)
    content = ""

    open(filepath, "r") do f
        content = read(f, String)
    end

    firstsplit = String(split(content, "Embedding:")[2])

    _embedding_data, secondsplit =
        strip.(String.(split(firstsplit, "Spartacus:")))
    _spartacus_data, thirdsplit = strip.(String.(split(secondsplit, "Hybrid:")))
    _hybrid_data = strip(thirdsplit)

    outputpath = joinpath(OUTPUT_PATH, "$(system)_$(problem)_$(size)_$(sigma).tex")
    open(outputpath, "w") do f
        write(
            f,
            fill_plot(
                _embedding_data, _spartacus_data, _hybrid_data; problem=problem
            ),
        )
    end
end
