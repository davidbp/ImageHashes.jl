# PDQ Hash

PDQ ("Perceptual hashing with DCT and Quality") is the 256-bit image hash published by
Meta (Facebook) and used across the industry to share hashes of harmful content
(ThreatExchange, StopNCII, GIFCT). It is an evolution of the perceptual hash (pHash)
with a better downsampling filter, a fixed 256-bit size and a quality score.
This implementation is bit-exact with the official reference implementation.

PDQ hashing is based on six steps:

- (1) Convert the image to luminance in the range `0..255` using `Y = 0.299 R + 0.587 G + 0.114 B`.
- (2) Blur the full-resolution luminance with a Jarosz filter: two passes of a horizontal and a vertical box filter, with window size `(old_size + 2*64 - 1) ÷ (2*64)` along each axis (an approximation of a tent filter that avoids aliasing).
- (3) Decimate the blurred image to `64x64` by sampling it at the center of each cell of a `64x64` grid.
- (4) Compute a quality score in `0..100` from the sum of absolute gradients of the `64x64` image (flat, featureless images get low scores; hashes with quality below 50 are unreliable).
- (5) Compute the `16x16` lowest-frequency DCT coefficients of the `64x64` image, excluding the DC (constant) term, as `D * A * D'` with `D[i, j] = sqrt(2/64) cos(π/128 (i+1)(2j+1))`.
- (6) Build a `16x16` matrix that contains a `1` in position `k` if the DCT coefficient `k` is larger than the median of the 256 coefficients, and a `0` otherwise.

The PDQ hash of an image is the flattened matrix of step (6). Two images are typically
considered matches when the Hamming distance between their hashes is `≤ 31` (out of 256).

#### Example

Let us visualize the original image and hash and mathash of an image.

```@example
using TestImages
img = testimage("fabio_color_256.png");
img
```

A PDQ mat hash (matrix hash) can be created using `pdq_mathash(image)`, as follows:

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
mat_hash = pdq_mathash(img)
mat_hash
```

We can visualize the hash using `Gray.`.

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
mat_hash = pdq_mathash(img)
Gray.(mat_hash)
```

The PDQ hash has a fixed size of `16x16 = 256` bits.

A hash (vector hash) for an image can be created with the `pdq_hash` function.
It is returned as an integer (a `BigInt`, since it has 256 bits).

```@example
using TestImages, ImageHashes
img = testimage("fabio_color_256.png");
img_hash = pdq_hash(img)
img_hash
```

To exchange hashes with other PDQ implementations (ThreatExchange, python `pdqhash`, ...)
use the official hexadecimal format:

```@example
using TestImages, ImageHashes
img = testimage("fabio_color_256.png");
pdq_hex(img)
```

#### Quality score

`pdq_hash_and_quality` returns the hash together with its quality. Blurring an image
removes detail and lowers its quality:

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
for sigma in (0, 5, 10, 20)
    blurred = sigma == 0 ? img : imfilter(img, Kernel.gaussian(sigma))
    h, quality = pdq_hash_and_quality(blurred)
    println("sigma = $sigma  quality = $quality  distance to original = ", hamming_bitwise(h, pdq_hash(img)))
end
```

#### Rotations and reflections (dihedral hashes)

The DCT coefficients of a rotated or mirrored image are obtained from the original
coefficients by flipping signs and transposing. `pdq_dihedral_hashes` computes the 8
hashes (original, 3 rotations, 4 reflections) at the cost of a single hash. To match
a possibly rotated/mirrored query, take the minimum distance against all 8:

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
query = rotl90(img)  # rotated query
dihedral = pdq_dihedral_hashes(img)
for (kind, h) in dihedral
    println(rpad(kind, 12), hamming_bitwise(h, pdq_hash(query)))
end
```

The `:rotate90` hash is close to the hash of the rotated image while every other variant
is at about 128 bits (unrelated). The match is not exact because the `64x64` decimation
grid is not perfectly symmetric.

#### Understanding the mathash

The mathash is not an image of the picture: each bit corresponds to a *frequency*.
The figures below show the intermediate steps.

Step (2)-(3): the `64x64` Jarosz-filtered and decimated luminance (shown enlarged 4x).
This is all the information PDQ keeps from the image.

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
luma64 = ImageHashes._pdq_downsample(img)
repeat(Gray.(luma64 ./ 255), inner=(4, 4))
```

Step (5): the `16x16` DCT coefficients (shown enlarged 16x), red for positive and
blue for negative values. Position `(1, 1)` (top-left) is the lowest frequency
(one half-cosine vertically and horizontally); moving down/right increases the
vertical/horizontal frequency. The top-left entries capture the coarse structure of
the image (e.g. "brighter on the left than on the right") and have the largest magnitudes.

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
dct16 = ImageHashes._pdq_dct16(ImageHashes._pdq_downsample(img))
scale = maximum(abs, dct16)
signed_color(x) = x >= 0 ? RGB(1, 1 - x / scale, 1 - x / scale) : RGB(1 + x / scale, 1 + x / scale, 1)
repeat(signed_color.(dct16), inner=(16, 16))
```

Step (6): thresholding at the median turns each coefficient into one bit (white = above
the median). Since the median splits the coefficients in two halves, about half of the
bits are `1`.

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
repeat(Gray.(pdq_mathash(img)), inner=(16, 16))
```

A quick way to *see* what the hash encodes is to invert the DCT. On the left, the image
reconstructed from the 256 coefficients of step (5): this is all the hash can "see" (no
average brightness, no fine detail). On the right, the reconstruction from the hash bits
alone, replacing each coefficient by `+1`/`-1` according to its bit and damping high
frequencies by `1/(i*j)`: a rough sketch of the coarse structure of the image.

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
D = ImageHashes._PDQ_DCT_MATRIX
normalize(a) = (a .- minimum(a)) ./ (maximum(a) - minimum(a))
coefficients = ImageHashes._pdq_dct16(ImageHashes._pdq_downsample(img))
from_coefficients = normalize(D' * coefficients * D)
signs = 2 .* pdq_mathash(img) .- 1
weights = [1 / (i * j) for i in 1:16, j in 1:16]
from_bits = normalize(D' * (signs .* weights) * D)
repeat(Gray.(hcat(from_coefficients, ones(64, 4), from_bits)), inner=(4, 4))
```

#### Execution time and allocations

```@example
using TestImages, ImageHashes, BenchmarkTools
img = testimage("fabio_color_256.png");
benchmark = @benchmark pdq_hash($img)
benchmark
```

#### References

- Meta (Facebook) AI, *The TMK+PDQF Video-Hashing Algorithm and the PDQ Image Similarity Algorithm*, 2019. [hashing.pdf](https://github.com/facebook/ThreatExchange/blob/main/hashing/hashing.pdf)
- Reference implementation (C++, Python, Java, PHP): [facebook/ThreatExchange/pdq](https://github.com/facebook/ThreatExchange/tree/main/pdq)
- W. Jarosz, *Fast Image Convolutions*, SIGGRAPH Workshop, 2001 (box-filter approximation used for downsampling).
- C. Zauner, *Implementation and Benchmarking of Perceptual Image Hash Functions*, Master's thesis, Upper Austria University of Applied Sciences, 2010 (DCT-based perceptual hashing, the precursor of PDQ).
