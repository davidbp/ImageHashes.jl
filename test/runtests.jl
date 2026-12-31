using ImageHashes
using Test
using TestImages
using Images: imresize

@testset "ImageHashes.jl" begin

@testset "Test Average hash" begin
    img = testimage("fabio_color_512.png");    

    #import ImageHashes.AverageHash.average_mathash

    img_h1 = average_mathash(img)
    @test size(img_h1) == (8, 8)
    @test eltype(img_h1) == Bool

    img_h2 = average_mathash(img, 16)
    @test size(img_h2) == (16, 16)
    @test eltype(img_h2) == Bool
end

@testset "Reinterpret iterable of bits as int" begin
    
    expected_types = [UInt64, UInt128, BigInt]
    n_bits_list = [64, 128, 257]

    for (n_bits, expected_type) in zip(n_bits_list, expected_types)
        bitvector = rand(Bool, n_bits)
        result = reinterpret_bits_as_int(bitvector)
        @test eltype(result) == expected_type
    end
end

@testset "Hamming bitwise between ints" begin

    types = [UInt64, UInt128,  BigInt]
    pairs = [(4, 4),  # 0100 0100 --> 0
             (2, 0),  # 0010 0000 --> 1
             (3, 1),  # 0011 0001 --> 1
             (7, 1),  # 0111 0001 --> 2
             ]
    expected_results = [0, 1, 1, 2]

    for t in types
        for (p, expected_result) in zip(pairs, expected_results)
            x, y  = t(p[1]), t(p[2])
            @test expected_result == hamming_bitwise(x, y)
        end
    end
    
end

@testset "Test Difference hash" begin
    img = testimage("fabio_color_512.png");    

    #import ImageHashes.DifferenceHash.difference_mathash

    img_h1 = difference_mathash(img)
    @test size(img_h1) == (8, 8)
    @test eltype(img_h1) == Bool

    img_h2 = difference_mathash(img, 16)
    @test size(img_h2) == (16, 16)
    @test eltype(img_h2) == Bool

    @test size(difference_mathash(img, 8; orientation=:vertical)) == (8, 8)

    # Every bit must be computed from the image (no uninitialized memory).
    @test difference_hash(img) isa UInt64
    @test length(Set(difference_hash(img) for _ in 1:200)) == 1
    @test length(Set(difference_hash(img; orientation=:vertical) for _ in 1:200)) == 1
end

@testset "Test Perceptual hash" begin
    img = testimage("fabio_color_512.png");

    m = perceptual_mathash(img)
    @test size(m) == (8, 8)
    @test eltype(m) == Bool
    # Thresholding at the median of the low frequency block gives ~half ones.
    @test 28 <= count(m) <= 36
    @test perceptual_hash(img) isa UInt64
    @test perceptual_hash(img) == ImageHashes.reinterpret_bits_as_int(vec(m))

    m16 = perceptual_mathash(img, 16)
    @test size(m16) == (16, 16)
    @test perceptual_hash(img, 16) isa BigInt

    # Robust to small resizes, distinct across different images.
    small = imresize(img, (300, 300))
    other = testimage("mandrill")
    @test hamming_bitwise(perceptual_hash(img), perceptual_hash(small)) <= 6
    @test hamming_bitwise(perceptual_hash(img), perceptual_hash(other)) > 16
end


end
