
"""
Switch case dispatching a specific similarity function.

The accepted `Symbol` or `Val` reflects the possible values considered across 
all experiments.

In particular, accepted values are: `:cosine`, `:manhattan`, `:euclid`, 
`:hamming`, `:jaccard`, `:sorensendice`, `:battacharyya`.
"""
function similarity(s::Symbol)
    return similarity(Val{s})
end

similarity(::Val{:cosine}) = cosine_similarity
similarity(::Val{:manhattan}) = manhattan_similarity
similarity(::Val{:euclid}) = euclid_similarity
similarity(::Val{:hamming}) = hamming_similarity
similarity(::Val{:jaccard}) = jaccard_similarity
similarity(::Val{:sorensendice}) = sorensendice_similarity
similarity(::Val{:battacharyya}) = battacharyya_similarity

# Implementations

"""
Cosine similarity between bitstrings.
"""
function cosine_similarity(a::Vector{Bool}, b::Vector{Bool})
    numerator = count(a .& b)
    # https://en.wikipedia.org/wiki/Cosine_similarity
    denominator = sqrt(count(a)) * sqrt(count(b))

    return numerator / denominator
end

"""
Manhattan similarity between bitstrings.
"""
function manhattan_similarity(a::Vector{Bool}, b::Vector{Bool})
     # sum of absolute differences
    _distance = count(a .⊻ b)      
    return 1 / (1 + _distance)
end

"""
Euclid similarity between bitstrings.
"""
function euclid_similarity(a::Vector{Bool}, b::Vector{Bool})
    throw(MethodError("Method not implemented yet"))
end

"""
Hamming similarity between bitstrings.
"""
function hamming_similarity(a::Vector{Bool}, b::Vector{Bool})
    throw(MethodError("Method not implemented yet"))
end

"""
Jaccard similarity between bitstrings.
"""
function jaccard_similarity(a::Vector{Bool}, b::Vector{Bool})
    throw(MethodError("Method not implemented yet"))
end

"""
Sørensen-Dice similarity between bitstrings.
"""
function sorensendice_similarity(a::Vector{Bool}, b::Vector{Bool})
    throw(MethodError("Method not implemented yet"))
end

"""
Battacharyya similarity between bitstrings.
"""
function battacharyya_similarity(a::Vector{Bool}, b::Vector{Bool})
    throw(MethodError("Method not implemented yet"))
end
