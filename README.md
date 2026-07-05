# SemanticEmbeddings.jl

Experiments for the submission to ICTCS2026.

### Setup

Install `julia 1.12` and run `julia --project=.` in this folder to open the 
Julia REPL. 

Then execute `] instantiate` to instantiate the environment.

You can exit the REPL by executing `exit()`.

Another important step is to have `spartacus` (the famous solver) installed 
on your machine. If it is not the case, execute 
`src/utilities/installspartacus.sh`.

### Structure of the Project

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

