# Code for checking that spartacus is called properly: with the frame conditions of
# each logic, a formula valid in that logic has an unsatisfiable negation.
#
# julia --project=. src/race/check.jl

using SoleLogics
include(joinpath(@__DIR__, "spartacus_timed.jl"))

println("Spartacus per logic (valid formulae have an unsatisfiable negation)")
p = Atom("p")
cases = [(□(p) → p, (:T, :S4)), (□(p) → □(□(p)), (:K4, :S4)), (□(p) → ◊(p), (:T, :S4))]
for (φ, validin) in cases, system in (:K, :K4, :T, :S4)
    valid = spartacus_run(¬φ; system, timeout=10).answer === false
    expected = system in validin
    println("   $(rpad(syntaxstring(φ), 14)) in $(rpad(system, 3)): $(valid ? "valid  " : "invalid")",
            valid == expected ? "" : "   <-- WRONG")
end
