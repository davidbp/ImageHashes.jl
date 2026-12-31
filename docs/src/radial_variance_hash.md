# Radial Variance Hash

All the block based hashes (average, difference, perceptual, ...) compare pixels at fixed
positions, so rotating an image by a few degrees already changes many bits. The radial
variance hash looks at the image along **lines through its center** instead, which turns
a rotation into a simple shift that can be removed.

Radial variance hashing is based on five steps:

- (1) Convert the image to grayscale, resize it to `n_size_side × n_size_side` (128 by default) and smooth it with a Gaussian filter.
- (2) Sample the image along `n_angles` (180 by default) lines through its center, one every `180° / n_angles`, keeping only the disc inscribed in the image so every line has the same length. This is a discrete Radon transform; the result is known as a *sinogram*.
- (3) Compute the variance of the pixels along each line. This gives a 180 value *radial variance profile*: lines that cross edges and textures have high variance, lines that run along flat regions have low variance.
- (4) Rotating the image circularly shifts the profile. Compute its discrete Fourier transform and keep the magnitudes of harmonics `1:n_coefficients` (64 by default): a circular shift only changes the phase of the Fourier transform, so these magnitudes are **rotation invariant**. The magnitudes always decay with the frequency, so take their logarithm and remove the trend `a + b log(k)` with a least squares fit.
- (5) Build a vector that contains a `1` in position `k` if the detrended magnitude of harmonic `k` is above the median, and a `0` otherwise.

#### Example

Let us visualize the original image and hash and mathash of an image.

```@example rv
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
img
```

A radial variance mat hash (matrix hash) can be created using `radial_variance_mathash(image)`, as follows:

```@example rv
mat_hash = radial_variance_mathash(img)
mat_hash
```

We can visualize the hash using `Gray.`.

```@example rv
Gray.(repeat(mat_hash, inner=(8, 8)))
```

Up to `n_angles ÷ 2` harmonics can be used; higher harmonics are noisier.

```@example rv
Gray.(repeat(radial_variance_mathash(img; n_coefficients=88), inner=(8, 8)))
```

A hash (vector hash) for an image can be created with the `radial_variance_hash` function.

```@example rv
img_hash = radial_variance_hash(img)
img_hash
```

#### Understanding the mathash

The mathash is just a list of `n_coefficients` bits reshaped to 8 rows for display:
bit `k` (in column-major order) refers to harmonic `k` of the radial variance profile,
**not** to any region of the image.

These are the lines along which the image is sampled (one every 15° here, 1° in the
actual hash), and the resulting sinogram: column `k` contains the pixels along the line
at angle `k - 1` degrees.

```@example rv
gray_img = Gray.(imresize(img, (128, 128)))
canvas = RGB.(gray_img)
c, r = 64.5, 62
for θ in range(0, π, step=π/12)[1:end-1], t in -r:0.5:r
    canvas[round(Int, c + t * sin(θ)), round(Int, c + t * cos(θ))] = RGB(1, 0, 0)
end
sinogram = ImageHashes._radial_projections(img)
mosaicview(imresize(canvas, (240, 240)), imresize(Gray.(sinogram), (240, 360)); nrow=1, npad=8, fillvalue=1)
```

The variance of every column of the sinogram is the radial variance profile. When the
image is rotated by 90°, the profile is shifted by 90 angles:

```@example rv
function bars(v; height=80, color=RGB(0.2, 0.4, 0.8))
    v = (v .- minimum(v)) ./ (maximum(v) - minimum(v) + eps())
    [i > height * (1 - v[j]) ? color : RGB(1.0, 1.0, 1.0) for i in 1:height, j in eachindex(v)]
end
profile = ImageHashes._radial_variance_features(img)
profile_rotated = ImageHashes._radial_variance_features(rotr90(img))
mosaicview(repeat(bars(profile), inner=(1, 2)),
           repeat(bars(profile_rotated; color=RGB(0.8, 0.3, 0.2)), inner=(1, 2));
           nrow=2, npad=6, fillvalue=1)
```

The detrended log magnitudes of the first 64 harmonics of the profile. Harmonics above
the median (the bits set to `1`) are shown in dark blue. The same values are obtained for
the rotated image, because the magnitudes ignore the shift:

```@example rv
residuals = ImageHashes._radial_variance_spectrum(img)
bits = vec(mat_hash)
v = (residuals .- minimum(residuals)) ./ (maximum(residuals) - minimum(residuals))
chart = [i > 80 * (1 - v[j]) ? (bits[j] ? RGB(0.1, 0.2, 0.6) : RGB(0.6, 0.75, 0.95)) : RGB(1.0, 1.0, 1.0)
         for i in 1:80, j in eachindex(v)]
repeat(chart, inner=(1, 5))
```

```@example rv
residuals_rotated = ImageHashes._radial_variance_spectrum(rotr90(img))
maximum(abs.(residuals .- residuals_rotated))
```

The hash barely changes for rotated images, while the perceptual hash changes a lot:

```@example rv
rotate(x, degrees) = map(c -> isnan(c) ? zero(c) : c, imrotate(x, deg2rad(degrees), axes(x)))
rotated = rotate(img, 20)
(radial_variance = hamming_bitwise(img_hash, radial_variance_hash(rotated)),
 perceptual = hamming_bitwise(perceptual_hash(img), perceptual_hash(rotated)))
```

```@example rv
rotated
```

#### Execution time and allocations

```@example rv
using BenchmarkTools
benchmark = @benchmark radial_variance_hash($img)
benchmark
```

#### Notes

The pHash library computes a 40 byte digest from the DCT of the radial variance profile
and compares digests with a peak cross-correlation. This package keeps the same radial
projections but binarizes the (rotation invariant) magnitude of the Fourier transform of
the profile, so that hashes can be compared with the Hamming distance like every other
hash in the package and are invariant to any rotation, not only small ones. Its hashes are
therefore not compatible with pHash. Because it discards the orientation of the image,
it is less discriminative than the block based hashes: use it when rotations are expected.

#### References

- De Roover, C., De Vleeschouwer, C., Lefèbvre, F., & Macq, B. (2005). *Robust video hashing based on radial projections of key frames*. IEEE Transactions on Signal Processing, 53(10), 4020–4037. https://doi.org/10.1109/TSP.2005.855414
- Standaert, F.-X., Lefèbvre, F., Rouvroy, G., Macq, B., Quisquater, J.-J., & Legat, J.-D. (2005). *Practical evaluation of a radial soft hash algorithm*. International Conference on Information Technology: Coding and Computing (ITCC), 89–94. https://doi.org/10.1109/ITCC.2005.229
- Zauner, C. (2010). *Implementation and Benchmarking of Perceptual Image Hash Functions*. Master's thesis, Upper Austria University of Applied Sciences. https://www.phash.org/docs/pubs/thesis_zauner.pdf
- pHash, the open source perceptual hash library, `ph_image_digest`. https://www.phash.org
