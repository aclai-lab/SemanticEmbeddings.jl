
"""
Switch case dispatching a specific similarity function.

The accepted `Symbol` or `Val` reflects the possible values considered across 
all experiments.

In particular, accepted values are: `:cosine`, `:manhattan`, `:euclid`, 
`:hamming`, `:jaccard`, `:sorensendice`, `:battacharyya`.
"""
function similarity(s::Symbol)
    return similarity(Val(s))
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

See [Wikipedia](https://en.wikipedia.org/wiki/Hamming_distance).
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

    # beware of the denominator;
    # in this edge case, vectors are both zeros or ones, or they are opposites
    if sum_a == 0 || sum_b == 0
        return (sum_a == 0 && sum_b == 0) ? 1.0 : 0.0
    end

    return numerator / (sqrt(sum_a) * sqrt(sum_b))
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

See [Wikipedia](https://en.wikipedia.org/wiki/Hamming_distance).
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

See [the IBM reference](https://www.ibm.com/think/topics/jaccard-similarity).
"""
function jaccard_similarity(a::Vector{Bool}, b::Vector{Bool})
    _intersection = zero(Int64)
    _union = zero(Int64)

    @boundscheck @simd for i in eachindex(a, b)
        _intersection += a[i] & b[i]
        _union += a[i] | b[i]
    end

    if _union == 0
        return 1.0
    else
        return _intersection / _union
    end
end

"""
Sørensen-Dice similarity between bitstrings.

See [Wikipedia](https://en.wikipedia.org/wiki/Dice-S%C3%B8rensen_coefficient).
"""
function sorensendice_similarity(a::Vector{Bool}, b::Vector{Bool})
    sum_a = zero(Int64)
    sum_b = zero(Int64)
    _intersection = zero(Int64)
    _union = zero(Int64)

    @boundscheck @simd for i in eachindex(a, b)
        sum_a += a[i]
        sum_b += b[i]
        _intersection += a[i] & b[i]
        _union += a[i] | b[i]
    end

    if _union == 0
        return 1.0
    else
        return (2 * _intersection) / (sum_a + sum_b)
    end
end

"""
Battacharyya similarity between bitstrings.

See [Wikipedia](https://en.wikipedia.org/wiki/Bhattacharyya_distance).

TODO: this aims to be a similarity between distributions...
@morris: I am not convinced about exploiting this measure.
"""
function battacharyya_similarity(a::Vector{Bool}, b::Vector{Bool})
    throw(MethodError("Method not implemented yet"))
end
