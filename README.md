# SemanticEmbeddings.jl

Experiments for the submission to AAAI2026.

### Setup

First of all, install the Julia programming language by running the following,
on macOS or Linux systems:

```
curl -fsSL https://install.julialang.org | sh
```

If running Windows, or in case of any problem, you can follow the 
[official documentation](https://julialang.org/downloads/).

To ensure that the proper julia version is set, run:

```
juliaup default 1.12
```

Now, open a terminal within this folder and run `julia --project=.` to open the 
Julia REPL (the interactive command line called `read-eval-print loop` in the 
jargon). 

Digit `] instantiate` in the REPL, and press Enter to instantiate the 
environment.

You can exit the REPL by executing the command `exit()`.

Another important step is to have `spartacus` (the SAT solver) installed 
on your machine, in a dedicated folder within this project.
To do so, run the following from the root folder of the project: 

```bash
bash src/utilities/installspartacus.sh src/utilities/`
```

If an error message similar to `make: *** [Makefile:4: spartacus] Error 127`
appears, it means that the MLton compiler needed to build spartacus is not 
installed. You can easily install it with your package manager (apt, pacman,
homebrew, etc.) or follow the [`official instructions`](https://github.com/mlton/mlton).

We are ready to reproduce the results of the article.

### Structure of the Project

This is the overall structure of the project.

```
root
├── data
│   ├── hybrid_check # LaTeX tikzpictures related to Fig. 4
│   ├── tables # serialized data related to Tab. 1 and 3
│   └── transformation_base # serialized transformation bases
├── driver
│   ├── hybrid_check.sh # run to fill logs/hybrid_check 
│   ├── make_sat_equiv_ent_tables.sh # run to fill data/tables + results/tables
│   └── make_transformation_bases.sh # run to fill data/transformation_base
├── logs
│   ├── hybrid_check # raw dump with execution times of spartacus and our check
│   └── transformation_base # logs deriving from driver/make_transformation_bases
├── results
│   ├── errors # .png, .pdf and .tex related to Fig. 3 and 5
│   ├── hybrid_check # tikzpictures for each potential subplot of Fig. 4
│   └── tables # .tex tables as in Tab. 1; can be composed to make Tab. 3
└── src
    ├── figures
    │   ├── table_summary_plot.jl # make Fig. 3 and 5; called from driver/make_sat_equiv_ent_tables
    │   ├── plot_hybrid_check_single.jl # make a single hybrid_check tikzpicture from logs/hybrid_check
    │   └── sat_equiv_ent_table.jl # make many tables similar to Tab. 1
    ├── utilities
    │   └── ... # spartacus, similarities, models generation, lazy check implementation
    ├── hybrid_check.jl # called from driver/hybrid_check
    ├── make_transformation_base.jl # called from driver/make_transformation_bases
    └── similarities_snippet.jl # scratchpad for computing similarities on the fly
```

`src` contains all the scripts needed to reproduce our results.

`drivers` contains the logic for automating the execution of multiple scripts.

`data` contains intermediate results and checkpoints, and can be ignored.

`results` contains all the final products produced by a script.

`logs` collects various monitoring prints forwarded by the experiments.

### Steps to Reproduce our Results

These are the exact steps for reproducing our experiments.

First of all, adjust the similarity thresholds in 
`drivers/make_many_transformation_bases` and execute it; we decided to search 
all the similarities between $0.6$ and $0.99$ with a step of $0.05$ (the last 
step is rounded down from $1.0$).

The folder `data/transformation_base` is created and filled with binary files 
shaped similarly to `adv_matrix_system_K_n_1000_smeasure_cosine_similarity_650.jls`.

The mentioned example indicates a boolean matrix having `n` rows and `n` models,
obtained by considering the cosine similarity with a threshold of `0.65` (and 
the logical system leveraged is `K`).

Similar file names can be leveraged for loading the exact generated formulae
(`adv_form`), models (`adv_emb`) or the number of generative trials at each step 
(`adv_iterations`).

Now, run:

```bash
julia --project=. -i src/plot_transformation_base_iterations.jl \
    --sim_min 0.60 \
    --sim_max 1.00 \
    --sim_step 0.05 \
    --sim_measure cosine \
    --size 1000
    --system K
```

to generate the cumulative sum of trials for each 
`adv_iterations_system_K_n_1000_cosine_similarity_X.jls`, with `X` 
between $0.6$ and $0.99$ and a step of $0.05$.

Finally, create the final table by running:

```bash
julia --project=. src/sat_quality_assessment.jl -t1
```

The flag `-t` regulates the number of threads. We suggest a high number, if 
possible.


### General Usage

Each script can be manually executed by following the instructions provided 
by the automatic helper:

```bash
julia src/script_name.jl --help
```

These are the calls you need to know. Note that sometimes a driver is called 
to orchestrate the spawn of many processes.

- Creation of a transformation base of size $1000 \times 1000$ and similarities 
ranging from $0.90$ to $0.99$: 

```bash
bash driver/make_many_transformatin_bases.sh
```

- Quantitative plots associated with the transformation base: 

```bash
julia --project=. src/plot_transformation_base_iterations.jl --sim_min 0.90 --sim_max 0.99 --sim_step 0.01 --size 1000`
```

