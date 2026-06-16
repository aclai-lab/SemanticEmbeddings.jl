# SemanticEmbeddings.jl

Experiments for the submission to AAAI2026

### Setup

Install `julia 1.12` and run `julia --project=.` in this folder to open the 
Julia REPL. 

Then execute `] instantiate` to instantiate the environment.

You can exit the REPL by executing `exit()`.

### Structure

`src` contains all the scripts needed to reproduce our results.

`drivers` contains the logic for automating the execution of multiple scripts.

`data` contains intermediate results and checkpoints, and can be ignored.

`results` contains all the final products produced by a script.

### How to reproduce our results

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
bash driver/make_many_transformatin_bases.sh`
```

- Quantitative plots associated with the transformation base: 

```bash
julia --project=. src/plot_transformation_base_iterations.jl --sim_min 0.90 --sim_max 0.99 --sim_step 0.01 --size 1000`
```


### Work in progress

- each figure/table should be associated with the corresponding command 

- e.g., "Create a transformation base with $\sigma \leq t$, $t \in \{0.99, 0.98, \ldots, 0.90\}$":
```bash
julia --project=. make_transformation_base.jl --modaldepth 10 --height 20 --size 1000 --logic K
```

- the name of each script should be self-contained.
