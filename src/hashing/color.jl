############################################################################################
# HSV color hash
############################################################################################

# Category labels used by the color hash:
#   1        -> black pixels       (luminance < 1/8)
#   2        -> gray pixels        (saturation < 1/3)
#   3:8      -> faint colors       (1/3 <= saturation < 2/3), one per 60° hue bin
#   9:14     -> bright colors      (saturation >= 2/3), one per 60° hue bin
const _COLOR_HASH_N_HUE_BINS = 6
const _COLOR_HASH_N_BINS = 2 + 2 * _COLOR_HASH_N_HUE_BINS

"""
    _color_hash_categories(image)

Assign every pixel of `image` to one of the 14 color hash categories (see `color_mathash`).
Returns a matrix of labels in `1:14` with the same size as `image`.
"""
function _color_hash_categories(image)
    rgb = RGB.(image)
    labels = Matrix{Int}(undef, size(rgb))
    @inbounds for k in eachindex(rgb)
        c = rgb[k]
        if gray(Gray(c)) < 1 / 8
            labels[k] = 1
            continue
        end
        hsv = HSV(c)
        if hsv.s < 1 / 3
            labels[k] = 2
            continue
        end
        hue_bin = min(_COLOR_HASH_N_HUE_BINS - 1, floor(Int, mod(hsv.h, 360) / (360 / _COLOR_HASH_N_HUE_BINS)))
        offset = hsv.s < 2 / 3 ? 2 : 2 + _COLOR_HASH_N_HUE_BINS
        labels[k] = offset + hue_bin + 1
    end
    return labels
end

"""
    _color_hash_fractions(labels)

Return the 14 category fractions used by the color hash. The black and gray fractions are
relative to all pixels, the hue fractions are relative to the number of colored pixels.
"""
function _color_hash_fractions(labels)
    counts = zeros(Int, _COLOR_HASH_N_BINS)
    for l in labels
        counts[l] += 1
    end
    n_pixels = length(labels)
    n_colored = max(1, n_pixels - counts[1] - counts[2])
    fractions = Vector{Float64}(undef, _COLOR_HASH_N_BINS)
    fractions[1] = counts[1] / n_pixels
    fractions[2] = counts[2] / n_pixels
    fractions[3:end] .= counts[3:end] ./ n_colored
    return fractions
end

"""
    color_mathash(image; binbits=3, n_size_side=64)

Return the HSV color hash as a `BitMatrix` of size `(14, binbits)`.

Each pixel is classified as *black*, *gray*, a *faint color* or a *bright color*; colored
pixels are further split into 6 hue bins of 60°. Every row of the matrix encodes, in
binary (most significant bit first), the quantized fraction of pixels in one category:

| row   | category                                  |
|:------|:------------------------------------------|
| 1     | black (luminance < 1/8)                   |
| 2     | gray (saturation < 1/3)                   |
| 3–8   | faint colors, hue bins 0°, 60°, …, 300°   |
| 9–14  | bright colors, hue bins 0°, 60°, …, 300°  |

The image is first resized to `n_size_side × n_size_side` for speed; the hash only
depends on color proportions so this has very little effect on the result.

Unlike the other hashes this one ignores the spatial layout of the image entirely: it
describes *which colors* are present and in which proportion.
"""
function color_mathash(image; binbits::Int = 3, n_size_side::Int = 64)
    binbits >= 1 || throw(ArgumentError("binbits must be >= 1"))
    small = imresize(image, (n_size_side, n_size_side))
    fractions = _color_hash_fractions(_color_hash_categories(small))
    max_value = 2^binbits
    bits = falses(_COLOR_HASH_N_BINS, binbits)
    for (row, f) in enumerate(fractions)
        v = min(max_value - 1, floor(Int, f * max_value))
        for b in 1:binbits
            bits[row, b] = (v >> (binbits - b)) & 1 == 1
        end
    end
    return bits
end

"""
    color_hash(image; binbits=3, n_size_side=64)

Return the HSV color hash as a compact integer of `14 * binbits` bits.
See [`color_mathash`](@ref) for a description of the bits.
"""
function color_hash(image; binbits::Int = 3, n_size_side::Int = 64)
    bits = color_mathash(image; binbits, n_size_side)
    z = init_hash_container(length(bits))
    # Row-major so that the bits of each category are contiguous.
    for row in axes(bits, 1), b in axes(bits, 2)
        z = (z << 1) | UInt(bits[row, b])
    end
    return z
end


############################################################################################
# Color moment hash
############################################################################################

"""
    _hu_moments(channel::AbstractMatrix{<:Real})

Return the 7 Hu invariant moments of a single channel image (Hu, 1962).
"""
function _hu_moments(channel::AbstractMatrix{<:Real})
    T = Float64
    m00 = zero(T); m10 = zero(T); m01 = zero(T)
    @inbounds for j in axes(channel, 2), i in axes(channel, 1)
        v = T(channel[i, j])
        m00 += v
        m10 += j * v   # x = column
        m01 += i * v   # y = row
    end
    m00 == 0 && return zeros(T, 7)
    xc, yc = m10 / m00, m01 / m00

    mu20 = mu02 = mu11 = mu30 = mu03 = mu21 = mu12 = zero(T)
    @inbounds for j in axes(channel, 2), i in axes(channel, 1)
        v = T(channel[i, j])
        dx, dy = j - xc, i - yc
        dx2, dy2 = dx * dx, dy * dy
        mu20 += dx2 * v
        mu02 += dy2 * v
        mu11 += dx * dy * v
        mu30 += dx2 * dx * v
        mu03 += dy2 * dy * v
        mu21 += dx2 * dy * v
        mu12 += dx * dy2 * v
    end

    # Normalized central moments: eta_pq = mu_pq / mu00^(1 + (p+q)/2)
    s2 = m00^2
    s3 = m00^2.5
    n20, n02, n11 = mu20 / s2, mu02 / s2, mu11 / s2
    n30, n03, n21, n12 = mu30 / s3, mu03 / s3, mu21 / s3, mu12 / s3

    a = n30 + n12
    b = n21 + n03
    h1 = n20 + n02
    h2 = (n20 - n02)^2 + 4n11^2
    h3 = (n30 - 3n12)^2 + (3n21 - n03)^2
    h4 = a^2 + b^2
    h5 = (n30 - 3n12) * a * (a^2 - 3b^2) + (3n21 - n03) * b * (3a^2 - b^2)
    h6 = (n20 - n02) * (a^2 - b^2) + 4n11 * a * b
    h7 = (3n21 - n03) * a * (a^2 - 3b^2) - (n30 - 3n12) * b * (3a^2 - b^2)
    return [h1, h2, h3, h4, h5, h6, h7]
end

"""
    _color_moment_channels(image; n_size_side=512)

Resize and blur `image`, then return its 6 channels: H, S, V (HSV) and Y, Cb, Cr (YCbCr),
each scaled to `[0, 1]`.
"""
function _color_moment_channels(image; n_size_side::Int = 512)
    img = imresize(RGB{Float32}.(image), (n_size_side, n_size_side))
    img = imfilter(img, Kernel.gaussian(1))
    hsv = channelview(HSV{Float32}.(img))
    ycc = channelview(YCbCr{Float32}.(img))
    return [
        hsv[1, :, :] ./ 360,
        hsv[2, :, :],
        hsv[3, :, :],
        (ycc[1, :, :] .- 16) ./ 219,
        (ycc[2, :, :] .- 16) ./ 224,
        (ycc[3, :, :] .- 16) ./ 224,
    ]
end

"""
    color_moment_mathash(image; n_size_side=512)

Return the color moment hash as a `7 × 6` `Matrix{Float64}`: column `c` holds the 7 Hu
invariant moments of channel `c`, with channels ordered as H, S, V, Y, Cb, Cr.

This is a real-valued descriptor, not a bit matrix: compare two of them with
[`color_moment_distance`](@ref).
"""
function color_moment_mathash(image; n_size_side::Int = 512)
    channels = _color_moment_channels(image; n_size_side)
    return reduce(hcat, _hu_moments.(channels))
end

"""
    color_moment_hash(image; n_size_side=512)

Return the color moment hash (Tang et al.) as a vector of 42 `Float64` values: the 7 Hu
invariant moments of each of the H, S, V, Y, Cb and Cr channels.

Hu moments are invariant to translation, scale and rotation, which makes this hash robust
to rotations, unlike most other hashes in this package. Compare two hashes with
[`color_moment_distance`](@ref) (Euclidean distance), not with `hamming_bitwise`.
"""
color_moment_hash(image; n_size_side::Int = 512) = vec(color_moment_mathash(image; n_size_side))

"""
    color_moment_distance(h1, h2)

Euclidean distance between two color moment hashes (see [`color_moment_hash`](@ref)).
"""
function color_moment_distance(h1::AbstractVecOrMat{<:Real}, h2::AbstractVecOrMat{<:Real})
    length(h1) == length(h2) || throw(DimensionMismatch("hashes must have the same length"))
    return sqrt(sum(abs2, h1 .- h2))
end
