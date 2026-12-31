"""
    _perceptual_dct_lowfreq(image, n_size_side, n_size_side_preprocess)

Resize `image` to `n_size_side_preprocess × n_size_side_preprocess` grayscale, compute its
2D DCT-II and return the top-left `n_size_side × n_size_side` (low frequency) block.
"""
function _perceptual_dct_lowfreq(image, n_size_side::Int, n_size_side_preprocess::Int)
    n_size_side_preprocess >= n_size_side ||
        throw(ArgumentError("n_size_side_preprocess must be >= n_size_side"))
    img_resized_gray = _preprocess_image(image, n_size_side_preprocess)
    dct_image = dct(Float32.(channelview(img_resized_gray)))
    return dct_image[1:n_size_side, 1:n_size_side]
end

"""
    perceptual_mathash(image, n_size_side=8; n_size_side_preprocess=4*n_size_side)

Return the perceptual hash as a `BitMatrix` of size `(n_size_side, n_size_side)`.

Bit `k` is `1` when the `k`-th low frequency DCT coefficient is above the median of the
`n_size_side × n_size_side` low frequency block.
"""
function perceptual_mathash(image, n_size_side::Int = 8; n_size_side_preprocess::Int = 4 * n_size_side)
    dct_lowfreq = _perceptual_dct_lowfreq(image, n_size_side, n_size_side_preprocess)
    return dct_lowfreq .> median(dct_lowfreq)
end

"""
    perceptual_hash(image, n_size_side=8; n_size_side_preprocess=4*n_size_side)

Return the perceptual hash (pHash) as a compact integer. See [`perceptual_mathash`](@ref).
"""
function perceptual_hash(image, n_size_side::Int = 8; n_size_side_preprocess::Int = 4 * n_size_side)
    dct_lowfreq = _perceptual_dct_lowfreq(image, n_size_side, n_size_side_preprocess)
    threshold = median(dct_lowfreq)
    z = init_hash_container(length(dct_lowfreq))
    @inbounds for v in dct_lowfreq
        z = (z << 1) | UInt(v > threshold)
    end
    return z
end
