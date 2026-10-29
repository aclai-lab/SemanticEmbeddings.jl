# SemanticEmbeddings.jl

Experiments for the submission to AAAI2027.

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
juliaup add 1.12
juliaup default 1.12
```

Now, open a terminal within this folder and run `julia --project=.` to open the 
Julia REPL (the interactive command line called `read-eval-print loop` in the 
jargon). 

Digit `] instantiate` in the REPL, and press Enter to instantiate the 
environment; note that inserting the character `]` in the REPL is exactly the
trigger for entering a special menù and manage the dependencies of the project.

You can exit the REPL by entering backspace, thus exiting the `]`, and executing
the command `exit()`.

Another important step is to have `spartacus` (the SAT solver) installed 
on your machine, in a dedicated folder within this project.
To do so, run the following from the root folder of the project: 

```bash
bash src/utilities/installspartacus.sh src/utilities/
```

If an error message similar to `make: *** [Makefile:4: spartacus] Error 127`
appears, it means that the MLton compiler needed to build spartacus is not 
installed. You can easily install it with your package manager (apt, pacman,
homebrew, etc.) or follow the [`official instructions`](https://github.com/mlton/mlton).

We are ready to reproduce the results of the article.

### Structure of the Project

This is the overall structure of the project.
The scripts in the `src` folder can be used to generate every figure, but we 
suggest to launch them via the three drivers we provide (see the next section).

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
│   ├── similarities # tikpicture for Fig. 6
│   └── tables # .tex tables as in Tab. 1; can be composed to make Tab. 3
└── src
    ├── figures
    │   ├── table_summary_plot.jl # make Fig. 3 and 5; called from driver/make_sat_equiv_ent_tables
    │   ├── plot_hybrid_check_single.jl # make a single hybrid_check tikzpicture from logs/hybrid_check
    │   └── sat_equiv_ent_table.jl # make many tables similar to Tab. 1
    ├── utilities
    │   ├── merge_tables.jl # merge many tables from results/tables into the one in the appendix
    │   └── ... # spartacus, similarities, models generation, lazy check implementation
    ├── hybrid_check.jl # called from driver/hybrid_check
    ├── make_transformation_base.jl # called from driver/make_transformation_bases
    ├── perturbations.jl # call this to fill `results/similarities`, obtaining Fig. 6
    └── similarities_snippet.jl # scratchpad for computing similarities on the fly
```

### Steps to Reproduce our Results

First, we need to generate a transformation base. 

Since this step is computationally costly, we provide the serialized results 
in `data/transformation_base`; hence, this step is optional.

In any case, our results can be reproduced by running `bash driver/make_transformation_bases.sh`;
we suggest doing so with at least 20 gigabytes of free RAM. 
The execution time on modern commodity hardware ranges between 30 minutes and 
three hours.

Executing the driver above fills the folder `data/transformation_base` with 
many binary files shaped as follows:

```
adv_emb_system_K_n_1100_smeasure_cosine_similarity_sthreshold_990.jls
```

The filename above means that the `.jls` file can be deserialized to obtain the
1100 Kripke models associated with the logical system K, the cosine similarity
measure, and the sigma threshold 0.99.

Other files are generated, starting with `adv_form`, `adv_matrix` and `adv_iterations`;
they are dumps related to the formulae generated in the process of creating the 
transformation base, the final boolean matrix and the number of iterations needed
at each step to insert a new (formula, model) pair.

Now, `bash driver/make_sat_equiv_ent_tables.sh` can be optionally run 
to fill the `data/tables` folder; we already provide our serialized files.

Apart from the serialized files in `data/tables`, running the driver above fills 
the `results/tables` folder with a series of LaTeX tables similar to Tab. 1.
You can aggregate them together to compose the table in the appendix with
`src/utilities/merge_tables.jl`: paste the names of the `.tex` files to merge
in the `tablenames` collection at the top of the file (they are looked up in
`results/tables`, and their order is preserved), then run
`julia src/utilities/merge_tables.jl`.

Each file becomes a group of rows, labelled with the size read from the
`_size_<n>_` part of its name; the merged table is printed and saved as
`results/tables/sat_eqv_ent_table_aggregated_<timestamp>.tex`.
All the files must have the same sections and columns.

Now, we can reproduce Fig. 3 and 5 by running `julia --project=. src/figures/table_summary_plot.jl`.
To do so, we need to isolate the `.jls` files associated with the tables you 
want to plot, and place them in the `tablenames` collection at the top of the Julia file.
We already provide a functioning example, leveraging the `.jls` file we obtained
from the previous step.

Finally, run `julia --project=. src/figures/table_summary_plot.jl` to populate
`results/errors` with the `.tex` files associated with Fig. 3 (`errors_matrix_sigma_0.6`) 
and 5 (`errors_matrix`).

At this point, run `bash driver/hybrid_check.sh` to benchmark the performance of
spartacus model checker against our strategy on various configurations.

Note that this step is computationally intensive, and we already provide the 
artifacts necessary to continue the tutorial in the `logs/hybrid_check` folder.

The driver tries to execute many parameterizations in parallel, in groups 
separated by a `wait` directive; the user should adjust the number of 
parameterizations tested in each group, following the instructions at the top 
of the driver file.

By default, the following combinations are tested:
- every system (K, K4, T, S),
- 10 000 formulae,
- two sigma values (0.6 and 0.99),
- the sizes 8, 16, 32, 64 and 128 of the transformation base.

After the computation finishes, you can run 
`julia --project=. src/figures/plot_hybrid_check_single.jl` to generate every 
individual tikzpicture of Fig. 4; the system, size, and sigma
threshold are set in the header of the file, while the three corresponding 
tikzpictures (1 for each problem) are written in `results/hybrid_check`.

Fig. 6 in the appendix can be generated by simply running
`julia --project=. -tX src/perturbations.jl`, replacing X with the number of 
threads to leverage. 

The resulting plot, is saved at `results/similarities/similarity_boxplot.tex`.

### Additional Notes

The generated graphical artifacts are styled slightly differently from the ones
proposed in the article. Aspects such as size, colors, marks, or the scale on the 
y-axis are sometimes manually adjusted in the version embedded in the article.
