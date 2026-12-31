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
export hamming_bitwise
export reinterpret_bits_as_int

end
