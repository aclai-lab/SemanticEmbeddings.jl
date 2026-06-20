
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
    numerator = zero(Int64)
    sum_a = zero(Int64)
    sum_b = zero(Int64)

    @inbounds @simd for i in eachindex(a, b)
        _current_a = a[i]
        _current_b = b[i]

        numerator += _current_a & _current_b
        sum_a += a[i]
        sum_b += b[i]
    end

    return numerator / (sqrt(sum_a) * sqrt(sum_b))

    # Shorter and prettier code, but allocating the length of a and b
    #
    # https://en.wikipedia.org/wiki/Cosine_similarity
    # numerator = count(a .& b)
    # denominator = sqrt(count(a)) * sqrt(count(b))
    # return numerator / denominator
end

"""
Manhattan similarity between bitstrings.
"""
function manhattan_similarity(a::Vector{Bool}, b::Vector{Bool})
    distance = zero(Int)

    # xor with no allocations;
    # summing pairwise xors is like summing all the absolute differences
    @inbounds @simd for i in eachindex(a, b)
        distance += a[i] != b[i]
    end

    return 1 / (1 + distance)
end

"""
Euclid similarity between bitstrings.
"""
function euclid_similarity(a::Vector{Bool}, b::Vector{Bool})
    distance = zero(Int)

    # xor with no allocations;
    # summing pairwise xors is like summing all the absolute differences
    @inbounds @simd for i in eachindex(a, b)
        distance += a[i] != b[i]
    end

    return 1 / (1 + sqrt(distance))
end

"""
Hamming similarity between bitstrings.
"""
function hamming_similarity(a::Vector{Bool}, b::Vector{Bool})
    distance = zero(Int64)

    @inbounds @simd for i in eachindex(a, b)
        distance += a[i] != b[i]
    end

    return 1 / (1 + distance)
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
