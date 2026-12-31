# Tests for PDQ and wavelet hashes. Meant to be `include`d from runtests.jl
# (which loads ImageHashes, Test and TestImages).
using Images

@testset "PDQ hash" begin
    img = testimage("fabio_color_256.png")
    other = testimage("mandrill")

    m = pdq_mathash(img)
    @test size(m) == (16, 16)
    @test eltype(m) == Bool
    @test 120 <= count(m) <= 128            # median threshold -> about half the bits

    h = pdq_hash(img)
    @test h isa BigInt
    @test h == pdq_hash(img)                # deterministic
    @test ndigits(h, base=2) <= 256

    hx = pdq_hex(img)
    @test length(hx) == 64
    @test pdq_hex_to_mathash(hx) == m
    # Reference value from the official implementation (python `pdqhash`)
    @test hx == "5b92c915cd3bce6d8631592c38c2f463c2b2f1d6e1ac0a4dd72cb48118f6f3b9"

    h2, q = pdq_hash_and_quality(img)
    @test h2 == h
    @test 0 <= q <= 100
    @test q >= 50
    flat = fill(RGB(0.5, 0.5, 0.5), 128, 128)
    @test pdq_hash_and_quality(flat)[2] == 0

    blurred = imfilter(img, Kernel.gaussian(1.5))
    resized = imresize(img, (200, 180))
    @test hamming_bitwise(h, pdq_hash(blurred)) <= 20
    @test hamming_bitwise(h, pdq_hash(resized)) <= 32
    @test hamming_bitwise(h, pdq_hash(other)) >= 80

    gray = Gray.(img)
    @test hamming_bitwise(h, pdq_hash(gray)) <= 8

    @testset "dihedral" begin
        transforms = Dict(:original => identity, :rotate90 => rotl90, :rotate180 => rot180,
                          :rotate270 => rotr90, :flipx => x -> reverse(x, dims=1),
                          :flipy => x -> reverse(x, dims=2), :flipplus1 => permutedims,
                          :flipminus1 => x -> rot180(permutedims(x)))
        dh = pdq_dihedral_hashes(img)
        @test length(dh) == 8
        @test Dict(dh)[:original] == h
        for (kind, hk) in dh
            @test hamming_bitwise(hk, pdq_hash(transforms[kind](img))) <= 48
            # the matching variant is much closer than the original hash
            kind == :original || @test hamming_bitwise(hk, pdq_hash(transforms[kind](img))) <
                                       hamming_bitwise(h, pdq_hash(transforms[kind](img)))
        end
    end
end

@testset "Wavelet hash" begin
    img = testimage("fabio_color_256.png")
    other = testimage("mandrill")

    m = wavelet_mathash(img)
    @test size(m) == (8, 8)
    @test eltype(m) == Bool
    @test size(wavelet_mathash(img, 16)) == (16, 16)
    @test_throws ArgumentError wavelet_mathash(img, 12)

    h = wavelet_hash(img)
    @test h isa UInt64
    @test wavelet_hash(img, 16) isa BigInt
    @test h == wavelet_hash(img)

    # Haar DWT round trip
    x = rand(32, 32)
    LL, details = ImageHashes._haar_wavedec2(x, 5)
    @test size(LL) == (1, 1)
    @test ImageHashes._haar_waverec2(LL, details) ≈ x

    @test m == wavelet_mathash(Gray.(img))
    @test hamming_bitwise(h, wavelet_hash(imfilter(img, Kernel.gaussian(1.5)))) <= 6
    @test hamming_bitwise(h, wavelet_hash(imresize(img, (200, 180)))) <= 10
    @test hamming_bitwise(h, wavelet_hash(other)) >= 16
end
