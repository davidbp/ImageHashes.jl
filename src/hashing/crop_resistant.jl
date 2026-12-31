"""
    CropResistantHash{T}

Result of [`crop_resistant_hash`](@ref): one hash per image segment.

# Fields

- `segment_hashes::Vector{T}`: the hash of each segment, largest segment first.
- `bounding_boxes::Vector{NTuple{4,Int}}`: `(first_row, last_row, first_col, last_col)` of
  each segment in the coordinates of the original image.
- `n_bits::Int`: number of bits of each segment hash (used to derive the Hamming cutoff).
"""
struct CropResistantHash{T}
    segment_hashes::Vector{T}
    bounding_boxes::Vector{NTuple{4,Int}}
    n_bits::Int
end

Base.length(h::CropResistantHash) = length(h.segment_hashes)

function Base.show(io::IO, h::CropResistantHash{T}) where {T}
    print(io, "CropResistantHash{", T, "} with ", length(h), " segment", length(h) == 1 ? "" : "s",
          " of ", h.n_bits, " bits")
end

"""
    crop_resistant_segments(image; segment_threshold=0.5, min_segment_size=500,
                            segmentation_image_size=300)

Segment `image` into its bright ("hill") and dark ("valley") regions.

The image is converted to grayscale, resized to `segmentation_image_size ×
segmentation_image_size`, smoothed with a Gaussian and a `3×3` median filter and
thresholded at `segment_threshold`. Every 4-connected region of bright or dark pixels with
more than `min_segment_size` pixels becomes a segment.

Returns `(labels, boxes)`: `labels` is a `segmentation_image_size × segmentation_image_size`
matrix with the segment index of every pixel (`0` for pixels in discarded small regions),
sorted so that segment `1` is the largest, and `boxes[k]` is the bounding box
`(first_row, last_row, first_col, last_col)` of segment `k` in the segmentation image.
"""
function crop_resistant_segments(image; segment_threshold::Real = 0.5, min_segment_size::Int = 500,
                                 segmentation_image_size::Int = 300)
    gray_img = _preprocess_image(image, segmentation_image_size)
    smoothed = imfilter(Float32.(gray_img), Kernel.gaussian(2))
    smoothed = mapwindow(median, smoothed, (3, 3))
    bright = smoothed .> segment_threshold

    # Label the bright and the dark regions separately (4-connectivity), then merge.
    bright_labels = label_components(bright)
    dark_labels = label_components(.!bright)
    n_bright = maximum(bright_labels; init = 0)
    combined = ifelse.(bright, bright_labels, dark_labels .+ n_bright)

    n_regions = maximum(combined; init = 0)
    sizes = zeros(Int, n_regions)
    for l in combined
        sizes[l] += 1
    end
    kept = sort!(filter(l -> sizes[l] > min_segment_size, 1:n_regions); by = l -> -sizes[l])
    new_label = zeros(Int, n_regions)
    new_label[kept] .= 1:length(kept)

    labels = map(l -> new_label[l], combined)
    boxes = [(typemax(Int), 0, typemax(Int), 0) for _ in kept]
    for idx in CartesianIndices(labels)
        k = labels[idx]
        k == 0 && continue
        r, c = Tuple(idx)
        r0, r1, c0, c1 = boxes[k]
        boxes[k] = (min(r0, r), max(r1, r), min(c0, c), max(c1, c))
    end
    return labels, boxes
end

"""
    _crop_resistant_boxes(image, boxes, segmentation_image_size)

Map bounding boxes from the segmentation image to the original `image`.
"""
function _crop_resistant_boxes(image, boxes, segmentation_image_size::Int)
    h, w = size(image)
    sh, sw = h / segmentation_image_size, w / segmentation_image_size
    return [(clamp(floor(Int, (r0 - 1) * sh) + 1, 1, h), clamp(ceil(Int, r1 * sh), 1, h),
             clamp(floor(Int, (c0 - 1) * sw) + 1, 1, w), clamp(ceil(Int, c1 * sw), 1, w))
            for (r0, r1, c0, c1) in boxes]
end

"""
    _crop_resistant_regions(image; limit_segments, segment_threshold, min_segment_size,
                            segmentation_image_size)

Segment `image` and return the bounding boxes of its segments in original image
coordinates (the whole image if no segment is found).
"""
function _crop_resistant_regions(image; limit_segments::Union{Nothing,Int} = nothing,
                                 segment_threshold::Real = 0.5, min_segment_size::Int = 500,
                                 segmentation_image_size::Int = 300)
    _, boxes = crop_resistant_segments(image; segment_threshold, min_segment_size,
                                       segmentation_image_size)
    if isempty(boxes)
        boxes = [(1, segmentation_image_size, 1, segmentation_image_size)]
    end
    if !isnothing(limit_segments)
        boxes = boxes[1:min(limit_segments, length(boxes))]
    end
    return _crop_resistant_boxes(image, boxes, segmentation_image_size)
end

_hash_n_bits(hashes::Vector{T}) where {T<:Base.BitUnsigned} = 8 * sizeof(T)
_hash_n_bits(hashes::Vector) = maximum(h -> ndigits(h; base = 2), hashes; init = 1)

"""
    crop_resistant_hash(image; hash_func=perceptual_hash, n_bits=nothing, limit_segments=nothing,
                        segment_threshold=0.5, min_segment_size=500,
                        segmentation_image_size=300)

Compute a crop resistant hash (Steinebach et al., 2014) of `image`.

The image is segmented into bright and dark regions (see
[`crop_resistant_segments`](@ref)) and every segment's bounding box is hashed separately
with `hash_func` (any function `image -> integer hash`, e.g. `perceptual_hash` (default),
`difference_hash` or `img -> average_hash(img, 16)`). The Python `imagehash` library uses
`difference_hash` by default; `perceptual_hash` gives far fewer false matches between
different images. Two images match when *some* of
their segments match, so the hash keeps working when a large part of the image is
cropped away. Use `limit_segments` to only keep the largest segments.

`n_bits` is the length of the segment hashes. It is inferred for fixed size integers
(`UInt64`, `UInt128`); for `BigInt` hashes it is estimated from the hashes themselves, so
pass it explicitly (e.g. `n_bits=256` for a 16x16 hash) to get an exact Hamming cutoff.

Compare hashes with [`crop_resistant_distance`](@ref) or
[`crop_resistant_matches`](@ref).
"""
function crop_resistant_hash(image; hash_func = perceptual_hash,
                             n_bits::Union{Nothing,Int} = nothing, kwargs...)
    boxes = _crop_resistant_regions(image; kwargs...)
    hashes = [hash_func(view(image, r0:r1, c0:c1)) for (r0, r1, c0, c1) in boxes]
    return CropResistantHash(hashes, boxes, something(n_bits, _hash_n_bits(hashes)))
end

"""
    crop_resistant_mathash(image; mathash_func=perceptual_mathash, kwargs...)

Return the mathash of every segment used by [`crop_resistant_hash`](@ref), as a vector
of `BitMatrix`, largest segment first. Accepts the same keyword arguments as
`crop_resistant_hash`.
"""
function crop_resistant_mathash(image; mathash_func = perceptual_mathash, kwargs...)
    boxes = _crop_resistant_regions(image; kwargs...)
    return [mathash_func(view(image, r0:r1, c0:c1)) for (r0, r1, c0, c1) in boxes]
end

"""
    crop_resistant_distance(h1::CropResistantHash, h2::CropResistantHash;
                            bit_error_rate=0.25, hamming_cutoff=nothing)

Compare two crop resistant hashes. For every segment of `h1`, find the closest segment of
`h2` (Hamming distance); it is a match if the distance is at most `hamming_cutoff`
(by default `bit_error_rate * n_bits`).

Returns `(n_matches, total_distance)`: the number of matching segments and the sum of
their distances. More matches and a lower total distance mean more similar images.
"""
function crop_resistant_distance(h1::CropResistantHash, h2::CropResistantHash;
                                 bit_error_rate::Real = 0.25,
                                 hamming_cutoff::Union{Nothing,Real} = nothing)
    cutoff = isnothing(hamming_cutoff) ? bit_error_rate * h1.n_bits : hamming_cutoff
    n_matches = 0
    total = 0
    for a in h1.segment_hashes
        best = minimum(b -> hamming_bitwise(a, b), h2.segment_hashes)
        if best <= cutoff
            n_matches += 1
            total += best
        end
    end
    return n_matches, total
end

"""
    crop_resistant_matches(h1::CropResistantHash, h2::CropResistantHash;
                           region_cutoff=1, bit_error_rate=0.25, hamming_cutoff=nothing)

Return `true` when at least `region_cutoff` segments of `h1` match a segment of `h2`
(see [`crop_resistant_distance`](@ref)).
"""
function crop_resistant_matches(h1::CropResistantHash, h2::CropResistantHash;
                                region_cutoff::Int = 1, kwargs...)
    n_matches, _ = crop_resistant_distance(h1, h2; kwargs...)
    return n_matches >= region_cutoff
end
