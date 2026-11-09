
"""
Switch case dispatching a specific similarity function.

The accepted `Symbol` or `Val` reflects the possible values considered across 
all experiments.

In particular, accepted values are: `:cosine`, `:pmcosine`, `:manhattan`, `:euclid`, 
`:hamming`, `:jaccard`, `:sorensendice`, `:bhattacharyya`.
"""
function similarity(s::Symbol)
    return similarity(Val(s))
end

similarity(::Val{:cosine}) = cosine_similarity
similarity(::Val{:pmcosine}) = pmcosine_similarity
similarity(::Val{:manhattan}) = manhattan_similarity
similarity(::Val{:euclid}) = euclid_similarity
similarity(::Val{:hamming}) = hamming_similarity
similarity(::Val{:jaccard}) = jaccard_similarity
similarity(::Val{:sorensendice}) = sorensendice_similarity
similarity(::Val{:bhattacharyya}) = bhattacharyya_similarity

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
Absolute cosine similarity between bitstrings, read on the +1/-1 encoding
(true = +1, false = -1): |agreements - disagreements| / length.

Agreeing on false counts as much as agreeing on true, and a bitstring and its
complement (e.g., a formula and its negation) have similarity 1. It is the
pairwise counterpart of `:pmcosine` in `column_similarities`.
"""
function pmcosine_similarity(a::Vector{Bool}, b::Vector{Bool})
    isempty(a) && return 1.0
    agreements = zero(Int64)

    @inbounds @simd for i in eachindex(a, b)
        agreements += a[i] == b[i]
    end

    return abs(2 * agreements - length(a)) / length(a)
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

    distance = distance / length(a) # normalized distance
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

    distance = distance / length(a) # normalized distance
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

    distance = distance / length(a)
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
Consider the number of overlapping ones and return its negative logarithm.

See [Wikipedia](https://en.wikipedia.org/wiki/Bhattacharyya_distance).
"""
function bhattacharyya_similarity(a::Vector{Bool}, b::Vector{Bool})
    # the formula should depend on a factor BC(P,Q) = \sum_x sqrt(P(x) Q(x))
    # we have p_a_one * p_b_one + (1-p_a_one) * (1-p_b_one)
    sum_a = zero(Int64)
    sum_b = zero(Int64)

    n = length(a)

    @boundscheck @simd for i in eachindex(a, b)
        sum_a += a[i]
        sum_b += b[i]
    end

    # probability of being one
    p = sum_a / n
    q = sum_b / n
    bc = sqrt(p * q) + sqrt((1 - p) * (1 - q))

    # the similarity is 0 in this edge case:
    # 1 / (1 + (-log2(0.0)))
    # julia uses Inf to represent -log2(0), but here it is not problematic
    return 1 / (1 + (-log2(bc)))
end
