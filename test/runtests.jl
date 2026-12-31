using ImageHashes
using Test
using TestImages
using Images: imresize, imrotate, imfilter, Kernel, RGB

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


@testset "Test Color hash" begin
    img = testimage("fabio_color_512.png")
    other = testimage("mandrill")

    m = color_mathash(img)
    @test size(m) == (14, 3)
    @test eltype(m) == Bool
    @test size(color_mathash(img; binbits=5)) == (14, 5)
    @test color_hash(img) isa UInt64
    @test color_hash(img; binbits=8) isa UInt128

    # Pure colors land in the expected category.
    red = fill(RGB(1.0, 0.0, 0.0), 32, 32)
    labels = ImageHashes._color_hash_categories(red)
    @test all(==(9), labels)                       # bright, hue bin 0°-60°
    @test all(==(1), ImageHashes._color_hash_categories(fill(RGB(0.0, 0.0, 0.0), 4, 4)))
    @test all(==(2), ImageHashes._color_hash_categories(fill(RGB(0.6, 0.6, 0.6), 4, 4)))
    @test color_mathash(red)[9, :] == trues(3)     # fraction 1 -> saturated to 7

    @test hamming_bitwise(color_hash(img), color_hash(imresize(img, (200, 200)))) <= 2
    @test hamming_bitwise(color_hash(img), color_hash(other)) > 4
end

@testset "Test Color moment hash" begin
    img = testimage("fabio_color_512.png")
    other = testimage("mandrill")

    m = color_moment_mathash(img)
    @test size(m) == (7, 6)
    h = color_moment_hash(img)
    @test length(h) == 42
    @test h == vec(m)
    @test color_moment_distance(h, h) == 0

    d_rot = color_moment_distance(h, color_moment_hash(imrotate(img, π/2)))
    d_blur = color_moment_distance(h, color_moment_hash(imfilter(img, Kernel.gaussian(2))))
    d_other = color_moment_distance(h, color_moment_hash(other))
    @test d_rot < 1e-6
    @test d_blur < d_other / 3
end

@testset "Test Marr-Hildreth hash" begin
    img = testimage("fabio_color_512.png")
    other = testimage("mandrill")

    k = parent(ImageHashes._marr_hildreth_kernel())
    @test size(k) == (17, 17)
    @test k == permutedims(k) && k == reverse(k)   # symmetric
    @test argmax(k) == CartesianIndex(9, 9)        # peak at the center

    m = marr_hildreth_mathash(img)
    @test size(m) == (24, 24)
    @test eltype(m) == Bool
    h = marr_hildreth_hash(img)
    @test h isa BigInt
    @test h == ImageHashes.reinterpret_bits_as_int(vec(m))
    @test marr_hildreth_hash(img) == h

    @test hamming_bitwise(h, marr_hildreth_hash(imresize(img, (200, 200)))) < 60
    @test hamming_bitwise(h, marr_hildreth_hash(imfilter(img, Kernel.gaussian(1)))) < 80
    @test hamming_bitwise(h, marr_hildreth_hash(other)) > 200
end

@testset "Test Radial variance hash" begin
    img = testimage("fabio_color_512.png")
    other = testimage("mandrill")

    m = radial_variance_mathash(img)
    @test size(m) == (8, 8)
    @test count(m) == 32                      # median threshold over 64 values
    h = radial_variance_hash(img)
    @test h isa UInt64
    @test h == ImageHashes.reinterpret_bits_as_int(vec(m))
    @test size(radial_variance_mathash(img; n_coefficients=88)) == (8, 11)
    @test_throws ArgumentError radial_variance_mathash(img; n_coefficients=12)
    @test_throws ArgumentError radial_variance_mathash(img; n_coefficients=96)

    # A 90° rotation is an exact circular shift of the radial variance profile...
    f = ImageHashes._radial_variance_features(img)
    f90 = ImageHashes._radial_variance_features(rotr90(img))
    @test isapprox(circshift(f, 90), f90; rtol=1e-3)
    # ...so the hash does not change.
    @test hamming_bitwise(h, radial_variance_hash(rotr90(img))) <= 2

    rotated = map(c -> isnan(c.r) ? zero(c) : c, imrotate(img, deg2rad(20), axes(img)))
    @test hamming_bitwise(h, radial_variance_hash(rotated)) <= 10
    @test hamming_bitwise(h, radial_variance_hash(imresize(img, (200, 200)))) <= 8
    @test hamming_bitwise(h, radial_variance_hash(other)) > 12
end

@testset "Test Crop resistant hash" begin
    img = testimage("fabio_color_512.png")
    other = testimage("mandrill")

    labels, boxes = crop_resistant_segments(img)
    @test size(labels) == (300, 300)
    @test maximum(labels) == length(boxes)
    sizes = [count(==(k), labels) for k in 1:length(boxes)]
    @test issorted(sizes; rev=true)
    @test all(>(500), sizes)

    h = crop_resistant_hash(img)
    @test h isa CropResistantHash{UInt64}
    @test length(h) == length(boxes)
    @test h.n_bits == 64
    @test all(b -> 1 <= b[1] <= b[2] <= 512 && 1 <= b[3] <= b[4] <= 512, h.bounding_boxes)
    @test length(crop_resistant_mathash(img)) == length(h)
    @test length(crop_resistant_hash(img; limit_segments=2)) == 2

    # Exact copy matches every segment with distance 0.
    @test crop_resistant_distance(h, h) == (length(h), 0)
    # A crop keeps matching, a different image does not.
    cropped = crop_resistant_hash(img[:, 200:end])
    @test crop_resistant_matches(cropped, h)
    @test !crop_resistant_matches(crop_resistant_hash(other), h)

    # A flat image has no segments: the whole image is used.
    flat = crop_resistant_hash(fill(RGB(0.5, 0.5, 0.5), 64, 64))
    @test length(flat) == 1
    @test flat.bounding_boxes == [(1, 64, 1, 64)]

    # Any hash function can be used.
    h16 = crop_resistant_hash(img; hash_func=x -> average_hash(x, 16), n_bits=256)
    @test h16.n_bits == 256
    @test crop_resistant_hash(img; hash_func=x -> average_hash(x, 16)).n_bits > 128
end

include("test_pdq_wavelet.jl")

end
