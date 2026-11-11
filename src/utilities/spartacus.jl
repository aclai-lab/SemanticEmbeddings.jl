using UUIDs
using SoleLogics: Atom, BooleanTruth, SyntaxBranch

isspartacusinstalled() = isfile(joinpath(@__DIR__, "spartacus/spartacus"))

function installspartacus()
    if !isspartacusinstalled()
        println("Installing Spartacus")
        run(`sh $(joinpath(@__DIR__, "install_spartacus.sh")) $(@__DIR__)`)
    end
end

function soletospartacus(φ::Union{Atom,BooleanTruth,SyntaxBranch})
    s = syntaxstring(φ)
    r = Vector{Char}()
    for c in s
        if c == '¬'
            push!(r, '~')
        elseif c == '∧'
            push!(r, '&')
        elseif c == '∨'
            push!(r, '|')
        elseif c == '→'
            push!(r, '-', '>')
        elseif c == '◊'
            push!(r, '<', 'a', '>')
        elseif c == '□'
            push!(r, '[', 'a', ']')
        elseif c == '⊤'
            push!(r, '1')
        elseif c == '⊥'
            push!(r, '0')
        else
            push!(r, c)
        end
    end
    return String(r)
end

function ssat(
    φ::Union{Atom,BooleanTruth,SyntaxBranch};
    timeout::Union{Nothing,Int}=nothing,
    system::Symbol=:K,
)
    b = IOBuffer()
    s = joinpath(@__DIR__, "spartacus/spartacus")
    uuid = UUIDs.uuid4()
    filepath = "$(tempdir())/temp$uuid"
    touch(filepath)
    open(filepath, "w") do file
        write(file, soletospartacus(φ))
    end

    cmd = `$s --file="$filepath"`

    # update the cmd (properties at the end) depending on the logical system
    if system == :K4
        cmd = `$cmd --transitive`
    elseif system == :T
        cmd = `$cmd --reflexive`
    elseif system == :S4
        cmd = `$cmd --reflexive --transitive`
    else
        # the good old :K; do nothing, cmd is already good
    end

    if isnothing(timeout)
        # run(pipeline(`$s --file="$filepath"`; stdout=b))
        run(pipeline(cmd; stdout=b))
        r = take!(b)
    else
        cmd = `$cmd --timeout=$timeout`
        run(pipeline(cmd; stdout=b))
        r = take!(b)
        if r[(lastindex(r) - 7):lastindex(r)] ==
            UInt8[0x54, 0x69, 0x6d, 0x65, 0x6f, 0x75, 0x74, 0x0a]
            @warn "Timeout\n"
            return nothing  # timeout
        end
    end
    rm(filepath)
    return r[(lastindex(r) - 12):lastindex(r)] == UInt8[
        0x0a,
        0x73,
        0x61,
        0x74,
        0x69,
        0x73,
        0x66,
        0x69,
        0x61,
        0x62,
        0x6c,
        0x65,
        0x0a,
    ]
end

function sunsat(φ::Union{Atom,BooleanTruth,SyntaxBranch}; system::Symbol=:K)
    return !ssat(φ; system=system)
end

function sval(φ::Union{Atom,BooleanTruth,SyntaxBranch}; system::Symbol=:K)
    return sunsat(¬(φ); system=system)
end
function sunval(φ::Union{Atom,BooleanTruth,SyntaxBranch}; system::Symbol=:K)
    return !sval(φ; system=system)
end

function seqv(
    φ::Union{Atom,BooleanTruth,SyntaxBranch},
    ψ::Union{Atom,BooleanTruth,SyntaxBranch};
    system::Symbol=:K,
)
    return sval(∧(→(φ, ψ), →(ψ, φ)); system=system)
end  # φ <=> ψ
function sent(
    φ::Union{Atom,BooleanTruth,SyntaxBranch},
    ψ::Union{Atom,BooleanTruth,SyntaxBranch};
    system::Symbol=:K,
)
    return sval(→(φ, ψ); system=system)
end  # φ => ψ

"""
Run Spartacus on `φ` and parse its own report: the answer (`true`, `false`, or
`nothing` on timeout), the internal total time in seconds (millisecond
resolution), the number of branches and of rule applications (0 when Spartacus
solves the problem before searching), and the wall-clock time of the call.
"""
function spartacus_stats(φ; system::Symbol=:K, timeout::Int=60)
    exe = joinpath(@__DIR__, "spartacus", "spartacus")
    cmd = `$exe --formula=$(soletospartacus(φ)) --timeout=$timeout`
    if system == :K4
        cmd = `$cmd --transitive`
    elseif system == :T
        cmd = `$cmd --reflexive`
    elseif system == :S4
        cmd = `$cmd --reflexive --transitive`
    end

    t0 = time_ns()
    out = read(cmd, String)
    wall = (time_ns() - t0) / 1e9

    field(name) = (m = match(Regex("$(name):\\s*([0-9.]+)"), out);
                   isnothing(m) ? 0.0 : parse(Float64, m[1]))
    last = strip(split(strip(out), '\n')[end])
    answer = last == "satisfiable" ? true : last == "unsatisfiable" ? false : nothing

    return (; answer, internal=field("Total time"), branches=Int(field("#Branches")),
            rules=Int(field("#Rule applications")), wall)
end
