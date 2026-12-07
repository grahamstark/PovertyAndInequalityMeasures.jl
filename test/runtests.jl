using PovertyAndInequalityMeasures
using DataFrames
using Random
using Test
#
# Most of the expected values replicate examples from the World Bank
# 'Handbook on Poverty and Inequality' by Haughton and Khandker (2009).
#

const TOL = 0.00001

"`times` copies of each row of `a`, one after another."
vcn(a::AbstractMatrix, times::Integer) = repeat(a; inner = (times, 1))

@testset "WB Chapter 4 - Poverty" begin
    country_a = [1.0 100; 1.0 100; 1 150; 1 150]
    country_b = copy(country_a)
    country_b[1:2, 2] .= 124
    country_c = [1.0 100; 1.0 110; 1 150; 1 160]
    # the same as country_a, with 2 obs of weight 2 rather than 4 of weight 1
    country_a_2 = [2.0 100; 2.0 150]
    # a huge copy of country_c
    country_d = vcn(country_c, 100_000)
    # very unbalanced copy of country_c
    country_e = vcat(vcn(country_c[1:2, :], 10_000), [10_000 150; 10_000 160])
    line = 125.0

    pa = make_poverty(country_a, line)
    pb = make_poverty(country_b, line)
    pc = make_poverty(country_c, line)
    @test pa ≈ make_poverty(country_a_2, line)
    @test pc ≈ make_poverty(country_d, line)
    @test pc ≈ make_poverty(country_e, line)

    @test pa.headcount ≈ 0.5
    @test pb.headcount ≈ 0.5
    @test pb.gap ≈ 1.0 / 250.0
    @test isapprox(pc.gap, 0.080000, atol = TOL)
    @test pc.fgt_alphas == DEFAULT_FGT_ALPHAS
    @test isapprox(pc.foster_greer_thorbecke[1], 0.5000000, atol = TOL) # headcount
    @test isapprox(pc.foster_greer_thorbecke[2], 0.1984059, atol = TOL)
    @test isapprox(pc.foster_greer_thorbecke[3], 0.0800000, atol = TOL) # gap
    @test isapprox(pc.foster_greer_thorbecke[4], 0.0327530, atol = TOL)
    @test isapprox(pc.foster_greer_thorbecke[5], 0.0136000, atol = TOL)
    @test isapprox(pc.foster_greer_thorbecke[6], 0.0057192, atol = TOL)
    @test isapprox(pc.poverty_gap_gini, 0.5625000, atol = TOL)
    # SST = FGT(1) × (1 + Gini of gaps) = 0.08 × 1.5625 = 0.125
    # (version 1 wrongly multiplied by the headcount, giving 0.0625)
    @test isapprox(pc.shorrocks, 0.1250000, atol = TOL)
    @test pc.shorrocks ≈ pc.gap * (1 + pc.poverty_gap_gini)

    ppc = make_poverty_positive(country_c, line)
    @test isapprox(ppc.watts, 0.0877442, atol = TOL)
    @test isapprox(ppc.sen, 0.0900000, atol = TOL)
    @test isapprox(ppc.gini_amongst_poor, 0.0238095, atol = TOL)
    @test isapprox(time_to_exit(ppc, 0.05), 1.7548846, atol = TOL)
    @test time_to_exit(ppc.watts, 0.05) == time_to_exit(ppc, 0.05)
    @test ppc ≈ make_poverty_positive(country_e, line)

    # no-one poor: every measure is 0, not NaN
    nopoor = make_poverty(country_c, 50.0)
    @test nopoor.headcount == 0
    @test nopoor.gap == 0
    @test all(iszero, nopoor.foster_greer_thorbecke)
    @test nopoor.poverty_gap_gini == 0
    @test nopoor.shorrocks == 0
    nopoorp = make_poverty_positive(country_c, 50.0)
    @test nopoorp.watts == 0
    @test nopoorp.sen == 0
    @test nopoorp.gini_amongst_poor == 0
end

@testset "Input forms" begin
    country_c = [1.0 100; 1.0 110; 1 150; 1 160]
    line = 125.0
    pc = make_poverty(country_c, line)
    # vector of incomes, with and without weights
    @test make_poverty(country_c[:, 2], line) ≈ pc
    @test make_poverty(country_c[:, 2], line; weights = country_c[:, 1]) ≈ pc
    # integer data
    @test make_poverty([1 100; 1 110; 1 150; 1 160], line) ≈ pc
    # columns in other places, and views
    big = [0.0 100 1; 0 110 1; 0 150 1; 0 160 1]
    @test make_poverty(big, line; weightcol = 3, incomecol = 2) ≈ pc
    @test make_poverty(view(big, :, 2:3), line; weightcol = 2, incomecol = 1) ≈ pc
    # tables
    df = DataFrame(wt = country_c[:, 1], inc = country_c[:, 2])
    @test make_poverty(df, line; weightcol = :wt, incomecol = :inc) ≈ pc
    @test make_poverty(df, line; weightcol = "wt", incomecol = "inc") ≈ pc
    @test make_poverty((wt = country_c[:, 1], inc = country_c[:, 2]), line;
                       weightcol = :wt, incomecol = :inc) ≈ pc
    # integer FGT alphas
    @test make_poverty(country_c, line; fgt_alphas = [0, 1, 2]).foster_greer_thorbecke ≈
          pc.foster_greer_thorbecke[[1, 3, 5]]
    # the same for the other functions
    @test make_inequality(df; weightcol = :wt, incomecol = :inc) ≈ make_inequality(country_c)
    @test make_inequality_positive(country_c[:, 2]) ≈ make_inequality_positive(country_c)
    @test binify(df, 2; weightcol = :wt, incomecol = :inc) ≈ binify(country_c, 2)
    @test make_gini(country_c[:, 2]) ≈ make_inequality(country_c).gini
end

@testset "Bad input throws" begin
    good = [1.0 100; 1.0 110; 1 150; 1 160]
    line = 125.0
    for f in (d -> make_poverty(d, line), d -> make_poverty_positive(d, line),
              make_inequality, make_inequality_positive, make_gini, d -> binify(d, 10))
        # negative weight
        bad = copy(good); bad[2, 1] = -0.5
        @test_throws ArgumentError f(bad)
        # NaN and infinite values
        bad = copy(good); bad[3, 2] = NaN
        @test_throws ArgumentError f(bad)
        bad = copy(good); bad[1, 1] = Inf
        @test_throws ArgumentError f(bad)
        # weights summing to zero
        bad = copy(good); bad[:, 1] .= 0
        @test_throws ArgumentError f(bad)
        # no data
        @test_throws ArgumentError f(zeros(0, 2))
        # missing values throw unless skip_missing = true
        df = DataFrame(w = [1.0, missing, 1, 1], y = [100.0, 110, missing, 160])
        @test_throws ArgumentError f(df)
    end
    # the negative weight error says how many and where
    bad = [1.0 100; -1 110; 1 150; -2 160]
    err = try make_poverty(bad, line) catch e e end
    @test occursin("2 rows have a negative weight; the first is row 2", err.msg)
    # other argument errors
    @test_throws ArgumentError make_poverty(good, 0.0)
    @test_throws ArgumentError make_poverty(good, -1.0)
    @test_throws ArgumentError make_poverty(good, NaN)
    @test_throws ArgumentError make_poverty(good, line; fgt_alphas = [-1.0])
    @test_throws ArgumentError make_inequality_positive(good; atkinson_es = [-0.5])
    @test_throws DimensionMismatch make_poverty([100.0, 110], line; weights = [1.0])
    @test_throws ArgumentError make_poverty(good, line; weights = [1.0, 1, 1, 1])
    @test_throws ArgumentError make_poverty(good, line; weightcol = 3)
    @test_throws ArgumentError make_poverty(good[:, 2], line; weightcol = 1)
    df = DataFrame(w = good[:, 1], y = good[:, 2])
    @test_throws ArgumentError make_poverty(df, line)
    @test_throws ArgumentError make_poverty(df, line; weightcol = :w)
    @test_throws ArgumentError make_poverty("not data", line)
    @test_throws ArgumentError binify(good, 0)
    @test_throws ArgumentError time_to_exit(0.1, 0.0)
    # undefined measures
    @test_throws DomainError make_inequality([1.0 -100; 1 50])  # total income negative
    @test_throws DomainError make_gini([1.0 0; 1 0])            # total income zero
end

@testset "Missing values and diagnostics" begin
    df = DataFrame(w = [1.0, missing, 1, 1, 1, 0, 2],
                   y = [100.0, 110, missing, 160, -20, -5, 0])
    p = make_poverty(df, 125.0; weightcol = :w, incomecol = :y, skip_missing = true)
    d = p.diagnostics
    @test d.n_rows == 7
    @test d.n_missing == 2
    @test d.n_used == 5
    @test d.n_zero_weight == 1
    @test d.n_negative_income == 2
    @test d.n_zero_income == 1
    @test d.population == 5.0
    @test d.negative_income_population == 1.0
    @test d.zero_income_population == 2.0
    # the rows left out make no difference
    clean = [1.0 100; 1 160; 1 -20; 0 -5; 2 0]
    @test p ≈ make_poverty(clean, 125.0)
    @test make_poverty(clean, 125.0).diagnostics.n_missing == 0
    # missing is the only thing skip_missing lets through
    df2 = DataFrame(w = [1.0, missing, -1], y = [100.0, 110, 120])
    @test_throws ArgumentError make_poverty(df2, 125.0; weightcol = :w, incomecol = :y, skip_missing = true)
    df3 = DataFrame(w = [missing, missing], y = [100.0, 110])
    @test_throws ArgumentError make_poverty(df3, 125.0; weightcol = :w, incomecol = :y, skip_missing = true)
end

@testset "Zero and negative incomes" begin
    line = 100.0
    mixed = hcat(ones(10), [-50.0, 0, 50, 150, 200, 210, 220, 230, 240, 250])
    # measures for any income work...
    p = make_poverty(mixed, line)
    @test p.headcount ≈ 3 / 10
    # ... and gaps are not capped at 1: -50 has a gap of 1.5
    @test p.gap ≈ (1.5 + 1.0 + 0.5) / 10
    @test p.foster_greer_thorbecke[5] ≈ (1.5^2 + 1 + 0.25) / 10
    @test p.shorrocks ≈ p.gap * (1 + p.poverty_gap_gini)
    iq = make_inequality(mixed)
    @test iq.diagnostics.n_negative_income == 1
    @test iq.diagnostics.n_zero_income == 1
    # Gini against the mean absolute difference: G = Σ_i Σ_j |y_i - y_j| / (2 n² μ)
    y = mixed[:, 2]
    @test iq.gini ≈ sum(abs.(y .- y')) / (2 * length(y)^2 * (sum(y) / length(y)))
    # but the Palma ratio is undefined if the bottom 40% have a negative share,
    # and then make_inequality throws
    @test_throws DomainError make_inequality([1.0 -50; 1 0; 1 50; 1 150; 1 200])
    # deeper losses show in FGT(α > 0)
    deeper = copy(mixed); deeper[1, 2] = -150
    @test make_poverty(deeper, line).gap > p.gap
    # measures for positive incomes only throw on zero ...
    @test_throws ArgumentError make_poverty_positive(mixed[2:end, :], line)
    @test_throws ArgumentError make_inequality_positive(mixed[2:end, :])
    # ... and on negative incomes
    neg = [1.0 -50; 1 50; 1 150]
    @test_throws ArgumentError make_poverty_positive(neg, line)
    @test_throws ArgumentError make_inequality_positive(neg)
    # positive_in_all
    base = [10.0, -5, 0, 20, 30]
    reform = [10.0, 5, 3, -1, 30]
    @test positive_in_all(base, reform) == [true, false, false, false, true]
    @test positive_in_all(hcat(base, reform)) == [true, false, false, false, true]
    @test positive_in_all(base) == [true, false, false, true, true]
    @test_throws DimensionMismatch positive_in_all(base, reform[1:4])
    @test_throws ArgumentError positive_in_all([1.0, NaN])
    @test_throws ArgumentError positive_in_all([1.0, missing])
    @test_throws ArgumentError positive_in_all()
    # the subset gives the same population in every run
    keep = positive_in_all(base, reform)
    @test make_inequality_positive(base[keep]).population ==
          make_inequality_positive(reform[keep]).population
end

#
# Reproduce WB Table 6.3 with various combinations of weights and data.
# Note the table has errors:
#
#    1. it uses log10, not ln, for Theil;
#    2. it has N in the wrong place for GE(2): outside the bracket.
#
@testset "WB Chapter 6 - Inequality" begin
    c1 = [1.0 10; 1 15; 1 20; 1 25; 1 40; 1 20; 1 30; 1 35; 1 45; 1 90]
    # copies of c1, to check the weighting
    c2 = vcn(c1, 2)
    c3 = copy(c1); c3[:, 1] .= 10_000.0
    c4 = copy(c1); c4[:, 1] .= 2.0
    # very unbalanced copy of c1
    c64k = vcat(vcn(c1[1:6, :], 100_000), hcat(fill(100_000.0, 4), c1[7:10, 2]))

    iq1 = make_inequality(c1)
    ip1 = make_inequality_positive(c1)
    for c in (c2, c3, c4, c64k)
        iq = make_inequality(c)
        @test iq.gini ≈ iq1.gini
        @test iq.hoover ≈ iq1.hoover
        @test iq.palma ≈ iq1.palma
        @test iq.median ≈ iq1.median
        @test iq.average_income ≈ iq1.average_income
        @test iq.deciles[:, 1:3] ≈ iq1.deciles[:, 1:3]
        ip = make_inequality_positive(c)
        @test ip.theil_l ≈ ip1.theil_l
        @test ip.theil_t ≈ ip1.theil_t
        @test ip.generalised_entropy ≈ ip1.generalised_entropy
        @test ip.atkinson ≈ ip1.atkinson
    end
    df = DataFrame(income = c1[:, 2], weight = c1[:, 1])
    @test make_inequality(df; weightcol = :weight, incomecol = :income) ≈ iq1
    @test make_inequality_positive(df; weightcol = :weight, incomecol = :income) ≈ ip1

    @test isapprox(iq1.gini, 0.3272727, atol = TOL)
    @test isapprox(iq1.hoover, 0.2363636, atol = TOL)
    # sorted: 10 15 20 20 25 30 35 40 45 90, total 330
    @test iq1.palma ≈ 90 / 65
    @test iq1.median ≈ 25 # the income of the person at the 50% point
    @test iq1.total_income ≈ 330
    @test iq1.average_income ≈ 33
    @test iq1.population ≈ 10

    @test isapprox(ip1.theil_l, 0.1792203, atol = TOL)
    @test isapprox(ip1.theil_t, 0.1830644, atol = TOL)
    @test ip1.generalised_entropy_alphas == DEFAULT_ENTROPIES
    @test isapprox(ip1.generalised_entropy[1], 0.1883288, atol = TOL)
    @test isapprox(ip1.generalised_entropy[2], 0.1954897, atol = TOL)
    @test isapprox(ip1.generalised_entropy[3], 0.2047211, atol = TOL)
    @test isapprox(ip1.generalised_entropy[4], 0.2162534, atol = TOL)
    @test isapprox(ip1.generalised_entropy[5], 0.2303812, atol = TOL)
    @test isapprox(ip1.generalised_entropy[6], 0.2474728, atol = TOL)
    @test ip1.atkinson_es == DEFAULT_ATKINSON_ES
    @test isapprox(ip1.atkinson[1], 0.0446396, atol = TOL)
    @test isapprox(ip1.atkinson[2], 0.0869155, atol = TOL)
    @test isapprox(ip1.atkinson[3], 0.1267328, atol = TOL)
    @test isapprox(ip1.atkinson[4], 0.1640783, atol = TOL)
    @test isapprox(ip1.atkinson[5], 0.1989991, atol = TOL)
    @test isapprox(ip1.atkinson[6], 0.2315817, atol = TOL)
    @test isapprox(ip1.atkinson[7], 0.2619332, atol = TOL)
    @test isapprox(ip1.atkinson[8], 0.2901688, atol = TOL)
    @test isapprox(ip1.atkinson[9], 0.3164032, atol = TOL)

    # identities
    y = c1[:, 2]
    μ = sum(y) / length(y)
    cv = sqrt(sum((y .- μ) .^ 2) / length(y)) / μ
    ipx = make_inequality_positive(c1; generalised_entropy_alphas = [0, 1, 2, -1],
                                   atkinson_es = [0, 1])
    @test ipx.generalised_entropy[1] ≈ ipx.theil_l
    @test ipx.generalised_entropy[2] ≈ ipx.theil_t
    @test ipx.generalised_entropy[3] ≈ cv^2 / 2
    @test ipx.generalised_entropy[4] ≈ (sum(μ ./ y) / length(y) - 1) / 2
    @test ipx.atkinson[1] ≈ 0 atol = 1e-12
    @test ipx.atkinson[2] ≈ 1 - exp(-ipx.theil_l)
    @test make_gini(c1) ≈ sum(abs.(y .- y')) / (2 * length(y)^2 * μ)
end

@testset "Theil decomposition" begin
    c1 = [1.0 10; 1 15; 1 20; 1 25; 1 40; 2 20; 1 30; 3 35; 1 45; 1 90]
    whole = make_inequality_positive(c1)
    g1 = make_inequality_positive(c1[1:4, :])
    g2 = make_inequality_positive(c1[5:10, :])
    d = add_decomposed_theil(whole, [g1, g2])
    @test d.within_l + d.between_l ≈ whole.theil_l
    @test d.within_t + d.between_t ≈ whole.theil_t
    @test d.between_l > 0
    # groups that don't cover the population
    @test_throws ArgumentError add_decomposed_theil(whole, [g1])
end

@testset "Decile Tests" begin
    Random.seed!(1234)
    n = 1000
    r = rand(n)
    rs = sort(r)
    rc = cumsum(rs)
    d = DataFrame(w = fill(1.0, n), i = r)
    eq = make_inequality(d; weightcol = :w, incomecol = :i)
    @test rc[100] / 100 ≈ eq.deciles[1, 4]
    @test rs[100] ≈ eq.deciles[1, 3]
    @test (rc[1000] - rc[900]) / 100 ≈ eq.deciles[10, 4]
    @test rs[1000] ≈ eq.deciles[10, 3]
    @test rs[900] ≈ eq.deciles[9, 3]
end

@testset "Decile Tests: units straddling boundaries" begin
    Random.seed!(5678)
    # 3 units, weights 1,2,1: the middle one straddles the 50% boundary and is split.
    b = binify([1.0, 2.0, 3.0], 2; weights = [1.0, 2.0, 1.0])
    @test b[:, 1] ≈ [0.5, 1.0]
    @test b[:, 4] ≈ [1.5, 2.5]   # (1+2)/2, (2+3)/2
    @test b[1, 3] ≈ 2.0          # the unit at the median
    @test b[1, 2] ≈ 3.0 / 8.0    # income below the median: 1*1 + 1*2, of 8
    # one heavy unit spanning several bins
    d = DataFrame(w = [22.0, 1, 1, 1, 1, 1, 1, 1, 1, 1], i = [1.0, 2, 2, 2, 2, 2, 2, 2, 2, 2])
    b = binify(d, 10; weightcol = :w, incomecol = :i)
    @test b[:, 1] ≈ collect(0.1:0.1:1.0)
    @test b[1:7, 4] ≈ fill(1.0, 7) # 31 people, 3.1 per bin: the heavy unit fills 22/3.1 bins
    @test b[8, 4] ≈ (0.3 * 1 + 2.8 * 2) / 3.1
    @test b[9:10, 4] ≈ [2.0, 2.0]
    # every bin holds exactly 1/n of the population, so the bin means
    # average back to the overall mean
    for n in [5, 10, 50]
        w = rand(500) .* 1000
        inc = randn(500) .* 100 .+ 500
        b = binify(inc, n; weights = w)
        @test sum(b[:, 4]) / n ≈ sum(w .* inc) / sum(w)
        @test b[:, 1] ≈ collect(1:n) ./ n
    end
    # if no unit's income rises, no bin's mean can rise (fails if boundary
    # units are assigned wholly to one bin)
    for trial in 1:20
        w = rand(300) .* 2000
        inc = rand(300) .* 1000
        cut = inc .- (rand(300) .< 0.3) .* rand(300) .* 20
        b1 = binify(inc, 10; weights = w)
        b2 = binify(cut, 10; weights = w)
        @test all(b2[:, 4] .<= b1[:, 4] .+ 1e-9)
    end
end
