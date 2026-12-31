# Marr–Hildreth Hash

The Marr–Hildreth hash describes an image by **where its edges are**. It is more robust
to blur, noise and contrast changes than hashes built directly on pixel intensities, at
the price of a longer hash (576 bits) and a slower computation.

Marr–Hildreth hashing is based on five steps:

- (1) Convert the image to grayscale, resize it to `512x512`, smooth it with a Gaussian filter and equalize its histogram (this removes most brightness and contrast differences).
- (2) Convolve it with a Marr–Hildreth (Laplacian of Gaussian, or "Mexican hat") kernel `k(x, y) = (2 - r²) exp(-r²/2)`. The response is large around edges and blobs whose size matches the kernel, and close to zero in flat regions.
- (3) Sum the response over a `31x31` grid of `16x16` pixel blocks.
- (4) Scan the grid with `8x8` windows of `3x3` blocks (one window every 4 blocks).
- (5) Inside every window, set a bit to `1` for every block whose value is above the window mean, and `0` otherwise. This gives `8 * 8 * 9 = 576` bits.

#### Example

Let us visualize the original image and hash and mathash of an image.

```@example mh
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
img
```

A Marr–Hildreth mat hash (matrix hash) can be created using `marr_hildreth_mathash(image)`, as follows:

```@example mh
mat_hash = marr_hildreth_mathash(img)
mat_hash
```

We can visualize the hash using `Gray.`.

```@example mh
Gray.(repeat(mat_hash, inner=(4, 4)))
```

The `alpha` and `level` parameters control the scale of the kernel: larger values detect
coarser structures.

```@example mh
Gray.(repeat(marr_hildreth_mathash(img; alpha=3), inner=(4, 4)))
```

A hash (vector hash) for an image can be created with the `marr_hildreth_hash` function.
It has 576 bits, so it is stored as a `BigInt`.

```@example mh
img_hash = marr_hildreth_hash(img)
img_hash
```

#### Understanding the mathash

The mathash is a `24x24` matrix made of `8x8` tiles of `3x3` bits. Each tile is one
window of step (4), placed at its position in the image, so the matrix keeps the spatial
layout of the image. A bit does **not** say whether there is an edge at that location:
it says whether that block has *more edge response than its 8 neighbours in the same
tile*.

These are the intermediate images: the equalized input, the Marr–Hildreth kernel and the
filter response (bright means positive, dark negative).

```@example mh
equalized, response = ImageHashes._marr_hildreth_response(img)
kernel = parent(ImageHashes._marr_hildreth_kernel())
rescale(x) = Gray.((x .- minimum(x)) ./ (maximum(x) - minimum(x)))
mosaicview(imresize(equalized, (256, 256)),
           imresize(repeat(rescale(kernel), inner=(15, 15)), (256, 256)),
           imresize(rescale(response), (256, 256));
           nrow=1, npad=8, fillvalue=1)
```

The response summed over the `31x31` blocks, next to the hash bits. In the hash, the `3x3`
tiles are separated by one line of padding to make them visible; the blocks that are
skipped between windows (every 4th row and column of the grid) do not contribute to the
hash.

```@example mh
blocks = ImageHashes._marr_hildreth_blocks(response)
tiles = [Gray{Float32}.(mat_hash[3u-2:3u, 3v-2:3v]) for u in 1:8, v in 1:8]
mosaicview(repeat(rescale(blocks), inner=(8, 8)),
           repeat(mosaicview(permutedims(tiles)...; ncol=8, npad=1, fillvalue=0.5), inner=(8, 8));
           nrow=1, npad=8, fillvalue=1)
```

The hash is robust to common edits while being very different across images
(a random pair of hashes differs in about 288 of the 576 bits):

```@example mh
d(x) = hamming_bitwise(img_hash, marr_hildreth_hash(x))
(resized = d(imresize(img, (180, 180))),
 blurred = d(imfilter(img, Kernel.gaussian(2))),
 brighter = d(clamp01.(img .* 1.2)),
 different = d(testimage("mandrill")))
```

#### Execution time and allocations

```@example mh
using BenchmarkTools
benchmark = @benchmark marr_hildreth_hash($img)
benchmark
```

#### Notes

The pHash library and OpenCV's `MarrHildrethHash` compute the kernel as
`(2 - r²) exp(+r²/2)`, which looks like a sign typo with respect to the Marr–Hildreth
operator. This package uses the actual Laplacian of Gaussian `(2 - r²) exp(-r²/2)`, so
its hashes are **not** bit-compatible with those libraries.

#### References

- Marr, D., & Hildreth, E. (1980). *Theory of edge detection*. Proceedings of the Royal Society of London. Series B, 207(1167), 187–217. https://doi.org/10.1098/rspb.1980.0020
- Zauner, C. (2010). *Implementation and Benchmarking of Perceptual Image Hash Functions*. Master's thesis, Upper Austria University of Applied Sciences. https://www.phash.org/docs/pubs/thesis_zauner.pdf
- pHash, the open source perceptual hash library, `ph_mh_imagehash`. https://www.phash.org
- OpenCV `img_hash` module, `MarrHildrethHash`. https://docs.opencv.org/4.x/d4/d93/group__img__hash.html
