# SemanticEmbeddings.jl

Experiments for the submission to AAAI2026

### How to reproduce our results

TODO: here, associate each figure or table with the corresponding command.

Something similar to below.

- Transformation base with $\sigma \leq t$, $t \in \{0.99, 0.98, \ldots, 0.90\}$
```bash
julia --project=. make_transformation_base.jl --modaldepth 10 --height 20 --size 1000 --logic K
```

Note how the name of each script should be self-contained.
