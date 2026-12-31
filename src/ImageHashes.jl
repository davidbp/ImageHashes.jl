module ImageHashes

using Images
using Statistics
using FFTW

include("utils.jl")
include("distances.jl")
include("hashing/average.jl")
include("hashing/difference.jl")
include("hashing/perceptual.jl")
include("hashing/block_hash.jl")
include("hashing/color.jl")
include("hashing/pdq.jl")
include("hashing/wavelet.jl")
include("hashing/marr_hildreth.jl")
include("hashing/radial_variance.jl")
include("hashing/crop_resistant.jl")

export average_hash
export average_mathash
export difference_hash
export difference_mathash
export perceptual_hash
export perceptual_mathash
export block_mathash
export block_hash
export color_hash
export color_mathash
export color_moment_hash
export color_moment_mathash
export color_moment_distance
export pdq_hash
export pdq_mathash
export pdq_hex
export pdq_hash_and_quality
export pdq_dihedral_hashes
export pdq_mathash_to_hex
export pdq_hex_to_mathash
export wavelet_hash
export wavelet_mathash
export marr_hildreth_hash
export marr_hildreth_mathash
export radial_variance_hash
export radial_variance_mathash
export CropResistantHash
export crop_resistant_hash
export crop_resistant_mathash
export crop_resistant_segments
export crop_resistant_distance
export crop_resistant_matches
export hamming_bitwise
export reinterpret_bits_as_int

end
