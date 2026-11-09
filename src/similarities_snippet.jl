# README
# # This file encodes the human-driven similarity evaluation of the article.
# Use this file as a copy-paste scratchpad to calculate the similarity 
# between two hardcoded formulae.

using Base.Threads

using Serialization
using Statistics
using StatsBase
using StatsPlots
using PGFPlotsX
using Random

using SoleLogics
using SoleReasoners

pgfplotsx()

# similarity measure of the embedding: SIMMEASURE=pmcosine julia ... to change it
SIMMEASURE = Symbol(get(ENV, "SIMMEASURE", "cosine"))

models = deserialize(
    "data/transformation_base/adv_emb_system_K_n_1100_smeasure_cosine_similarity_sthreshold_600.jls",
)[1:1024]

p, q, r, s, t = Atom.(["p", "q", "r", "s", "t"])
AP = [p, q, r, s, t]
ROOT_WORLD = SoleLogics.World(1)

include("src/utilities/lazy_check.jl")
include("src/utilities/similarities.jl")

# first pair
# obfuscated means that redundant negations are injected
φ11 = p ∧ □(q → t) ∧ ◊(◊(p ∧ ◊(q)))
φ12 = p ∧ □(q → t) ∧ ◊(◊(p ∧ ◊(q ∧ r)))
# → is rewritten as ∨, then De Morgan is applied to obtain ∧
φ12_obfuscated = ¬¬p ∧ ¬◊(q ∧ ¬t) ∧ ¬□(□(¬p ∨ □(q → ¬r)))

# boolean values
b11 = map(m -> check(LazyCheckAlgorithm(), φ11, m, ROOT_WORLD), models)
b12 = map(m -> check(LazyCheckAlgorithm(), φ12, m, ROOT_WORLD), models)

sim11 = similarity(SIMMEASURE)(b11, b12)

# second pair

φ21 = p ∧ □(q → t) ∧ ◊(◊(p ∧ ◊(q)))
φ22 = ¬p ∨ ¬□(q → t) ∨ ¬◊(◊(p ∧ ◊(q ∧ r)))

b21 = map(m -> check(LazyCheckAlgorithm(), φ21, m, ROOT_WORLD), models)
b22 = map(m -> check(LazyCheckAlgorithm(), φ22, m, ROOT_WORLD), models)

sim21 = similarity(SIMMEASURE)(b21, b22)

