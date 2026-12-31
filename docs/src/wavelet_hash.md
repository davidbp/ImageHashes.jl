# Wavelet Hash

The wavelet hash (whash) replaces the DCT of the perceptual hash by a discrete wavelet
transform (DWT). This implementation uses the Haar wavelet and reproduces bit-for-bit
the `whash` function of the python [imagehash](https://github.com/JohannesBuchner/imagehash)
library (with `mode="haar"` and `remove_max_haar_ll=True`).

Wavelet hashing is based on five steps:

- (1) Convert the image to grayscale and resize it to a square of side `image_scale`, by default the largest power of 2 not larger than the smallest side of the image (e.g. `256` for a `256x300` image).
- (2) Decompose the image with the 2-D Haar DWT down to a `1x1` approximation, set that approximation (the global mean brightness) to zero and reconstruct the image. This removes the overall brightness of the image.
- (3) Decompose the result again with the Haar DWT `log2(image_scale) - log2(n_size_side)` times. Every level halves the size of the approximation (LL) subband, so we end with an `n_size_side x n_size_side` LL subband.
- (4) Compute the median of the LL coefficients.
- (5) Build a matrix that contains a `1` in position `k` if `LL[k] > median`, and a `0` otherwise.

The wavelet hash vector for an image is the flattened matrix of step (5). `n_size_side`
must be a power of 2.

#### Example

Let us visualize the original image and hash and mathash of an image.

```@example
using TestImages
img = testimage("fabio_color_256.png");
img
```

A wavelet mat hash (matrix hash) can be created using `wavelet_mathash(image, size)`, as follows:

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
mat_hash = wavelet_mathash(img, 8)
mat_hash
```

We can visualize the hash using `Gray.`.

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
mat_hash = wavelet_mathash(img, 8)
Gray.(mat_hash)
```

The bigger the mat hash is, the more detail it captures (`n_size_side` must be a power of 2).

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
mat_hash = wavelet_mathash(img, 32)
Gray.(mat_hash)
```

A hash (vector hash) for an image can be created with the `wavelet_hash` function.

```@example
using TestImages, ImageHashes
img = testimage("fabio_color_256.png");
img_hash = wavelet_hash(img, 8)
img_hash
```

#### Understanding the mathash

Unlike the PDQ or perceptual hash, the wavelet mathash is spatial: entry `(i, j)` describes
the `(i, j)` block of the image. One level of the Haar transform splits an image into
four half-size subbands:

- `LL`: the average of each `2x2` block (a half-size version of the image),
- `LH`, `HL`, `HH`: the horizontal, vertical and diagonal differences inside each block (edges).

The figure shows one level of the decomposition (`LL` top-left, details enhanced for visibility):

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
x = Float64.(Gray.(img))
LL, (LH, HL, HH) = ImageHashes._haar_dwt2(x)
normalize(a) = (a .- minimum(a)) ./ (maximum(a) - minimum(a) + eps())
enhance(a) = clamp.(0.5 .+ 4 .* a, 0, 1)
Gray.([normalize(LL) enhance(HL); enhance(LH) enhance(HH)])
```

Repeating the transform on the `LL` subband produces coarser and coarser approximations.
These are the `LL` subbands at each level (all shown at the same size), the last one
is the `8x8` subband used by the default hash:

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
pixels, dwt_level = ImageHashes._wavelet_preprocess(img, 8)
normalize(a) = (a .- minimum(a)) ./ (maximum(a) - minimum(a) + eps())
levels = [first(ImageHashes._haar_wavedec2(pixels, k)) for k in 0:dwt_level]
mosaicview([Gray.(normalize(repeat(LL, inner=(256 ÷ size(LL, 1), 256 ÷ size(LL, 1))))) for LL in levels]; nrow=1, npad=4, fillvalue=1)
```

Finally, comparing the `8x8` LL subband (left) with its median gives the mathash (right):

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
pixels, dwt_level = ImageHashes._wavelet_preprocess(img, 8)
LL, _ = ImageHashes._haar_wavedec2(pixels, dwt_level)
normalize(a) = (a .- minimum(a)) ./ (maximum(a) - minimum(a) + eps())
enlarge(a) = repeat(a, inner=(32, 32))
mosaicview(Gray.(enlarge(normalize(LL))), Gray.(enlarge(wavelet_mathash(img, 8))); nrow=1, npad=8, fillvalue=1)
```

Note that for the Haar wavelet each LL coefficient at level `k` is proportional to the
average brightness of a `2^k x 2^k` block, and removing the coarsest LL subtracts the global
mean. The Haar wavelet hash is therefore a median-thresholded block-average hash; other
wavelets (e.g. Daubechies) produce smoother, overlapping basis functions.

#### Execution time and allocations

```@example
using TestImages, ImageHashes, BenchmarkTools
img = testimage("fabio_color_256.png");
benchmark = @benchmark wavelet_hash($img, 8)
benchmark
```

#### References

- R. Venkatesan, S.-M. Koon, M. H. Jakubowski, P. Moulin, *Robust image hashing*, Proceedings of the IEEE International Conference on Image Processing (ICIP), 2000. (Wavelet-based robust image hashing.)
- S. G. Mallat, *A theory for multiresolution signal decomposition: the wavelet representation*, IEEE Transactions on Pattern Analysis and Machine Intelligence, 11(7), 674–693, 1989.
- A. Haar, *Zur Theorie der orthogonalen Funktionensysteme*, Mathematische Annalen, 69, 331–371, 1910.
- D. Petrov, *Wavelet image hash in Python*, 2016. [fullstackml.com](https://fullstackml.com/wavelet-image-hash-in-python-3504fdd282b5)
- J. Buchner, *imagehash* python library, `whash`. [github.com/JohannesBuchner/imagehash](https://github.com/JohannesBuchner/imagehash)
