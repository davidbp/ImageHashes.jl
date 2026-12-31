# Robustness evaluation of the hashes in ImageHashes.jl
#
# For every image in the collection, apply a set of common edits (JPEG compression,
# resizing, blur, noise, crops, rotations, ...) and measure how well each hash separates
#   - positives: an image vs an edited version of itself
#   - negatives: two different images
#
# Usage (from the repository root):
#
#   julia --project=eval -e 'using Pkg; Pkg.instantiate()'
#   julia --project=eval eval/robustness.jl                 # TestImages collection
#   julia --project=eval eval/robustness.jl path/to/images  # your own images
#
# Results are printed as markdown tables:
#   - AUC: probability that a positive pair is closer than a negative pair (1 is perfect).
#   - TPR@1%FPR: fraction of edited copies detected when the distance threshold is set so
#     that only 1% of the different-image pairs are (wrongly) flagged as duplicates.
#     A pair is flagged when its distance is strictly below the threshold, so a coarse hash
#     whose different-image pairs often collide (distance 0) gets a TPR of 0.

using ImageHashes
using Images
using JpegTurbo
using Random
using Statistics
using TestImages

const TEST_IMAGES = [
    "airplaneF16", "barbara_color", "cameraman", "fabio_color_512", "house",
    "jetplane", "lake_color", "lighthouse", "mandril_color", "monarch_color_256",
    "peppers_color", "pirate", "walkbridge", "woman_blonde", "woman_darkhair",
    "toucan", "mountainstream", "livingroom", "chelsea", "coffee", "autumn_leaves",
    "earth_apollo17", "lilly",
]

load_collection(dir::AbstractString) =
    [RGB{N0f8}.(load(joinpath(dir, f))) for f in sort(readdir(dir))
     if lowercase(splitext(f)[2]) in (".png", ".jpg", ".jpeg", ".bmp", ".tif", ".tiff")]

function load_collection()
    images = Matrix{RGB{N0f8}}[]
    for name in TEST_IMAGES
        try
            push!(images, RGB{N0f8}.(testimage(name)))
        catch err
            @warn "Could not load test image $name" err
        end
    end
    return images
end

############################################################################################
# Edits
############################################################################################

fill_nan(img) = map(c -> isnan(red(c)) ? zero(c) : c, img)
rotate(img, degrees) = RGB{N0f8}.(clamp01.(fill_nan(imrotate(RGB{Float32}.(img), deg2rad(degrees), axes(img)))))
jpeg(img, quality) = RGB{N0f8}.(jpeg_decode(jpeg_encode(img; quality)))
function crop(img, fraction)
    h, w = size(img)
    dh, dw = round(Int, h * fraction / 2), round(Int, w * fraction / 2)
    return img[dh + 1:h - dh, dw + 1:w - dw]
end
crop_side(img, fraction) = img[:, round(Int, size(img, 2) * fraction) + 1:end]
function noise(img, sigma; rng = MersenneTwister(0))
    x = channelview(RGB{Float32}.(img))
    return RGB{N0f8}.(colorview(RGB, clamp01.(x .+ sigma .* randn(rng, Float32, size(x)))))
end
adjust(img; brightness = 0, contrast = 1) =
    RGB{N0f8}.(map(c -> clamp01(RGB{Float32}(c) * contrast + RGB{Float32}(brightness, brightness, brightness)), img))
function overlay_text_box(img)
    # Opaque banner covering 15% of the image height, like a caption or watermark.
    out = copy(img)
    h = size(img, 1)
    out[round(Int, 0.8h):round(Int, 0.95h), :] .= RGB{N0f8}(1, 1, 1)
    return out
end

const EDITS = [
    "jpeg q=50"          => img -> jpeg(img, 50),
    "jpeg q=20"          => img -> jpeg(img, 20),
    "resize 50%"         => img -> imresize(img; ratio = 0.5),
    "stretch 4:3"        => img -> imresize(img, (size(img, 1), round(Int, size(img, 2) * 4 / 3))),
    "blur σ=1"           => img -> imfilter(img, Kernel.gaussian(1)),
    "blur σ=3"           => img -> imfilter(img, Kernel.gaussian(3)),
    "noise σ=0.05"       => img -> noise(img, 0.05),
    "brightness +0.15"   => img -> adjust(img; brightness = 0.15),
    "contrast ×0.7"      => img -> adjust(img; contrast = 0.7, brightness = 0.15),
    "grayscale"          => img -> RGB{N0f8}.(Gray.(img)),
    "crop 10%"           => img -> crop(img, 0.10),
    "crop 30%"           => img -> crop(img, 0.30),
    "crop left 40%"      => img -> crop_side(img, 0.40),
    "caption overlay"    => overlay_text_box,
    "rotate 5°"          => img -> rotate(img, 5),
    "rotate 90°"         => rotr90,
    "flip horizontal"    => img -> reverse(img; dims = 2),
]

############################################################################################
# Hashes: name => (hash function, distance function). Smaller distance = more similar.
############################################################################################

crop_resistant_dist(a, b) = (m = crop_resistant_distance(a, b); -m[1] + m[2] / 1e6)

const HASHES = [
    "average"         => (img -> average_hash(img), hamming_bitwise),
    "difference"      => (img -> difference_hash(img), hamming_bitwise),
    "perceptual"      => (img -> perceptual_hash(img), hamming_bitwise),
    "block"           => (img -> block_hash(img), hamming_bitwise),
    "wavelet"         => (img -> wavelet_hash(img), hamming_bitwise),
    "pdq"             => (img -> pdq_hash(img), hamming_bitwise),
    "color"           => (img -> color_hash(img), hamming_bitwise),
    "color_moment"    => (img -> color_moment_hash(img), color_moment_distance),
    "marr_hildreth"   => (img -> marr_hildreth_hash(img), hamming_bitwise),
    "radial_variance" => (img -> radial_variance_hash(img), hamming_bitwise),
    "crop_resistant"  => (img -> crop_resistant_hash(img), crop_resistant_dist),
]

############################################################################################
# Metrics
############################################################################################

"""Probability that a random positive distance is smaller than a random negative one (ties count 1/2)."""
function auc(pos, neg)
    s = 0.0
    for p in pos, n in neg
        s += p < n ? 1.0 : p == n ? 0.5 : 0.0
    end
    return s / (length(pos) * length(neg))
end

"""Fraction of positives detected at the largest threshold that flags at most `fpr` of the negatives."""
function tpr_at_fpr(pos, neg; fpr = 0.01)
    sorted_neg = sort(neg)
    k = floor(Int, fpr * length(sorted_neg))
    # Flag a pair as duplicate when distance < threshold.
    threshold = k == 0 ? sorted_neg[1] : sorted_neg[k + 1]
    return mean(pos .< threshold)
end

fmt(x) = string(round(x; digits = 3))

function evaluate(images; hashes = HASHES, edits = EDITS)
    edited = [[f(img) for img in images] for (_, f) in edits]
    results = Dict{Tuple{String,String},Tuple{Float64,Float64}}()
    timings = Dict{String,Float64}()
    for (hname, (hash_func, dist)) in hashes
        hash_func(images[1])   # compile before timing
        t = @elapsed originals = [hash_func(img) for img in images]
        timings[hname] = t / length(images)
        neg = [Float64(dist(originals[i], originals[j]))
               for i in eachindex(originals) for j in eachindex(originals) if i < j]
        for (k, (ename, _)) in enumerate(edits)
            pos = [Float64(dist(hash_func(e), o)) for (e, o) in zip(edited[k], originals)]
            results[(hname, ename)] = (auc(pos, neg), tpr_at_fpr(pos, neg))
        end
        @info "evaluated $hname"
    end
    return results, timings
end

function print_table(io, results, metric_index, title; hashes = HASHES, edits = EDITS)
    hnames = first.(hashes)
    println(io, "\n### ", title, "\n")
    println(io, "| edit | ", join(hnames, " | "), " |")
    println(io, "|:--|", repeat("--:|", length(hnames)))
    for (ename, _) in edits
        println(io, "| ", ename, " | ", join((fmt(results[(h, ename)][metric_index]) for h in hnames), " | "), " |")
    end
    means = [mean(results[(h, e)][metric_index] for (e, _) in edits) for h in hnames]
    println(io, "| **mean** | ", join(("**" * fmt(m) * "**" for m in means), " | "), " |")
end

function main(args)
    images = isempty(args) ? load_collection() : load_collection(args[1])
    length(images) >= 2 || error("need at least 2 images")
    @info "Evaluating on $(length(images)) images, $(length(EDITS)) edits, $(length(HASHES)) hashes"
    results, timings = evaluate(images)
    print_table(stdout, results, 1, "AUC")
    print_table(stdout, results, 2, "TPR at 1% FPR")
    println("\n### Mean time per hash (ms)\n")
    println("| ", join(first.(HASHES), " | "), " |")
    println("|", repeat("--:|", length(HASHES)))
    println("| ", join((fmt(1000 * timings[h]) for h in first.(HASHES)), " | "), " |")
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
