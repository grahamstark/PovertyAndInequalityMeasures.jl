#
# PROPOSED additional measures for PovertyAndInequalityMeasures.jl.
#
# This file is NOT part of the package: nothing in src/ includes it, and it
# is not loaded by `using PovertyAndInequalityMeasures`. It's here to be read
# alongside the papers, checked, and then moved into the package (or not).
#
# Written by Claude (Anthropic) on 7 December 2026. The formulas are from
# memory of the literature cited in each docstring: check every one against
# its source before relying on it. test_additional_measures.jl checks them
# against the package and against identities that must hold, but an identity
# can hold for a formula that is still not the one in the paper.
#
# Conventions, the same as the package:
#
# * every function takes a vector of incomes `y` and a vector of weights `w`;
# * weights must be non-negative and sum to more than zero; incomes must be
#   finite. Anything else throws;
# * measures that need positive (or non-negative) incomes say so, and throw
#   if they don't get them.
#
# To try it:
#
#     include("proposals/AdditionalMeasures.jl")
#     using .AdditionalMeasures
#
module AdditionalMeasures

export weighted_quantile, percentile_ratio, lorenz_point, income_share,
       s80_s20, top_share, coefficient_of_variation,
       ede_income, sen_welfare, relative_poverty_line,
       concentration_index, kakwani_index, reynolds_smolensky,
       chu_poverty, chakravarty_poverty, takayama_poverty,
       tip_curve, poverty_deficit_curve, poverty_dominance,
       generalised_gini, wolfson_polarisation, alkire_foster

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

function check(y::AbstractVector, w::AbstractVector)
    length(y) == length(w) || throw(DimensionMismatch("$(length(y)) incomes but $(length(w)) weights"))
    isempty(y) && throw(ArgumentError("there is no data"))
    all(isfinite, y) || throw(ArgumentError("incomes must be finite"))
    all(x -> isfinite(x) && x >= 0, w) || throw(ArgumentError("weights must be finite and non-negative"))
    sum(w) > 0 || throw(ArgumentError("the weights sum to zero"))
end

# incomes and weights sorted by income, as Float64
function sorted(y::AbstractVector, w::AbstractVector)
    check(y, w)
    p = sortperm(y)
    return Float64.(y[p]), Float64.(w[p])
end

wmean(y, w) = sum(w .* y) / sum(w)

function require_positive(y, what)
    all(>(0), y) || throw(ArgumentError("$what needs every income to be positive"))
end

function require_nonnegative(y, what)
    all(>=(0), y) || throw(ArgumentError("$what needs every income to be zero or more"))
end

# Gini on sorted data: the same formula as the package
function gini_sorted(y, w)
    W = sum(w); Y = sum(w .* y)
    Y > 0 || throw(DomainError(Y, "the Gini coefficient needs positive total income"))
    lorenz = 0.0; cum = 0.0
    for i in eachindex(y)
        wy = w[i] * y[i]
        cum += wy
        lorenz += w[i] * (2cum - wy)
    end
    return 1 - lorenz / (Y * W)
end

# Fractional rank of each observation in the distribution of `r`: the
# midpoint of its slice of the cumulative population, F_{i-1} + w_i/2W.
# Tied values of `r` all get the average rank of their group, so the result
# doesn't depend on the order of ties. (O'Donnell et al. 2008, ch. 8; Lerman
# and Yitzhaki 1989.) Returned in the original order.
function fractional_rank(r::AbstractVector, w::AbstractVector)
    p = sortperm(r)
    W = sum(w)
    R = zeros(length(r))
    cum = 0.0
    i = 1
    n = length(r)
    while i <= n
        j = i
        while j < n && r[p[j+1]] == r[p[i]]
            j += 1
        end
        groupw = sum(w[p[k]] for k in i:j)
        mid = (cum + groupw / 2) / W # midpoint of the tied group
        for k in i:j
            R[p[k]] = mid
        end
        cum += groupw
        i = j + 1
    end
    return R
end

# ---------------------------------------------------------------------------
# quantiles, shares and ratios
# ---------------------------------------------------------------------------

"""
    weighted_quantile(y, w, p)

The income of the person at point `p` (0 < p ≤ 1) of the weighted population:
the smallest income whose cumulative population share reaches `p`. There's no
interpolation. This is the same definition as the package's `median`.

There are many other definitions (Hyndman and Fan 1996 list nine for unweighted
data). For survey data with many observations they hardly differ, but for
small samples they do, so whichever is used should be documented.
"""
function weighted_quantile(y::AbstractVector, w::AbstractVector, p::Real)
    0 < p <= 1 || throw(ArgumentError("p must be in (0, 1]; got $p"))
    ys, ws = sorted(y, w)
    target = p * sum(ws)
    tol = sum(ws) * sqrt(eps(Float64))
    cum = 0.0
    for i in eachindex(ys)
        cum += ws[i]
        cum >= target - tol && return ys[i]
    end
    return ys[end]
end

"""
    percentile_ratio(y, w, hi, lo)

The ratio of two quantiles, such as P90/P10 (`hi = 0.9`, `lo = 0.1`). Throws if
the lower quantile isn't positive.
"""
function percentile_ratio(y::AbstractVector, w::AbstractVector, hi::Real, lo::Real)
    qlo = weighted_quantile(y, w, lo)
    qlo > 0 || throw(DomainError(qlo, "the lower quantile must be positive"))
    return weighted_quantile(y, w, hi) / qlo
end

"""
    lorenz_point(y, w, p)

The Lorenz curve at population share `p`: the share of total income held by
the poorest `p` of the population. A person straddling `p` is split in
proportion, as in the package's `binify`. Needs positive total income.
"""
function lorenz_point(y::AbstractVector, w::AbstractVector, p::Real)
    0 <= p <= 1 || throw(ArgumentError("p must be in [0, 1]; got $p"))
    ys, ws = sorted(y, w)
    W = sum(ws); Y = sum(ws .* ys)
    Y > 0 || throw(DomainError(Y, "income shares need positive total income"))
    target = p * W
    cumw = 0.0; cumy = 0.0
    for i in eachindex(ys)
        if cumw + ws[i] >= target
            return (cumy + (target - cumw) * ys[i]) / Y
        end
        cumw += ws[i]
        cumy += ws[i] * ys[i]
    end
    return 1.0
end

"""
    income_share(y, w, lo, hi)

The share of total income held by those between population shares `lo` and
`hi`: for example the top decile is `income_share(y, w, 0.9, 1.0)`.
"""
income_share(y, w, lo::Real, hi::Real) = lorenz_point(y, w, hi) - lorenz_point(y, w, lo)

"""
    s80_s20(y, w)

The income quintile share ratio: the income share of the top 20% divided by that
of the bottom 20%. One of the EU's headline indicators (Eurostat). Throws if
the bottom share isn't positive.
"""
function s80_s20(y::AbstractVector, w::AbstractVector)
    bottom = lorenz_point(y, w, 0.2)
    bottom > 0 || throw(DomainError(bottom, "the bottom 20% must have a positive income share"))
    return (1 - lorenz_point(y, w, 0.8)) / bottom
end

"""
    top_share(y, w, p)

The share of total income held by the richest `p` of the population, such as
`p = 0.01` for the top 1%. Note that household surveys are known to understate
top incomes; see the literature on combining surveys with tax data.
"""
top_share(y::AbstractVector, w::AbstractVector, p::Real) = 1 - lorenz_point(y, w, 1 - p)

"""
    coefficient_of_variation(y, w)

The standard deviation (population form, dividing by the total weight) over
the mean. Equal to `sqrt(2 * GE(2))`.
"""
function coefficient_of_variation(y::AbstractVector, w::AbstractVector)
    check(y, w)
    μ = wmean(y, w)
    μ > 0 || throw(DomainError(μ, "the coefficient of variation needs a positive mean"))
    return sqrt(wmean((y .- μ) .^ 2, w)) / μ
end

# ---------------------------------------------------------------------------
# welfare
# ---------------------------------------------------------------------------

"""
    ede_income(y, w, ε)

The equally distributed equivalent income for inequality aversion `ε ≥ 0`:
the income which, if everyone had it, would give the same social welfare as
the actual distribution. Equal to `mean * (1 - Atkinson(ε))`: the mean for
ε = 0, the geometric mean for ε = 1, and the harmonic mean for ε = 2.
Needs positive incomes for ε ≥ 1 (and, as in the package, for all ε here).

Atkinson (1970).
"""
function ede_income(y::AbstractVector, w::AbstractVector, ε::Real)
    check(y, w)
    ε >= 0 || throw(ArgumentError("ε must be non-negative"))
    require_positive(y, "the equally distributed equivalent income")
    if ε == 1
        return exp(wmean(log.(y), w))
    else
        return wmean(y .^ (1 - ε), w)^(1 / (1 - ε))
    end
end

"""
    sen_welfare(y, w)

Sen's welfare index, `mean * (1 - Gini)`. It ranks distributions by mean
income adjusted for inequality. Sen (1976b, "Real national income").
"""
function sen_welfare(y::AbstractVector, w::AbstractVector)
    ys, ws = sorted(y, w)
    return wmean(ys, ws) * (1 - gini_sorted(ys, ws))
end

"""
    relative_poverty_line(y, w; fraction = 0.6, statistic = :median)

A poverty line set at `fraction` of the weighted median (or mean, with
`statistic = :mean`). The UK and EU standard is 60% of the median.

When comparing a reform with a base, remember that a relative line can move
with the reform. Whether to hold the line at its base value is a choice that
should be stated.
"""
function relative_poverty_line(y::AbstractVector, w::AbstractVector;
                               fraction::Real = 0.6, statistic::Symbol = :median)
    fraction > 0 || throw(ArgumentError("fraction must be positive"))
    m = if statistic == :median
        weighted_quantile(y, w, 0.5)
    elseif statistic == :mean
        check(y, w); wmean(y, w)
    else
        throw(ArgumentError("statistic must be :median or :mean"))
    end
    m > 0 || throw(DomainError(m, "the $statistic must be positive"))
    return fraction * m
end

# ---------------------------------------------------------------------------
# progressivity and redistribution
# ---------------------------------------------------------------------------

"""
    concentration_index(x, rankby, w)

The concentration index of `x` when people are ranked by `rankby`: twice the
area between the diagonal and the concentration curve. Computed as
`2 cov(x, R) / mean(x)`, where `R` is the weighted fractional rank in
`rankby`, with ties given their average rank.

With `rankby = x` it is the Gini coefficient. It can be negative, when `x` is
concentrated among those low in the ranking (benefits, for example).

Kakwani (1977); Lambert (2001), ch. 2; O'Donnell et al. (2008), ch. 8.
"""
function concentration_index(x::AbstractVector, rankby::AbstractVector, w::AbstractVector)
    check(x, w); check(rankby, w)
    μ = wmean(x, w)
    μ != 0 || throw(DomainError(μ, "the concentration index needs a non-zero mean"))
    R = fractional_rank(rankby, w)
    Rbar = wmean(R, w)
    return 2 * wmean((x .- μ) .* (R .- Rbar), w) / μ
end

"""
    kakwani_index(pre, tax, w)

Kakwani's index of tax progressivity: the concentration index of the tax
(ranked by pre-tax income) minus the Gini of pre-tax income. Positive for a
progressive tax, zero for a proportional one, negative for a regressive one.

For a benefit, pass it as a negative tax, or use `concentration_index`
directly and compare with the Gini.

Kakwani (1977); Lambert (2001), ch. 7.
"""
function kakwani_index(pre::AbstractVector, tax::AbstractVector, w::AbstractVector)
    sum(w .* tax) > 0 || throw(DomainError(sum(w .* tax), "the Kakwani index needs positive total tax"))
    ys, ws = sorted(pre, w)
    return concentration_index(tax, pre, w) - gini_sorted(ys, ws)
end

"""
    reynolds_smolensky(pre, post, w)

The Reynolds–Smolensky decomposition of the change in the Gini coefficient
from pre-tax to post-tax income. Returns a NamedTuple:

* `redistribution`: `G(pre) - G(post)`, the actual fall in the Gini;
* `reynolds_smolensky`: `G(pre) - C(post)`, the vertical effect, where `C(post)`
  is the concentration index of post-tax income ranked by pre-tax income;
* `reranking`: `G(post) - C(post)`, which is ≥ 0 and is zero if the tax
  system doesn't change anyone's rank.

So `redistribution = reynolds_smolensky - reranking`. Without reranking,
`reynolds_smolensky = t/(1-t) * kakwani`, where `t` is the average tax rate.

Reynolds and Smolensky (1977); Lambert (2001), chs. 7 and 9.
"""
function reynolds_smolensky(pre::AbstractVector, post::AbstractVector, w::AbstractVector)
    check(pre, w); check(post, w)
    gpre = gini_sorted(sorted(pre, w)...)
    gpost = gini_sorted(sorted(post, w)...)
    cpost = concentration_index(post, pre, w)
    return (redistribution = gpre - gpost,
            reynolds_smolensky = gpre - cpost,
            reranking = gpost - cpost)
end

# ---------------------------------------------------------------------------
# more poverty indices
# ---------------------------------------------------------------------------

"""
    chu_poverty(y, w, z, β)

The Clark–Hemming–Ulph poverty index, for β < 1:

    P = 1 - [ mean( (y*/z)^β ) ]^(1/β),   with y* = min(y, z),

and for β = 0, `1 - exp(mean(log(y*/z)))`. It is one minus the "equally
distributed equivalent" censored income as a share of the line. β closer to 1
is less averse to inequality among the poor.

Needs positive incomes for β ≤ 0, and non-negative incomes for 0 < β < 1.

Clark, Hemming and Ulph (1981); Zheng (1997).
"""
function chu_poverty(y::AbstractVector, w::AbstractVector, z::Real, β::Real)
    check(y, w)
    z > 0 || throw(ArgumentError("the poverty line must be positive"))
    β < 1 || throw(ArgumentError("β must be less than 1"))
    β <= 0 ? require_positive(y, "CHU with β ≤ 0") : require_nonnegative(y, "CHU")
    r = min.(y, z) ./ z
    if β == 0
        return 1 - exp(wmean(log.(r), w))
    else
        return 1 - wmean(r .^ β, w)^(1 / β)
    end
end

"""
    chakravarty_poverty(y, w, z, e)

Chakravarty's poverty index, for 0 < e < 1:

    P = mean over everyone of [ 1 - (y*/z)^e ],   with y* = min(y, z).

The non-poor contribute zero. It is a monotone transformation of the CHU
index with β = e: `1 - CHU = (1 - Chakravarty)^(1/e)`.

Needs non-negative incomes.

Chakravarty (1983); Zheng (1997).
"""
function chakravarty_poverty(y::AbstractVector, w::AbstractVector, z::Real, e::Real)
    check(y, w)
    z > 0 || throw(ArgumentError("the poverty line must be positive"))
    0 < e < 1 || throw(ArgumentError("e must be between 0 and 1"))
    require_nonnegative(y, "the Chakravarty index")
    return wmean(1 .- (min.(y, z) ./ z) .^ e, w)
end

"""
    takayama_poverty(y, w, z)

Takayama's poverty index: the Gini coefficient of the censored distribution,
in which every income above the line is replaced by the line.

It is known to break the monotonicity axiom (a fall in a poor person's income
can reduce it), which is why it is little used; Zheng (1997) discusses this.

Takayama (1979).
"""
function takayama_poverty(y::AbstractVector, w::AbstractVector, z::Real)
    z > 0 || throw(ArgumentError("the poverty line must be positive"))
    ys, ws = sorted(y, w)
    return gini_sorted(min.(ys, z), ws)
end

"""
    tip_curve(y, w, z)

The TIP ("three I's of poverty") curve: people are ranked from poorest to
richest, and the curve gives, at each population share `p`, the cumulative sum
of normalised poverty gaps `max(z - y, 0)/z`, divided by the population.

Returns a matrix with columns `p` and `TIP(p)`, one row per observation plus
the origin. The curve's height at `p = 1` is the poverty gap FGT(1) (*incidence*
and *intensity*); its length before it flattens is the headcount; its
curvature shows *inequality* among the poor. If one TIP curve is nowhere below
another, it has at least as much poverty by a wide class of measures.

Gaps are not capped at 1, matching the package.

Jenkins and Lambert (1997).
"""
function tip_curve(y::AbstractVector, w::AbstractVector, z::Real)
    z > 0 || throw(ArgumentError("the poverty line must be positive"))
    ys, ws = sorted(y, w)
    W = sum(ws)
    out = zeros(length(ys) + 1, 2)
    cumw = 0.0; cumg = 0.0
    for i in eachindex(ys)
        cumw += ws[i]
        cumg += ws[i] * max(z - ys[i], 0.0) / z
        out[i+1, 1] = cumw / W
        out[i+1, 2] = cumg / W
    end
    return out
end

"""
    poverty_deficit_curve(y, w, lines; order = 1)

Poverty dominance curves, evaluated at each poverty line in `lines`:

* `order = 1`: the headcount at each line (the distribution function);
* `order = s ≥ 2`: `mean( max(z - y, 0)^(s-1) )`, the unnormalised FGT(s-1).

If distribution A's curve of order `s` is nowhere above B's over a range of
lines, A has no more poverty than B for every line in that range and every
poverty measure in a large class (order 1: any measure that falls when
someone crosses the line; order 2: any measure that also falls when someone
poor gains; and so on).

Atkinson (1987); Foster and Shorrocks (1988); Davidson and Duclos (2000) for
statistical tests.
"""
function poverty_deficit_curve(y::AbstractVector, w::AbstractVector,
                               lines::AbstractVector; order::Integer = 1)
    check(y, w)
    order >= 1 || throw(ArgumentError("order must be at least 1"))
    return map(lines) do z
        if order == 1
            wmean(y .< z, w)
        else
            wmean(max.(z .- y, 0.0) .^ (order - 1), w)
        end
    end
end

"""
    poverty_dominance(ya, wa, yb, wb, lines; order = 1)

Compare the poverty dominance curves of distributions A and B over `lines`.
Returns `:a_less_poverty`, `:b_less_poverty`, `:equal` or `:curves_cross`.

This compares point estimates only: it is not a statistical test, and with
sampling error two close curves can appear to cross, or not, by chance. See
Davidson and Duclos (2000) for tests.
"""
function poverty_dominance(ya, wa, yb, wb, lines::AbstractVector; order::Integer = 1)
    da = poverty_deficit_curve(ya, wa, lines; order)
    db = poverty_deficit_curve(yb, wb, lines; order)
    a_le = all(da .<= db)
    b_le = all(db .<= da)
    return a_le && b_le ? :equal : a_le ? :a_less_poverty : b_le ? :b_less_poverty : :curves_cross
end

# ---------------------------------------------------------------------------
# generalised Gini and polarisation
# ---------------------------------------------------------------------------

"""
    generalised_gini(y, w, ν)

The single-parameter ("S-") Gini for ν > 1:

    G(ν) = 1 - sum_i (y_i/μ) * [ (1 - F_{i-1})^ν - (1 - F_i)^ν ],

with people sorted by income and `F_i` the cumulative population share. ν = 2
gives the ordinary Gini; larger ν puts more weight on the bottom of the
distribution. A person straddling a share is handled exactly, by the
difference of powers.

Donaldson and Weymark (1980); Yitzhaki (1983).
"""
function generalised_gini(y::AbstractVector, w::AbstractVector, ν::Real)
    ν > 1 || throw(ArgumentError("ν must be greater than 1"))
    ys, ws = sorted(y, w)
    W = sum(ws)
    μ = wmean(ys, ws)
    μ > 0 || throw(DomainError(μ, "the generalised Gini needs a positive mean"))
    s = 0.0
    Fprev = 0.0
    for i in eachindex(ys)
        F = min(Fprev + ws[i] / W, 1.0)
        s += (ys[i] / μ) * ((1 - Fprev)^ν - (1 - F)^ν)
        Fprev = F
    end
    return 1 - s
end

"""
    wolfson_polarisation(y, w)

Wolfson's polarisation index, which measures how far the distribution is
spreading out from the middle (the "disappearing middle class"):

    P = 2 * (2T - G) * μ / m,   with T = 0.5 - L(0.5),

where `L(0.5)` is the income share of the bottom half, `G` the Gini, `μ` the
mean and `m` the median.

Wolfson (1994). Duclos, Esteban and Ray (2004) give a more general family of
polarisation measures, which needs a kernel density estimate and isn't
attempted here.
"""
function wolfson_polarisation(y::AbstractVector, w::AbstractVector)
    ys, ws = sorted(y, w)
    μ = wmean(ys, ws)
    m = weighted_quantile(ys, ws, 0.5)
    m > 0 || throw(DomainError(m, "Wolfson's index needs a positive median"))
    T = 0.5 - lorenz_point(ys, ws, 0.5)
    G = gini_sorted(ys, ws)
    return 2 * (2T - G) * μ / m
end

# ---------------------------------------------------------------------------
# multidimensional poverty
# ---------------------------------------------------------------------------

"""
    alkire_foster(deprived, dimweights, k, w)

The Alkire–Foster adjusted headcount ratio (M0), as used for the global
Multidimensional Poverty Index.

* `deprived`: an n×d matrix of 0/1 (or Bool), 1 if person i is deprived in
  dimension j;
* `dimweights`: d dimension weights, summing to 1;
* `k`: the poverty cutoff, between 0 and 1. Someone is poor if their weighted
  deprivation score is at least `k`;
* `w`: person weights.

Returns `(headcount = H, intensity = A, adjusted_headcount = M0)`, with
`M0 = H * A`. `A` is the average deprivation score among the poor (0 if no-one
is poor).

Alkire and Foster (2011).
"""
function alkire_foster(deprived::AbstractMatrix, dimweights::AbstractVector,
                       k::Real, w::AbstractVector)
    n, d = size(deprived)
    length(dimweights) == d || throw(DimensionMismatch("$d dimensions but $(length(dimweights)) dimension weights"))
    length(w) == n || throw(DimensionMismatch("$n people but $(length(w)) weights"))
    sum(dimweights) ≈ 1 || throw(ArgumentError("dimension weights must sum to 1"))
    all(x -> x == 0 || x == 1, deprived) || throw(ArgumentError("deprivations must be 0 or 1"))
    0 < k <= 1 || throw(ArgumentError("k must be in (0, 1]"))
    check(zeros(n), w)
    score = deprived * dimweights
    poor = score .>= k - sqrt(eps(Float64))
    W = sum(w)
    wpoor = sum(w[poor])
    H = wpoor / W
    A = wpoor > 0 ? sum(w[poor] .* score[poor]) / wpoor : 0.0
    return (headcount = H, intensity = A, adjusted_headcount = H * A)
end

end # module

#
# References (from memory: check before citing)
#
# Alkire, S. and Foster, J. (2011) "Counting and multidimensional poverty
#   measurement", Journal of Public Economics 95(7-8).
# Atkinson, A.B. (1970) "On the measurement of inequality", Journal of
#   Economic Theory 2(3).
# Atkinson, A.B. (1987) "On the measurement of poverty", Econometrica 55(4).
# Chakravarty, S.R. (1983) "A new index of poverty", Mathematical Social
#   Sciences 6(3).
# Clark, S., Hemming, R. and Ulph, D. (1981) "On indices for the measurement
#   of poverty", Economic Journal 91(362).
# Davidson, R. and Duclos, J.-Y. (2000) "Statistical inference for stochastic
#   dominance and for the measurement of poverty and inequality",
#   Econometrica 68(6).
# Donaldson, D. and Weymark, J. (1980) "A single-parameter generalization of
#   the Gini indices of inequality", Journal of Economic Theory 22(1).
# Duclos, J.-Y., Esteban, J. and Ray, D. (2004) "Polarization: concepts,
#   measurement, estimation", Econometrica 72(6).
# Foster, J. and Shorrocks, A. (1988) "Poverty orderings", Econometrica 56(1).
# Hyndman, R. and Fan, Y. (1996) "Sample quantiles in statistical packages",
#   American Statistician 50(4).
# Jenkins, S. and Lambert, P. (1997) "Three 'I's of poverty curves",
#   Oxford Economic Papers 49(3).
# Kakwani, N. (1977) "Measurement of tax progressivity: an international
#   comparison", Economic Journal 87(345).
# Lambert, P. (2001) The Distribution and Redistribution of Income, 3rd ed.,
#   Manchester University Press.
# Lerman, R. and Yitzhaki, S. (1989) "Improving the accuracy of estimates of
#   Gini coefficients", Journal of Econometrics 42(1).
# O'Donnell, O., van Doorslaer, E., Wagstaff, A. and Lindelow, M. (2008)
#   Analyzing Health Equity Using Household Survey Data, World Bank.
# Reynolds, M. and Smolensky, E. (1977) Public Expenditures, Taxes, and the
#   Distribution of Income, Academic Press.
# Sen, A. (1976b) "Real national income", Review of Economic Studies 43(1).
# Takayama, N. (1979) "Poverty, income inequality, and their measures",
#   Econometrica 47(3).
# Wolfson, M. (1994) "When inequalities diverge", American Economic Review
#   84(2).
# Yitzhaki, S. (1983) "On an extension of the Gini inequality index",
#   International Economic Review 24(3).
# Zheng, B. (1997) "Aggregate poverty measures", Journal of Economic Surveys
#   11(2).
#
