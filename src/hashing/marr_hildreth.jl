const _MH_IMAGE_SIZE = 512
const _MH_BLOCK_SIZE = 16
const _MH_N_BLOCKS = 31        # 16x16 blocks with stride 16 inside the 512x512 image
const _MH_WINDOW = 3           # each group of bits compares a 3x3 neighbourhood of blocks
const _MH_WINDOW_STRIDE = 4    # windows start every 4 blocks -> 8x8 windows
const _MH_N_WINDOWS = length(0:_MH_WINDOW_STRIDE:(_MH_N_BLOCKS - _MH_WINDOW))

"""
    _marr_hildreth_kernel(alpha=2, level=1)

Marr–Hildreth (Laplacian of Gaussian, "Mexican hat") kernel as used by the pHash library:
`k(x, y) = (2 - r²) exp(-r²/2)` with `r² = (x² + y²) / alpha^(2 level)` on a
`(2σ+1) × (2σ+1)` grid, `σ = floor(4 alpha^level)`.
"""
function _marr_hildreth_kernel(alpha::Real = 2, level::Real = 1)
    sigma = floor(Int, 4 * alpha^level)
    ratio = float(alpha)^(-level)
    k = Matrix{Float32}(undef, 2sigma + 1, 2sigma + 1)
    for j in -sigma:sigma, i in -sigma:sigma
        a = (ratio * i)^2 + (ratio * j)^2
        k[i + sigma + 1, j + sigma + 1] = (2 - a) * exp(-a / 2)
    end
    return centered(k)
end

"""
    _marr_hildreth_response(image; alpha=2, level=1)

Preprocess `image` (grayscale, `512×512`, Gaussian blur, histogram equalization) and
convolve it with the Marr–Hildreth kernel. Returns `(equalized, response)`.
"""
function _marr_hildreth_response(image; alpha::Real = 2, level::Real = 1)
    gray_img = _preprocess_image(image, _MH_IMAGE_SIZE)
    blurred = imfilter(gray_img, Kernel.gaussian(1.4))
    equalized = adjust_histogram(clamp01nan.(blurred), Equalization(nbins = 256))
    response = imfilter(Float32.(equalized), _marr_hildreth_kernel(alpha, level), "reflect")
    return equalized, response
end

"""
    _marr_hildreth_blocks(response)

Sum the filter `response` over a `31×31` grid of `16×16` blocks.
"""
function _marr_hildreth_blocks(response::AbstractMatrix)
    b = _MH_BLOCK_SIZE
    blocks = Matrix{Float32}(undef, _MH_N_BLOCKS, _MH_N_BLOCKS)
    for j in 1:_MH_N_BLOCKS, i in 1:_MH_N_BLOCKS
        blocks[i, j] = sum(@view response[(i - 1) * b + 1:i * b, (j - 1) * b + 1:j * b])
    end
    return blocks
end

"""
    marr_hildreth_mathash(image; alpha=2, level=1)

Return the Marr–Hildreth hash as a `24×24` `BitMatrix` (576 bits).

The image is filtered with a Marr–Hildreth (Laplacian of Gaussian) edge detector and the
response is summed over a `31×31` grid of blocks. The grid is then scanned with `8×8`
non-overlapping `3×3` windows; inside every window each block becomes a bit that is `1`
when the block is above the window mean. Window `(u, v)` is stored at rows `3u-2:3u`,
columns `3v-2:3v` of the result, so the matrix keeps the spatial layout of the image.
"""
function marr_hildreth_mathash(image; alpha::Real = 2, level::Real = 1)
    _, response = _marr_hildreth_response(image; alpha, level)
    blocks = _marr_hildreth_blocks(response)
    w = _MH_WINDOW
    bits = falses(_MH_N_WINDOWS * w, _MH_N_WINDOWS * w)
    for (v, c0) in enumerate(0:_MH_WINDOW_STRIDE:(_MH_N_BLOCKS - w)),
        (u, r0) in enumerate(0:_MH_WINDOW_STRIDE:(_MH_N_BLOCKS - w))
        window = @view blocks[r0 + 1:r0 + w, c0 + 1:c0 + w]
        bits[(u - 1) * w + 1:u * w, (v - 1) * w + 1:v * w] .= window .> mean(window)
    end
    return bits
end

"""
    marr_hildreth_hash(image; alpha=2, level=1)

Return the Marr–Hildreth hash (Zauner, 2010) as a 576 bit integer (`BigInt`).
See [`marr_hildreth_mathash`](@ref) for details. Compare hashes with `hamming_bitwise`.
"""
function marr_hildreth_hash(image; alpha::Real = 2, level::Real = 1)
    bits = marr_hildreth_mathash(image; alpha, level)
    z = init_hash_container(length(bits))
    for b in bits
        z = (z << 1) | UInt(b)
    end
    return z
end
