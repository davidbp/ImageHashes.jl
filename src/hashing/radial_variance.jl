"""
    _bilinear(img, y, x)

Bilinear interpolation of matrix `img` at the (1-based, possibly fractional) position `(y, x)`.
The position must lie inside the image.
"""
@inline function _bilinear(img::AbstractMatrix{T}, y::Real, x::Real) where {T}
    h, w = size(img)
    y0 = clamp(floor(Int, y), 1, h - 1)
    x0 = clamp(floor(Int, x), 1, w - 1)
    dy, dx = y - y0, x - x0
    @inbounds begin
        a = img[y0, x0];     b = img[y0, x0 + 1]
        c = img[y0 + 1, x0]; d = img[y0 + 1, x0 + 1]
    end
    return (1 - dy) * ((1 - dx) * a + dx * b) + dy * ((1 - dx) * c + dx * d)
end

"""
    _radial_projections(image; n_angles=180, n_size_side=128, sigma=1.0)

Compute the radial projections ("sinogram") of `image`: for each of `n_angles` angles
`θ ∈ [0, π)`, sample the (grayscale, resized, blurred) image along the line through its
center with direction `θ`. Only the disc inscribed in the image is used, so every line has
the same length and a rotation of the image becomes a circular shift of the angles.

Returns a `L × n_angles` matrix: column `k` holds the `L` samples along line `k`.
"""
function _radial_projections(image; n_angles::Int = 180, n_size_side::Int = 128, sigma::Real = 1.0)
    gray_img = _preprocess_image(image, n_size_side)
    img = Float32.(imfilter(gray_img, Kernel.gaussian(sigma)))
    c = (n_size_side + 1) / 2
    radius = (n_size_side - 1) / 2 - 1
    ts = -floor(Int, radius):floor(Int, radius)
    projections = Matrix{Float32}(undef, length(ts), n_angles)
    for k in 1:n_angles
        θ = π * (k - 1) / n_angles
        s, co = sincos(θ)
        for (i, t) in enumerate(ts)
            # y grows downwards, so the angle is measured clockwise from the x axis.
            projections[i, k] = _bilinear(img, c + t * s, c + t * co)
        end
    end
    return projections
end

"""
    _radial_variance_features(image; n_angles=180, n_size_side=128, sigma=1.0)

Variance of the image along each radial line (see `_radial_projections`).
"""
_radial_variance_features(image; kwargs...) =
    vec(var(_radial_projections(image; kwargs...); dims = 1))

"""
    _radial_variance_spectrum(image; n_coefficients=64, n_angles=180, n_size_side=128, sigma=1.0)

Detrended log-magnitude spectrum of the radial variance features.

Rotating the image circularly shifts the features (the line at angle `θ + π` is the line
at angle `θ`), and a circular shift only changes the *phase* of the discrete Fourier
transform. The magnitudes of harmonics `1:n_coefficients` are therefore invariant to
rotations. Magnitudes decay with frequency for every natural image, so the log
magnitudes are detrended with a least squares fit `a + b log(k)` and the residuals are
returned: they say whether harmonic `k` is stronger or weaker than expected.
"""
function _radial_variance_spectrum(image; n_coefficients::Int = 64, kwargs...)
    f = _radial_variance_features(image; kwargs...)
    n_coefficients <= length(f) ÷ 2 ||
        throw(ArgumentError("n_coefficients must be <= n_angles ÷ 2"))
    magnitudes = abs.(rfft(f)[2:n_coefficients + 1])
    log_magnitudes = log.(magnitudes .+ eps(Float32))
    X = [ones(n_coefficients) log.(1:n_coefficients)]
    return log_magnitudes .- X * (X \ log_magnitudes)
end

"""
    radial_variance_mathash(image; n_coefficients=64, n_angles=180, n_size_side=128, sigma=1.0)

Return the radial variance hash as a `BitMatrix` of size `(8, n_coefficients ÷ 8)`.

Bit `k` (in column-major order) is `1` when harmonic `k` of the radial variance profile
is stronger than the median (after removing the natural decay of the spectrum, see the
documentation). Unlike the other mathashes its rows and columns do **not** correspond to
image locations: the matrix is just a convenient way to display a list of `n_coefficients`
bits.
"""
function radial_variance_mathash(image; n_coefficients::Int = 64, n_angles::Int = 180,
                                 n_size_side::Int = 128, sigma::Real = 1.0)
    n_coefficients % 8 == 0 || throw(ArgumentError("n_coefficients must be a multiple of 8"))
    residuals = _radial_variance_spectrum(image; n_coefficients, n_angles, n_size_side, sigma)
    bits = residuals .> median(residuals)
    return reshape(BitVector(bits), 8, n_coefficients ÷ 8)
end

"""
    radial_variance_hash(image; n_coefficients=64, n_angles=180, n_size_side=128, sigma=1.0)

Return the radial variance hash as a compact integer of `n_coefficients` bits.

The hash is computed from the variance of the image along `n_angles` lines through its
center (a Radon-like transform). Only the magnitude of the Fourier spectrum of that
profile is used, which makes the hash invariant to rotations of the image.
See [`radial_variance_mathash`](@ref).
"""
function radial_variance_hash(image; n_coefficients::Int = 64, kwargs...)
    bits = radial_variance_mathash(image; n_coefficients, kwargs...)
    z = init_hash_container(length(bits))
    for b in bits
        z = (z << 1) | UInt(b)
    end
    return z
end
