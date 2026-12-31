# Crop Resistant Hash

Every other hash in this package summarizes the *whole* image, so cropping away a large
part of it (e.g. a screenshot of half a photo) produces a completely different hash. The
crop resistant hash splits the image into regions and hashes each region separately:
two images match when *some* of their regions match.

Crop resistant hashing is based on five steps:

- (1) Convert the image to grayscale, resize it to `300x300` and smooth it with a Gaussian and a `3x3` median filter.
- (2) Threshold it at `segment_threshold` (0.5 by default) to separate bright ("hill") and dark ("valley") pixels.
- (3) Find the 4-connected regions of bright pixels and of dark pixels and keep those with more than `min_segment_size` (500) pixels. These are the *segments*.
- (4) Compute the bounding box of every segment, map it back to the original image and hash the content of the box with a regular hash function (`perceptual_hash` by default).
- (5) The crop resistant hash is the list of segment hashes. To compare two images, every segment of the first image is matched with its closest segment of the second; the images match when at least `region_cutoff` (1) segments are closer than `bit_error_rate` (25%) of the bits.

#### Example

Let us visualize the original image and hash and mathash of an image.

```@example cr
using TestImages, Images, ImageHashes
img = testimage("fabio_color_256.png");
img
```

A crop resistant mat hash can be created using `crop_resistant_mathash(image)`. It is a
vector with one mathash per segment, largest segment first.

```@example cr
mat_hashes = crop_resistant_mathash(img)
length(mat_hashes)
```

We can visualize the mathash of every segment using `Gray.`.

```@example cr
mosaicview([Gray{Float32}.(repeat(m, inner=(4, 4))) for m in mat_hashes]...; nrow=1, npad=4, fillvalue=0.5)
```

Any hash function can be used for the segments, for example a 16x16 average hash:

```@example cr
mosaicview([Gray{Float32}.(repeat(m, inner=(2, 2))) for m in crop_resistant_mathash(img; mathash_func=x -> average_mathash(x, 16))]...;
           nrow=1, npad=4, fillvalue=0.5)
```

A hash for an image can be created with the `crop_resistant_hash` function. It returns a
`CropResistantHash` containing one hash per segment and its bounding box.

```@example cr
img_hash = crop_resistant_hash(img)
```

```@example cr
img_hash.segment_hashes
```

#### Understanding the mathash

Each element of the mathash is the mathash of **one region of the image**, not of the
whole image. These are the segments found in the image (each one painted with a random
color; black pixels belong to regions too small to be kept):

```@example cr
using Random
labels, boxes = crop_resistant_segments(img)
rng = MersenneTwister(1)
palette = vcat(RGB(0, 0, 0), [RGB(rand(rng), rand(rng), rand(rng)) for _ in 1:length(boxes)])
segment_map = palette[labels .+ 1]
mosaicview(imresize(img, (300, 300)), segment_map; nrow=1, npad=8, fillvalue=1)
```

and the content of their bounding boxes in the original image, which is what gets hashed:

```@example cr
regions = [imresize(view(img, r0:r1, c0:c1), (120, 120)) for (r0, r1, c0, c1) in img_hash.bounding_boxes]
mosaicview(regions...; nrow=1, npad=4, fillvalue=1)
```

When the image is cropped, the segments that are still fully visible produce the same
hashes, so the images still match. A whole-image hash such as `perceptual_hash` does not:

```@example cr
cropped = img[:, 100:end]
```

```@example cr
cropped_hash = crop_resistant_hash(cropped)
(matching_segments_and_distance = crop_resistant_distance(cropped_hash, img_hash),
 matches = crop_resistant_matches(cropped_hash, img_hash),
 perceptual_hash_distance = hamming_bitwise(perceptual_hash(cropped), perceptual_hash(img)))
```

while a different image does not match any segment:

```@example cr
other_hash = crop_resistant_hash(testimage("mandrill"))
crop_resistant_distance(other_hash, img_hash), crop_resistant_matches(other_hash, img_hash)
```

#### Execution time and allocations

```@example cr
using BenchmarkTools
benchmark = @benchmark crop_resistant_hash($img)
benchmark
```

#### Notes

This implementation follows the Python `imagehash` library (`crop_resistant_hash`), with
two differences: segments are sorted by size (largest first), and the default segment hash
is `perceptual_hash` instead of `difference_hash`. On the `TestImages` images, using
`perceptual_hash` matched 84% of crops (vs 74%) with no false matches between different
images (vs 4.4%). The method only recovers crops that keep at least one segment
untouched, and its segmentation is based on brightness only, so it works best on images
with large distinct regions.

#### References

- Steinebach, M., Liu, H., & Yannikos, Y. (2014). *Efficient cropping-resistant robust image hashing*. 9th International Conference on Availability, Reliability and Security (ARES), 579–585. https://doi.org/10.1109/ARES.2014.85
- Buchner, J. *imagehash* (Python), `crop_resistant_hash`. https://github.com/JohannesBuchner/imagehash
