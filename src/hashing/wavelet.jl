# Wavelet hash (whash), following python `imagehash.whash` with the Haar wavelet.

"""
    _haar_dwt2(x) -> (LL, (LH, HL, HH))

One level of the orthonormal 2-D Haar wavelet transform of a matrix with even
dimensions. `LL` is the approximation (low-pass in both directions), `LH`, `HL`
and `HH` are the horizontal, vertical and diagonal details.
"""
function _haar_dwt2(x::AbstractMatrix{T}) where {T<:AbstractFloat}
    iseven(size(x, 1)) && iseven(size(x, 2)) ||
        throw(ArgumentError("Haar DWT requires even dimensions, got $(size(x))"))
    a = @view x[1:2:end, 1:2:end]
    b = @view x[1:2:end, 2:2:end]
    c = @view x[2:2:end, 1:2:end]
    d = @view x[2:2:end, 2:2:end]
    LL = @. (a + b + c + d) / 2
    LH = @. (a + b - c - d) / 2
    HL = @. (a - b + c - d) / 2
    HH = @. (a - b - c + d) / 2
    return LL, (LH, HL, HH)
end

"""
    _haar_idwt2(LL, (LH, HL, HH)) -> Matrix

Inverse of [`_haar_dwt2`](@ref).
"""
function _haar_idwt2(LL::AbstractMatrix{T}, details) where {T<:AbstractFloat}
    LH, HL, HH = details
    m, n = size(LL)
    x = Matrix{T}(undef, 2m, 2n)
    @. x[1:2:end, 1:2:end] = (LL + LH + HL + HH) / 2
    @. x[1:2:end, 2:2:end] = (LL + LH - HL - HH) / 2
    @. x[2:2:end, 1:2:end] = (LL - LH + HL - HH) / 2
    @. x[2:2:end, 2:2:end] = (LL - LH - HL + HH) / 2
    return x
end

"""
    _haar_wavedec2(x, levels) -> (LL, details)

Multilevel Haar decomposition. `details[k]` holds the `(LH, HL, HH)` subbands of level
`k` (`k = 1` is the finest level) and `LL` is the approximation at level `levels`.
"""
function _haar_wavedec2(x::AbstractMatrix{T}, levels::Int) where {T<:AbstractFloat}
    LL = Matrix{T}(x)
    details = Vector{NTuple{3,Matrix{T}}}()
    for _ in 1:levels
        LL, d = _haar_dwt2(LL)
        push!(details, d)
    end
    return LL, details
end

"""
    _haar_waverec2(LL, details) -> Matrix

Inverse of [`_haar_wavedec2`](@ref).
"""
function _haar_waverec2(LL::AbstractMatrix{T}, details) where {T<:AbstractFloat}
    x = Matrix{T}(LL)
    for d in Iterators.reverse(details)
        x = _haar_idwt2(x, d)
    end
    return x
end

"""
    _wavelet_preprocess(image, n_size_side; image_scale=nothing, remove_max_haar_ll=true)

Returns `(pixels, dwt_level)`: the grayscale image resized to `image_scale x image_scale`
(by default the largest power of 2 not larger than the smallest image side), with the
coarsest Haar approximation removed if `remove_max_haar_ll`, and the number of DWT
levels needed to reach an `n_size_side x n_size_side` approximation.
"""
function _wavelet_preprocess(image, n_size_side::Int; image_scale::Union{Nothing,Int}=nothing,
                             remove_max_haar_ll::Bool=true)
    ispow2(n_size_side) || throw(ArgumentError("n_size_side must be a power of 2, got $n_size_side"))
    if isnothing(image_scale)
        natural_scale = prevpow(2, minimum(size(image)))
        image_scale = max(natural_scale, n_size_side)
    else
        ispow2(image_scale) || throw(ArgumentError("image_scale must be a power of 2, got $image_scale"))
        image_scale >= n_size_side || throw(ArgumentError("image_scale must be >= n_size_side"))
    end
    ll_max_level = trailing_zeros(image_scale)       # log2(image_scale)
    dwt_level = ll_max_level - trailing_zeros(n_size_side)

    pixels = Float64.(_preprocess_image(image, image_scale))
    if remove_max_haar_ll && ll_max_level > 0
        LL, details = _haar_wavedec2(pixels, ll_max_level)
        pixels = _haar_waverec2(zero(LL), details)
    end
    return pixels, dwt_level
end

"""
    wavelet_mathash(image, n_size_side::Int=8; image_scale=nothing, remove_max_haar_ll=true) -> BitMatrix

Wavelet hash as a `n_size_side x n_size_side` `BitMatrix`: entry `k` is `1` if the
Haar approximation (LL) coefficient `k` is larger than the median of all LL coefficients.

- `n_size_side`: side of the hash matrix, must be a power of 2.
- `image_scale`: side the image is resized to before the DWT (power of 2). Defaults to
  the largest power of 2 not larger than the smallest image side.
- `remove_max_haar_ll`: remove the coarsest approximation (the global mean) before hashing.
"""
function wavelet_mathash(image, n_size_side::Int=8; image_scale::Union{Nothing,Int}=nothing,
                         remove_max_haar_ll::Bool=true)
    pixels, dwt_level = _wavelet_preprocess(image, n_size_side; image_scale, remove_max_haar_ll)
    LL, _ = _haar_wavedec2(pixels, dwt_level)
    return LL .> median(LL)
end

"""
    wavelet_hash(image, n_size_side::Int=8; image_scale=nothing, remove_max_haar_ll=true)

Wavelet hash packed into an integer (`UInt64` for the default 8x8 hash). See
[`wavelet_mathash`](@ref) for the arguments.
"""
function wavelet_hash(image, n_size_side::Int=8; image_scale::Union{Nothing,Int}=nothing,
                      remove_max_haar_ll::Bool=true)
    bits = wavelet_mathash(image, n_size_side; image_scale, remove_max_haar_ll)
    z = init_hash_container(length(bits))
    for b in bits
        z = (z << 1) | b
    end
    return z
end
