# PDQ perceptual hash (Meta / Facebook ThreatExchange).
#
# Port of the reference implementation in
# https://github.com/facebook/ThreatExchange/tree/main/pdq
# Steps: luminance -> Jarosz (tent) filter -> 64x64 decimation -> 16x16 DCT
# -> median threshold. Also returns a quality score in 0..100.

const PDQ_DOWNSAMPLE_DIMS = 64
const PDQ_NUM_JAROSZ_XY_PASSES = 2

"""
    _pdq_luma(image) -> Matrix{Float32}

Luminance in the 0..255 range using ITU-R BT.601 weights `0.299 R + 0.587 G + 0.114 B`
(the same as the reference PDQ implementation).
"""
function _pdq_luma(image::AbstractMatrix)
    rgb = RGB{Float32}.(image)
    return Float32[255f0 * (0.299f0 * red(c) + 0.587f0 * green(c) + 0.114f0 * blue(c)) for c in rgb]
end

_pdq_jarosz_window_size(old_dim::Int, new_dim::Int) = (old_dim + 2 * new_dim - 1) ÷ (2 * new_dim)

# 1-D box filter with shrinking windows at the edges (reference `box1DFloat`).
function _pdq_box1d!(out::AbstractVector, inp::AbstractVector, window::Int)
    n = length(inp)
    half = (window + 2) ÷ 2
    phase1 = half - 1
    phase2 = window - half + 1
    phase3 = n - window
    phase4 = half - 1
    li = ri = oi = 1
    s = 0f0
    cur = 0
    for _ in 1:phase1
        s += inp[ri]; cur += 1; ri += 1
    end
    for _ in 1:phase2
        s += inp[ri]; cur += 1
        out[oi] = s / cur
        ri += 1; oi += 1
    end
    for _ in 1:phase3
        s += inp[ri]; s -= inp[li]
        out[oi] = s / cur
        li += 1; ri += 1; oi += 1
    end
    for _ in 1:phase4
        s -= inp[li]; cur -= 1
        out[oi] = s / cur
        li += 1; oi += 1
    end
    return out
end

"""
    _pdq_jarosz_filter(luma) -> Matrix{Float32}

Two passes of horizontal + vertical box filtering (an approximation of a tent filter).
"""
function _pdq_jarosz_filter(luma::AbstractMatrix{Float32})
    nrows, ncols = size(luma)
    win_along_rows = _pdq_jarosz_window_size(ncols, PDQ_DOWNSAMPLE_DIMS)
    win_along_cols = _pdq_jarosz_window_size(nrows, PDQ_DOWNSAMPLE_DIMS)
    buf1 = copy(luma)
    buf2 = similar(buf1)
    for _ in 1:PDQ_NUM_JAROSZ_XY_PASSES
        if win_along_rows > 1
            for i in 1:nrows
                _pdq_box1d!(view(buf2, i, :), view(buf1, i, :), win_along_rows)
            end
        else
            copyto!(buf2, buf1)
        end
        if win_along_cols > 1
            for j in 1:ncols
                _pdq_box1d!(view(buf1, :, j), view(buf2, :, j), win_along_cols)
            end
        else
            copyto!(buf1, buf2)
        end
    end
    return buf1
end

"""
    _pdq_decimate(filtered) -> Matrix{Float32}

Sample the filtered image at the centers of a 64x64 grid.
"""
function _pdq_decimate(filtered::AbstractMatrix{Float32})
    nrows, ncols = size(filtered)
    out = Matrix{Float32}(undef, PDQ_DOWNSAMPLE_DIMS, PDQ_DOWNSAMPLE_DIMS)
    for i in 0:PDQ_DOWNSAMPLE_DIMS-1
        ini = floor(Int, ((i + 0.5) * nrows) / PDQ_DOWNSAMPLE_DIMS)
        for j in 0:PDQ_DOWNSAMPLE_DIMS-1
            inj = floor(Int, ((j + 0.5) * ncols) / PDQ_DOWNSAMPLE_DIMS)
            out[i+1, j+1] = filtered[ini+1, inj+1]
        end
    end
    return out
end

"""
    _pdq_downsample(image) -> Matrix{Float32}

The 64x64 Jarosz-filtered and decimated luminance image (values in 0..255).
"""
_pdq_downsample(image) = _pdq_decimate(_pdq_jarosz_filter(_pdq_luma(image)))

"""
    _pdq_quality(buffer64x64) -> Int

Image-domain quality metric of the reference implementation: sum of absolute
neighbour gradients (in percent of 255), divided by 90 and capped at 100.
Images with quality below ~50 (flat / featureless) produce unreliable hashes.
"""
function _pdq_quality(b::AbstractMatrix{Float32})
    gradient_sum = 0
    for i in 1:63, j in 1:64
        d = trunc(Int, ((b[i, j] - b[i+1, j]) * 100) / 255)
        gradient_sum += abs(d)
    end
    for i in 1:64, j in 1:63
        d = trunc(Int, ((b[i, j] - b[i, j+1]) * 100) / 255)
        gradient_sum += abs(d)
    end
    return min(gradient_sum ÷ 90, 100)
end

const _PDQ_DCT_MATRIX = Float32[sqrt(2 / 64) * cos((π / 128) * (i + 1) * (2j + 1)) for i in 0:15, j in 0:63]

"""
    _pdq_dct16(buffer64x64) -> Matrix{Float32}

The 16x16 block of low-frequency DCT coefficients `D * A * D'`, where the DC
term is excluded (row/column `k` corresponds to frequency `k`, `k = 1..16`).
"""
_pdq_dct16(b::AbstractMatrix{Float32}) = _PDQ_DCT_MATRIX * b * _PDQ_DCT_MATRIX'

# Lower median of 256 values, as computed by the reference Torben median.
_pdq_median(x) = partialsort(vec(x), (length(x) + 1) ÷ 2)

_pdq_bits(dct16::AbstractMatrix) = dct16 .> _pdq_median(dct16)

function _pdq_bits_to_int(bits::AbstractMatrix{Bool})
    z = init_hash_container(length(bits))
    for b in bits
        z = (z << 1) | b
    end
    return z
end

"""
    pdq_mathash(image) -> BitMatrix

16x16 `BitMatrix` of the PDQ hash. Entry `(i, j)` is `1` when the DCT coefficient of
vertical frequency `i` and horizontal frequency `j` is larger than the median of the
256 coefficients.
"""
pdq_mathash(image) = _pdq_bits(_pdq_dct16(_pdq_downsample(image)))

"""
    pdq_hash(image) -> BigInt

256-bit PDQ hash as an integer. Bits are packed in column-major order of
[`pdq_mathash`](@ref), first element as most significant bit (like every other hash
in this package). Use [`pdq_hex`](@ref) for the official ThreatExchange hex string.
"""
pdq_hash(image) = _pdq_bits_to_int(pdq_mathash(image))

"""
    pdq_hash_and_quality(image) -> (hash::BigInt, quality::Int)

PDQ hash together with its quality score (0..100). The reference implementation
recommends discarding hashes with quality below 50.
"""
function pdq_hash_and_quality(image)
    b = _pdq_downsample(image)
    return _pdq_bits_to_int(_pdq_bits(_pdq_dct16(b))), _pdq_quality(b)
end

"""
    pdq_mathash_to_hex(bits::AbstractMatrix{Bool}) -> String

Format a 16x16 PDQ bit matrix as the 64-character hex string used by
ThreatExchange (`Hash256::format`): bit `16i + j` (0-based) is set when
`bits[i+1, j+1]`, printed as a big-endian 256-bit number.
"""
function pdq_mathash_to_hex(bits::AbstractMatrix{Bool})
    size(bits) == (16, 16) || throw(ArgumentError("PDQ bit matrix must be 16x16"))
    n = zero(BigInt)
    for i in 0:15, j in 0:15
        bits[i+1, j+1] && (n |= big(1) << (16i + j))
    end
    return string(n, base=16, pad=64)
end

"""
    pdq_hex(image) -> String

PDQ hash as the 64-character hex string of the official ThreatExchange
implementation (interoperable with other PDQ libraries).
"""
pdq_hex(image) = pdq_mathash_to_hex(pdq_mathash(image))

"""
    pdq_hex_to_mathash(hex::AbstractString) -> BitMatrix

Inverse of [`pdq_mathash_to_hex`](@ref).
"""
function pdq_hex_to_mathash(hex::AbstractString)
    n = parse(BigInt, hex, base=16)
    return BitMatrix([isodd(n >> (16i + j)) for i in 0:15, j in 0:15])
end

# Dihedral transforms in the DCT domain (reference `dct16OriginalTo*`).
# Indices `i, j` are 0-based frequency indices (frequency = index + 1).
function _pdq_dct16_dihedral(A::AbstractMatrix, kind::Symbol)
    B = similar(A)
    for i in 0:15, j in 0:15
        a = A[i+1, j+1]
        if kind === :original
            B[i+1, j+1] = a
        elseif kind === :rotate90
            B[j+1, i+1] = isodd(j) ? a : -a
        elseif kind === :rotate180
            B[i+1, j+1] = isodd(i + j) ? -a : a
        elseif kind === :rotate270
            B[j+1, i+1] = isodd(i) ? a : -a
        elseif kind === :flipx
            B[i+1, j+1] = isodd(i) ? a : -a
        elseif kind === :flipy
            B[i+1, j+1] = isodd(j) ? a : -a
        elseif kind === :flipplus1
            B[j+1, i+1] = a
        elseif kind === :flipminus1
            B[j+1, i+1] = isodd(i + j) ? -a : a
        else
            throw(ArgumentError("unknown dihedral transform $kind"))
        end
    end
    return B
end

const PDQ_DIHEDRAL_KINDS = (:original, :rotate90, :rotate180, :rotate270,
                            :flipx, :flipy, :flipplus1, :flipminus1)

"""
    pdq_dihedral_hashes(image) -> Vector{Pair{Symbol,BigInt}}

The PDQ hashes of the 8 dihedral transforms of `image` (original, 3 rotations and
4 reflections), computed from a single DCT by flipping signs / transposing the 16x16
coefficients. The labels follow the reference implementation:

- `:original`
- `:rotate90`, `:rotate180`, `:rotate270` (counter-clockwise, i.e. `rotl90` repeatedly)
- `:flipx` (upside down, `reverse(img, dims=1)`), `:flipy` (mirror, `reverse(img, dims=2)`)
- `:flipplus1` (transpose, `permutedims(img)`), `:flipminus1` (anti-transpose)

To match a query that may have been rotated or mirrored, compare it against all
8 hashes of the reference image and keep the minimum distance.
"""
function pdq_dihedral_hashes(image)
    dct16 = _pdq_dct16(_pdq_downsample(image))
    return [kind => _pdq_bits_to_int(_pdq_bits(_pdq_dct16_dihedral(dct16, kind)))
            for kind in PDQ_DIHEDRAL_KINDS]
end
