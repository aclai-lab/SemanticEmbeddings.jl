# The similarity examples of the paper (tab:simexample): two pairs of formulae and
# their similarity in the similarity system induced by a transformation base. From the
# root of the project:
#   julia --project=. src/figures/similarity_examples.jl
# writes results/paper/table_similarity_examples.tex (K, σ = 0.6, 1024 models, as in
# the paper).
#
# In both pairs φ2 is written, as in the paper, after equivalence-preserving
# manipulations (double negations, De Morgan, → as ∨); the script also computes the
# similarity with the plain version of φ2 and checks that it is the same, since the
# similarity only depends on the truth values on the models of the base.

using Printf
using Serialization
using SoleLogics

include(joinpath(@__DIR__, "..", "utilities", "similarities.jl"))
include(joinpath(@__DIR__, "..", "utilities", "bitset_check.jl"))

# the representation base: logic, threshold and number of models (its first ones)
const SYSTEM = "K"
const SIGMA = 0.6
const SIZE = 1024

p, q, r, s, t = Atom.(["p", "q", "r", "s", "t"])
AP = [p, q, r, s, t]

file = joinpath("data", "transformation_base",
                "adv_emb_system_$(SYSTEM)_n_1100_smeasure_cosine_similarity_sthreshold_$(Int(round(SIGMA * 1000))).jls")
models = [BitsetModel(m, AP) for m in deserialize(file)[1:SIZE]]
println("$(SYSTEM), σ = $(SIGMA), $(length(models)) models")

"The embedding of φ: its truth value at the root of every model of the base."
embedding(φ) = (f = BitsetFormula(φ, AP); [bitset_check(f, m) for m in models])
similarity(φ1, φ2) = cosine_similarity(embedding(φ1), embedding(φ2))

# first pair: φ2 differs minimally from φ1 (q becomes q ∧ r)
φ1 = p ∧ □(q → t) ∧ ◊(◊(p ∧ ◊(q)))
φ2_plain = p ∧ □(q → t) ∧ ◊(◊(p ∧ ◊(q ∧ r)))
φ2 = ¬¬p ∧ ¬◊(q ∧ ¬t) ∧ ¬□(□(¬p ∨ □(q → ¬r)))

# second pair: φ2 is the negation of the plain φ2 above, manipulated as well
ψ2_plain = ¬p ∨ ¬□(q → t) ∨ ¬◊(◊(p ∧ ◊(q ∧ r)))
ψ2 = ¬(p ∧ □(¬q ∨ t)) ∨ □(¬◊(p ∧ ◊(q ∧ r)))

sim1, sim2 = similarity(φ1, φ2), similarity(φ1, ψ2)
sim1 == similarity(φ1, φ2_plain) || error("the manipulated φ2 of the first pair changes the similarity")
sim2 == similarity(φ1, ψ2_plain) || error("the manipulated φ2 of the second pair changes the similarity")
@printf("first pair: %.4f; second pair: %.4f\n", sim1, sim2)

tex = """
\\begin{tabular}{|c|c|c|}
\\hline
\$\\varphi_1\$  & \$\\varphi_2\$ & \$\\mathcal S_{for}(\\varphi_1,\\varphi_2)\$ \\\\
\\hline
\$p\\wedge\\Box(q\\rightarrow t)\\wedge\$   &\$\\neg\\neg p\\wedge\\neg\\Diamond(q\\wedge\\neg t)\\wedge\$  & \\multirow{2}{*}{$(@sprintf("%.2f", sim1))}\\\\
\$\\Diamond\\Diamond(p\\wedge\\Diamond q)\$ & \$\\neg\\Box\\Box(\\neg p\\vee\\Box(\\textcolor{purple}{q\\rightarrow\\neg r}))\$&  \\\\
\\hline
\$p\\wedge\\Box(q\\rightarrow t)\\wedge\$   &\$\\neg(p\\wedge\\Box(\\neg q\\vee t))\\vee\$  & \\multirow{2}{*}{$(@sprintf("%.2f", sim2))}\\\\
\$\\Diamond\\Diamond(p\\wedge\\Diamond q)\$ & \$\\Box\\neg\\Diamond(p\\wedge\\Diamond(\\textcolor{purple}{q\\wedge r}))\$& \\\\
\\hline
\\end{tabular}
"""
mkpath(joinpath("results", "paper"))
out = joinpath("results", "paper", "table_similarity_examples.tex")
write(out, tex)
println("saved $(out)")
