LOGSPATH = joinpath("logs", "hybrid_check")

OUTPUT_PATH = joinpath("results", "hybrid_check_nformulae_500")
mkpath(OUTPUT_PATH)

system = "K"

# this will be the title of the LaTeX's plot
problem = "Satisfiability"

# log files containing all the elapsed time
logfiles = [

           ]

# data, retrieved in the order specified of logfiles
# 1st value: embedding
# 2nd value: spartacus
# 3rd value: hybrid
data = []

function fill_plot(
    spartacus_data,
    embedding_data_1,
    hybrid_data_1,
    embedding_data_2,
    hybrid_data_2;
    problem="Satisfiability",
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
        color=red,
        mark=square,
        ultra thick
    ] coordinates {
        % spartacus
        % (1,7.974907084e6)(2,8.238211774e6)(3,7.996788187e6)(4,7.316491577e6)(5,7.364185781e6)(6,6.709620576e6)(7,7.125752112e6)(8,7.662302526e6)(9,7.12874929e6)(10,7.591822053e6)(11,7.890193982e6)(12,7.478757597e6)(13,7.700790353e6)(14,7.518053694e6)(15,8.126573889e6)(16,7.894406822e6)(17,8.262704085e6)(18,8.198742634e6)(19,7.952439809e6)(20,8.799000612e6)
        $(spartacus_data)
    };

    \\addplot[
        color=blue,
        mark=square,
        ultra thick
    ] coordinates {
        % embedding (low sigma, e.g., 0.6)
        % (1,1.411132374e6)(2,793697.51)(3,1.06583026e6)(4,1.190312899e6)(5,1.602249547e6)(6,2.218830977e6)(7,1.954337869e6)(8,2.416792837e6)(9,2.837930363e6)(10,3.000581473e6)(11,3.788191009e6)(12,3.840154244e6)(13,3.421567228e6)(14,3.79219985e6)(15,4.532572296e6)(16,4.267351843e6)(17,5.195139121e6)(18,5.225011458e6)(19,5.340359453e6)(20,5.153435207e6)
        $(embedding_data_1)
    };

    \\addplot[
        color=blue,
        mark=square,
        dotted,
        ultra thick
    ] coordinates {
        % hybrid (low sigma, e.g., 0.6)
        % (1,4.939652781e6)(2,4.246325477e6)(3,4.217808529e6)(4,4.25722343e6)(5,4.910377076e6)(6,4.655746236e6)(7,4.081054e6)(8,4.571320105e6)(9,5.605523988e6)(10,5.170038101e6)(11,5.766271772e6)(12,6.270846786e6)(13,5.900006165e6)(14,6.213868979e6)(15,6.817911652e6)(16,7.220780279e6)(17,7.871781808e6)(18,8.29433803e6)(19,7.739021672e6)(20,7.398377887e6)
        $(hybrid_data_1)
    };

    \\addplot[
        color=green,
        mark=square,
        ultra thick
    ] coordinates {
        % (1,1.400076982e6)(2,986023.062)(3,1.5105495e6)(4,2.100044203e6)(5,2.338106481e6)(6,2.706787825e6)(7,2.866246954e6)(8,3.743803194e6)(9,4.45678612e6)(10,4.690861272e6)(11,5.682557574e6)(12,6.058753576e6)(13,6.057113287e6)(14,6.825082888e6)(15,7.996925052e6)(16,7.286340189e6)(17,9.70549108e6)(18,9.560397841e6)(19,1.026581579e7)(20,9.88021076e6)
        $(embedding_data_2)
    };

    \\addplot[
        color=green,
        mark=square,
        dotted,
        ultra thick
    ] coordinates {
        % (1,4.447176103e6)(2,4.152843808e6)(3,4.533353706e6)(4,4.989824453e6)(5,5.179510852e6)(6,5.468127084e6)(7,5.399530804e6)(8,6.064189393e6)(9,7.220134303e6)(10,7.39300204e6)(11,8.346710131e6)(12,8.278157062e6)(13,8.25468876e6)(14,8.883718404e6)(15,1.0483038578e7)(16,1.0182211744e7)(17,1.21488263e7)(18,1.2557483327e7)(19,1.3270208089e7)(20,1.1993837281e7)
        $(hybrid_data_2)
    };

    \\legend{
        spartacus,
        embedding 0.6,
        hybrid 0.6,
        embedding 0.99,
        hybrid 0.99
    }
        
    \\end{axis}
    \\end{tikzpicture}
    """
end

for filename in logfiles
    filepath = joinpath(LOGSPATH, filename)
    content = ""

    open(filepath, "r") do f
        content = read(f, String)
    end

    firstsplit = String(split(content, "Embedding:")[2])

    _embedding_data, secondsplit = String.(split(firstsplit, "Spartacus:"))
    _spartacus_data, thirdsplit = String.(split(secondsplit, "Hybrid:"))
    _hybrid_data = thirdsplit

    _packed_data = [
        strip(s) for s in [_embedding_data, _spartacus_data, _hybrid_data]
    ]

    push!(data, _packed_data)
end

outputpath = joinpath(OUTPUT_PATH, "$(system)_$(problem)_$(size).tex")
open(outputpath, "w") do f
    write(
        f,
        fill_plot(
            data[1][2],
            data[1][1],
            data[1][3],
            data[2][1],
            data[2][3];
            problem=problem,
        ),
    )
end
