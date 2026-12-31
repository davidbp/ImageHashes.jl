# Color Hashes

All the other hashes in this package work on the grayscale version of an image and
describe its *spatial structure*. The two hashes on this page describe its *colors*
instead, which makes them a good complement: two images with the same layout but
different colors (e.g. a red and a blue version of the same shoe) look identical to
`average_hash` but very different to `color_hash`.

## HSV color hash

The HSV color hash is based on four steps:

- (1) Resize the image to `n_size_side × n_size_side` (64 by default) for speed.
- (2) Classify every pixel into one of 14 categories: *black* (luminance < 1/8), *gray* (saturation < 1/3), *faint color* (saturation < 2/3) or *bright color*; faint and bright colors are further split into 6 hue bins of 60° (red, yellow, green, cyan, blue, magenta).
- (3) Compute the fraction of pixels in each category. Black and gray fractions are relative to the whole image, hue fractions are relative to the colored pixels only.
- (4) Quantize each fraction to `binbits` bits (3 by default, i.e. 8 levels) and write it in binary.

The hash has `14 * binbits` bits (42 by default).

#### Example

Let us visualize the original image and hash and mathash of an image.

```@example color
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
img
```

A color mat hash (matrix hash) can be created using `color_mathash(image)`, as follows:

```@example color
mat_hash = color_mathash(img)
mat_hash
```

We can visualize the hash using `Gray.`.

```@example color
Gray.(repeat(mat_hash, inner=(8, 8)))
```

Using more bits per category makes the quantization finer.

```@example color
Gray.(repeat(color_mathash(img; binbits=6), inner=(8, 8)))
```

A hash (vector hash) for an image can be created with the `color_hash` function.

```@example color
img_hash = color_hash(img)
img_hash
```

#### Understanding the mathash

Unlike the other mathashes, the rows of `color_mathash` are **not** pixels: each row is one
color category and each column one bit of the (binary encoded) fraction of pixels in that
category. The first column is the most significant bit.

We can see which category every pixel was assigned to by painting each pixel with a
representative color of its category (black, gray, a faint hue or a bright hue):

```@example color
labels = ImageHashes._color_hash_categories(imresize(img, (64, 64)))
hues = 30:60:330   # center of each 60° bin
palette = vcat(RGB(0, 0, 0), RGB(0.5, 0.5, 0.5),
               [RGB(HSV(h, 0.45, 0.9)) for h in hues],
               [RGB(HSV(h, 1.0, 1.0)) for h in hues])
repeat(palette[labels], inner=(4, 4))
```

and decode the mathash back into the quantized fractions it stores:

```@example color
categories = vcat("black", "gray",
                  ["faint $(h)°-$(h+60)°" for h in 0:60:300],
                  ["bright $(h)°-$(h+60)°" for h in 0:60:300])
binbits = size(mat_hash, 2)
levels = [sum(mat_hash[r, b] << (binbits - b) for b in 1:binbits) for r in 1:14]
fractions = ImageHashes._color_hash_fractions(labels)
[categories levels round.(fractions, digits=3)]
```

Fabio's image is mostly made of faint warm colors (skin and hair) and gray, which is
exactly what the hash says. The mandrill, with its bright red and blue face, gets a very
different hash:

```@example color
mandrill = testimage("mandrill")
hamming_bitwise(color_hash(img), color_hash(mandrill))
```

#### Execution time and allocations

```@example color
using BenchmarkTools
benchmark = @benchmark color_hash($img)
benchmark
```

## Color moment hash

The color moment hash is based on four steps:

- (1) Resize the image to `512 × 512` and smooth it with a Gaussian filter.
- (2) Convert the image to the HSV and YCbCr color spaces, giving 6 channels (H, S, V, Y, Cb, Cr) scaled to `[0, 1]`.
- (3) Compute the 7 Hu invariant moments of each channel. Hu moments are combinations of the normalized central moments of an image that do not change under translation, scaling or rotation.
- (4) Concatenate them into a 42 dimensional real-valued vector.

Because it is real-valued, this hash is compared with the Euclidean distance
(`color_moment_distance`) instead of the Hamming distance. Its main strength is that it
is invariant to rotations, which breaks every other hash in this package.

#### Example

```@example color
img
```

A color moment mat hash can be created using `color_moment_mathash(image)`. It is a `7 × 6`
matrix: column `c` contains the 7 Hu moments of channel `c`.

```@example color
mat_hash = color_moment_mathash(img)
mat_hash
```

A hash (vector hash) for an image can be created with the `color_moment_hash` function.

```@example color
img_hash = color_moment_hash(img)
img_hash
```

#### Understanding the mathash

These are the six channels the moments are computed from (H, S, V on the first row,
Y, Cb, Cr on the second):

```@example color
channels = ImageHashes._color_moment_channels(img; n_size_side=128)
mosaicview([Gray.(clamp01.(c)) for c in channels]...; nrow=2, rowmajor=true, npad=4, fillvalue=1)
```

The first Hu moment of a channel measures how spread out its intensity is around its
centroid; the higher order ones capture skewness and symmetry. Moments span many orders
of magnitude, so it is easier to inspect them in log scale:

```@example color
round.(sign.(mat_hash) .* log10.(abs.(mat_hash) .+ eps()), digits=2)
```

The hash barely changes when the image is rotated, while it changes a lot for a
different image:

```@example color
(rotated = color_moment_distance(img_hash, color_moment_hash(imrotate(img, π/2))),
 blurred = color_moment_distance(img_hash, color_moment_hash(imfilter(img, Kernel.gaussian(2)))),
 different = color_moment_distance(img_hash, color_moment_hash(mandrill)))
```

#### Execution time and allocations

```@example color
benchmark = @benchmark color_moment_hash($img)
benchmark
```

## References

- Buchner, J. *imagehash* (Python), `colorhash`. https://github.com/JohannesBuchner/imagehash
- Tang, Z., Dai, Y., & Zhang, X. (2012). *Perceptual hashing for color images using invariant moments*. Applied Mathematics & Information Sciences, 6(2S), 643S–650S.
- Hu, M.-K. (1962). *Visual pattern recognition by moment invariants*. IRE Transactions on Information Theory, 8(2), 179–187. https://doi.org/10.1109/TIT.1962.1057692
- OpenCV `img_hash` module, `ColorMomentHash`. https://docs.opencv.org/4.x/d4/d93/group__img__hash.html
