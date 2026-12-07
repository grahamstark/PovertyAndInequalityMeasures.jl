#
# Checks for the proposed measures in AdditionalMeasures.jl. Not part of the
# package's test suite. Run from the package directory with:
#
#     julia --project=. proposals/test_additional_measures.jl
#
# The checks compare against the package where a measure overlaps with it,
# and otherwise against identities that the literature says must hold.
#
using PovertyAndInequalityMeasures
using Random
using Test

include(joinpath(@__DIR__, "AdditionalMeasures.jl"))
using .AdditionalMeasures

Random.seed!(42)

# World Bank Table 6.3 data; sorted: 10 15 20 20 25 30 35 40 45 90, total 330
const Y1 = [10.0, 15, 20, 25, 40, 20, 30, 35, 45, 90]
const W1 = ones(10)

@testset "quantiles, shares and ratios" begin
    @test weighted_quantile(Y1, W1, 0.5) == make_inequality(Y1).median
    @test weighted_quantile(Y1, W1, 0.1) == 10
    @test weighted_quantile(Y1, W1, 1.0) == 90
    @test percentile_ratio(Y1, W1, 0.9, 0.1) == 45 / 10
    # Lorenz points agree with the package's deciles
    d = binify(Y1, 10)
    for k in 1:10
        @test lorenz_point(Y1, W1, k / 10) ≈ d[k, 2]
    end
    # and for weighted random data, including straddling units
    y = rand(200) .* 1000; w = rand(200) .* 50
    d = binify(y, 10; weights = w)
    for k in 1:10
        @test lorenz_point(y, w, k / 10) ≈ d[k, 2]
    end
    @test s80_s20(Y1, W1) ≈ (135 / 330) / (25 / 330)
    @test top_share(Y1, W1, 0.1) ≈ 90 / 330
    @test income_share(Y1, W1, 0.0, 1.0) ≈ 1
    # duplicating every observation, or scaling weights, changes nothing
    @test s80_s20(vcat(Y1, Y1), ones(20)) ≈ s80_s20(Y1, W1)
    @test s80_s20(Y1, 7 .* W1) ≈ s80_s20(Y1, W1)
    # CV² / 2 = GE(2)
    ip = make_inequality_positive(y; weights = w, generalised_entropy_alphas = [2.0])
    @test coefficient_of_variation(y, w)^2 / 2 ≈ ip.generalised_entropy[1]
end

@testset "welfare" begin
    y = rand(300) .* 1000 .+ 1; w = rand(300) .* 20
    ip = make_inequality_positive(y; weights = w, atkinson_es = [0.5, 1.0, 2.0])
    μ = sum(w .* y) / sum(w)
    for (k, e) in enumerate([0.5, 1.0, 2.0])
        @test ede_income(y, w, e) ≈ μ * (1 - ip.atkinson[k])
    end
    @test ede_income(y, w, 0) ≈ μ
    @test ede_income(y, w, 2) ≈ sum(w) / sum(w ./ y) # harmonic mean
    @test sen_welfare(y, w) ≈ μ * (1 - make_gini(y; weights = w))
    @test relative_poverty_line(Y1, W1) ≈ 0.6 * 25
    @test relative_poverty_line(Y1, W1; statistic = :mean, fraction = 0.5) ≈ 16.5
end

@testset "progressivity and redistribution" begin
    y = rand(500) .* 1000 .+ 100; w = rand(500) .* 20
    # concentration index of income ranked by itself is the Gini
    @test concentration_index(y, y, w) ≈ make_gini(y; weights = w)
    @test concentration_index(Y1, Y1, W1) ≈ make_gini(Y1)
    # anything constant has a concentration index of zero
    @test abs(concentration_index(fill(5.0, 500), y, w)) < 1e-12
    # proportional tax: Kakwani 0, no redistribution
    @test abs(kakwani_index(y, 0.2 .* y, w)) < 1e-12
    rs = reynolds_smolensky(y, 0.8 .* y, w)
    @test abs(rs.redistribution) < 1e-12
    @test abs(rs.reynolds_smolensky) < 1e-12
    # progressive tax with no reranking: 20% above an allowance of 300
    tax = 0.2 .* max.(y .- 300, 0)
    post = y .- tax
    K = kakwani_index(y, tax, w)
    @test K > 0
    rs = reynolds_smolensky(y, post, w)
    @test abs(rs.reranking) < 1e-12
    @test rs.redistribution ≈ rs.reynolds_smolensky
    t = sum(w .* tax) / sum(w .* y)
    @test rs.reynolds_smolensky ≈ t / (1 - t) * K # Lambert (2001), ch. 7
    # a tax that reranks people: reranking is positive and the identity holds
    post2 = y .- tax .+ 50 .* randn(500)
    rs2 = reynolds_smolensky(y, post2, w)
    @test rs2.reranking > 0
    @test rs2.redistribution ≈ rs2.reynolds_smolensky - rs2.reranking
    # ties in the ranking variable get their average rank, so order doesn't matter
    x = [1.0, 2, 3, 4]; r = [1.0, 1, 2, 2]
    @test concentration_index(x, r, ones(4)) ≈ concentration_index([2.0, 1, 4, 3], r, ones(4))
end

@testset "more poverty indices" begin
    y = rand(400) .* 1000 .+ 1; w = rand(400) .* 20
    z = 400.0
    # CHU is continuous at β = 0
    @test chu_poverty(y, w, z, 1e-7) ≈ chu_poverty(y, w, z, 0.0) atol = 1e-6
    # Chakravarty and CHU with the same parameter: 1 - CHU = (1 - Chak)^(1/e)
    for e in (0.25, 0.5, 0.75)
        @test 1 - chu_poverty(y, w, z, e) ≈ (1 - chakravarty_poverty(y, w, z, e))^(1 / e)
    end
    # nobody poor: all zero
    @test chu_poverty(y, w, 0.5, 0.5) ≈ 0 atol = 1e-12
    @test chakravarty_poverty(y, w, 0.5, 0.5) ≈ 0 atol = 1e-12
    # Takayama is the Gini of censored incomes
    @test takayama_poverty(y, w, z) ≈ make_gini(min.(y, z); weights = w)
    # TIP curve: ends at FGT(1), flat after the headcount
    p = make_poverty(y, z; weights = w)
    tip = tip_curve(y, w, z)
    @test tip[end, 2] ≈ p.gap
    @test tip[1, :] == [0.0, 0.0]
    k = findfirst(>=(p.headcount - 1e-12), tip[:, 1])
    @test all(tip[k:end, 2] .≈ p.gap)
    @test all(diff(tip[:, 2]) .>= 0)
    # deficit curves: order 1 is the headcount, order 2 is z × FGT(1)
    lines = [200.0, 400.0, 600.0]
    @test poverty_deficit_curve(y, w, lines) ≈
          [make_poverty(y, l; weights = w).headcount for l in lines]
    @test poverty_deficit_curve(y, w, lines; order = 2) ≈
          [l * make_poverty(y, l; weights = w).gap for l in lines]
    # dominance: giving everyone more can only reduce poverty
    @test poverty_dominance(y .+ 10, w, y, w, lines) == :a_less_poverty
    @test poverty_dominance(y, w, y, w, lines) == :equal
    # positivity rules
    @test_throws ArgumentError chu_poverty([-1.0, 5], [1.0, 1], 3.0, 0.5)
    @test_throws ArgumentError chu_poverty([0.0, 5], [1.0, 1], 3.0, -1.0)
    @test_throws ArgumentError chakravarty_poverty([-1.0, 5], [1.0, 1], 3.0, 0.5)
end

@testset "generalised Gini and polarisation" begin
    y = rand(300) .* 1000; w = rand(300) .* 20
    @test generalised_gini(y, w, 2) ≈ make_gini(y; weights = w)
    @test generalised_gini(Y1, W1, 2) ≈ make_gini(Y1)
    @test abs(generalised_gini(fill(3.0, 10), W1, 3)) < 1e-12
    # more weight on the bottom: for this right-skewed data G(3) > G(2)
    @test generalised_gini(Y1, W1, 3) > generalised_gini(Y1, W1, 2)
    @test abs(wolfson_polarisation(fill(3.0, 10), W1)) < 1e-12
    # a two-point distribution split at the median is more polarised than a
    # uniform spread with the same mean
    @test wolfson_polarisation([1.0, 1, 1, 1, 1, 9, 9, 9, 9, 9], W1) >
          wolfson_polarisation(collect(1.0:9.0) .* 1, ones(9))
end

@testset "Alkire-Foster" begin
    # 4 people, 3 equally weighted dimensions, k = 1/3
    D = [1 0 0;
         1 1 0;
         0 0 0;
         1 1 1]
    v = fill(1 / 3, 3)
    af = alkire_foster(D, v, 1 / 3, ones(4))
    @test af.headcount ≈ 3 / 4
    @test af.intensity ≈ (1 / 3 + 2 / 3 + 1) / 3
    @test af.adjusted_headcount ≈ af.headcount * af.intensity
    # k = 2/3 leaves out person 1
    af2 = alkire_foster(D, v, 2 / 3, ones(4))
    @test af2.headcount ≈ 2 / 4
    @test af2.intensity ≈ (2 / 3 + 1) / 2
    # M0 = mean censored deprivation score
    @test af2.adjusted_headcount ≈ (0 + 2 / 3 + 0 + 1) / 4
    @test_throws ArgumentError alkire_foster(D, [0.5, 0.5, 0.5], 1 / 3, ones(4))
end
