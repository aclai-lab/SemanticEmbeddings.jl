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

Each script can be used by following the instructions provided by the helper,
running the following:

```bash
julia src/script_name.jl --help
```

The following are the specific script calls the authors executed.

---

TODO: here, associate each figure or table with the corresponding command.

Something similar to below.

- Transformation base with $\sigma \leq t$, $t \in \{0.99, 0.98, \ldots, 0.90\}$
```bash
julia --project=. make_transformation_base.jl --modaldepth 10 --height 20 --size 1000 --logic K
```

Note how the name of each script should be self-contained.
