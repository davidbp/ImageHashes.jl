# Perceptual Hash

Perceptual hashing is based on four steps:

- (1) Convert the image to grayscale and resize it to `n_size_side_preprocess × n_size_side_preprocess` (by default `4 * n_size_side`, i.e. `32x32` for the default 64 bit hash).
- (2) Compute the 2D DCT (type II) of the resized image.
- (3) Keep the top-left `n_size_side × n_size_side` block of coefficients: these are the lowest spatial frequencies, which capture the coarse structure of the image and are robust to small edits.
- (4) Compute the median of that block and set a bit to `1` for every coefficient above the median, and `0` otherwise.

Because the threshold is the median of the block itself, roughly half of the bits are `1`.


#### Example

Let us visualize the original image and hash and mathash of an image.

```@example
using TestImages
img = testimage("fabio_color_256.png");
img
```

A "perceptual mathash" (matrix hash) can be created using `perceptual_mathash(image, n_size_side)`, as follows:

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
mat_hash = perceptual_mathash(img, 8)
mat_hash
```


We can visualize the hash using `Gray.`.

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
mat_hash = perceptual_mathash(img, 8)
Gray.(mat_hash)
```

The bigger the matrix hash is, the higher quality it can achive.

```@example
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
mat_hash = perceptual_mathash(img, 28)
Gray.(mat_hash)
```

A hash (vector hash) for an image can be created with `perceptual_hash` function.

```@example
using TestImages, ImageHashes
img = testimage("fabio_color_256.png");
img_hash = perceptual_hash(img, 8)
img_hash
```


#### Execution time and allocations

```@example
using TestImages, ImageHashes, BenchmarkTools
img = testimage("fabio_color_256.png");
benchmark = @benchmark perceptual_hash($img, 8)
benchmark
```


#### References

- Zauner, C. (2010). *Implementation and Benchmarking of Perceptual Image Hash Functions*. Master's thesis, Upper Austria University of Applied Sciences. https://www.phash.org/docs/pubs/thesis_zauner.pdf
- Krawetz, N. (2011). *Looks Like It*. The Hacker Factor Blog. https://www.hackerfactor.com/blog/index.php?/archives/432-Looks-Like-It.html
- Buchner, J. *imagehash* (Python). https://github.com/JohannesBuchner/imagehash
