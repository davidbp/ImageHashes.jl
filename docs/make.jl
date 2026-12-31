using ImageHashes
using Documenter

push!(LOAD_PATH,"../src/")

DocMeta.setdocmeta!(ImageHashes, :DocTestSetup, :(using ImageHashes); recursive=true)

makedocs(;
    modules=[ImageHashes],
    authors="David Buchaca Prats <davidbuchaca@gmail.com> and contributors",
    repo="https://github.com/davidbp/ImageHashes.jl/blob/{commit}{path}#{line}",
    sitename="ImageHashes.jl",
    format=Documenter.HTML(;
        prettyurls=get(ENV, "CI", "false") == "true",
        canonical="https://davidbp.github.io/ImageHashes.jl",
        edit_link="main",
        assets=String[],
    ),
    pages=[
        "Introduction" => "index.md",
        "Hashes" => [
            "average_hash.md",
            "difference_hash.md",
            "perceptual_hash.md",
            "block_hash.md",
            "color_hash.md",
            "pdq_hash.md",
            "wavelet_hash.md",
            "marr_hildreth_hash.md",
            "radial_variance_hash.md",
            "crop_resistant_hash.md",
        ],
    ],
)


deploydocs(;
    repo="github.com/davidbp/ImageHashes.jl.git"
)
