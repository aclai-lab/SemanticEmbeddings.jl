# SemanticEmbeddings.jl

Experiments for reproducing the results of "Formula Similarity in Modal Logic: a Semantic Notion (AAAI 2027).

### Setup

First of all, install the Julia programming language by running the following,
on macOS or Linux systems:

```
curl -fsSL https://install.julialang.org | sh
```

If running Windows, or in case of any problem, you can follow the
[official documentation](https://julialang.org/downloads/).

The repository pins its exact environment in `Manifest.toml` (Julia 1.12.5): the
serialized files in `data/` can only be read back with the same package versions.
To ensure that the proper Julia version is set, run:

```
juliaup add 1.12.5
juliaup default 1.12.5
```

Then, from the root of the project, install the dependencies:

```
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

You also need to have the modal logic prover `spartacus` installed.
To install it, you can follow the [official instructions](https://www.ps.uni-saarland.de/spartacus/) or run the following utility from the root folder of the project:

```bash
bash src/utilities/installspartacus.sh src/utilities/
```

If an error message similar to `make: *** [Makefile:4: spartacus] Error 127`
appears, it means that the MLton compiler needed to build spartacus is not
installed. You can easily install it with your package manager (apt, pacman,
homebrew, etc.) or follow the [`official instructions`](https://github.com/mlton/mlton).

### Reproducing the paper

The transformation bases are in the repository (`data/transformation_base`, see
below), so every table and figure of the paper can be reproduced with one command,
from the root of the project:

```bash
bash driver/reproduce_paper.sh
```

It writes the files the article `\input`s into `results/paper`:

| file in `results/paper` | in the paper |
|---|---|
| `table1_errors.tex` | Table 1: errors in $10^4$ trials, bases of $2^7$, $2^9$ and $2^{10}$ models |
| `table_appendix_errors.tex` | the same for every size from $2^3$ to $2^{10}$ (extended material) |
| `fig3_errors_sigma_0.9.tex` | Fig. 3: errors against the size of the base with $\sigma = 0.9$ |
| `fig_appendix_errors.tex` | the same for $\sigma \in \{0.6, 0.7, 0.8, 0.9, 0.95, 0.99\}$ (extended material) |
| `fig4_race_sigma_0.9.tex` | Fig. 4: hybrid check versus Spartacus |
| `fig_similarities_boxplot.tex` | Fig. 5: the similarity box plot |

The four steps of the driver can also be run one by one:

```bash
# 1. the error tables in data/tables, for 18 sizes from 8 to 1024 models
# (18 jobs of 4 threads in parallel)
bash driver/make_sat_equiv_ent_tables.sh

# 2. Table 1, Fig. 3 and their versions in the extended material, from the newest tables
julia --project=. src/figures/paper_tables.jl
julia --project=. src/figures/table_summary_plot.jl

# 3. Fig. 4: the race (S4 satisfiability, T equivalence, K4 entailment; 32 models,
#    sigma 0.9, heights 1 to 30, 10^4 pairs per height), then the figure
bash driver/race.sh
julia --project=. src/race/race_figure.jl

# 4. Fig. 5: the box plot
#    (K, sigma 0.9, 1024 models)
julia --project=. -t 16 src/perturbations.jl
```

### The transformation bases

`data/transformation_base` holds, for every logic (K, K4, T, S4) and threshold
$\sigma$ (0.6, 0.7, 0.8, 0.9, 0.92, 0.94, 0.95, 0.96, 0.98, 0.99), the models and
the formulae of the final base of Algorithm 1, with 1100 pairs:

```
adv_emb_system_K_n_1100_smeasure_cosine_similarity_sthreshold_900.jls   # the 1100 Kripke models
adv_form_system_K_n_1100_smeasure_cosine_similarity_sthreshold_900.jls  # the 1100 formulae
```

The threshold is written in thousandths (`900` is $\sigma = 0.9$) and each file 
can be read back with `Serialization.deserialize`. Here, we generate more models
than necessary ($n=1100$) but, later, we always keep at most the first 1024.

You can optionally regenerate the bases with the following command; we suggest
atleast 20 GB of RAM and 40 cores to run everything in parallel at full speed.

```bash
bash driver/make_transformation_bases.sh
```

Besides the final bases, this writes checkpoints every 100 pairs (`_n_100_`, ...,
`_n_1000_`), the Boolean matrix of the base (`adv_matrix_`) and the number of
attempts needed at each step (`adv_iterations_`), but we don't provide these
checkpoints. 

### Structure of the project

```
root
├── data
│   ├── race_cache # Spartacus's answers and times in the race (not in git)
│   ├── tables # serialized error tables (Tab. 1, Fig. 3)
│   └── transformation_base # the transformation bases
├── deprecated # old code no longer used and experiments
├── driver
│   ├── make_sat_equiv_ent_tables.sh # fills data/tables
│   ├── make_transformation_bases.sh # fills data/transformation_base
│   ├── race.sh # fills the three panels of Fig. 4
│   └── reproduce_paper.sh # every table and figure is saved into results/paper
├── logs # one log per base, table and race panel
├── results
│   ├── paper # files that can be plugged-in in latex via \input
│   ├── race # contains one CSV per panel for each subplot of Fig. 4
│   └── tables # one LaTeX table per size, with every threshold
└── src
    ├── figures
    │   ├── paper_tables.jl # Table 1 and the table in the appendix
    │   ├── sat_equiv_ent_table.jl # the error table of one base size
    │   └── table_summary_plot.jl # Fig. 3 and the grid in the appendix
    ├── race
    │   ├── check.jl # Spartacus is called with the frame conditions of each logic
    │   ├── race.jl # the race of one panel
    │   ├── race_figure.jl # Fig. 4
    │   └── spartacus_timed.jl # Spartacus with the frame conditions, timed by its own clock
    ├── utilities
    │   ├── bitset_check.jl # the model checker
    │   ├── error_tables.jl # reading the error tables
    │   └── ... # Spartacus, similarities, models and formulae generation
    ├── make_transformation_base.jl # Algorithm 1
    └── perturbations.jl # the box plot
```
