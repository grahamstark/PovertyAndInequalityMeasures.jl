"""
    PovertyAndInequalityMeasures

Poverty and inequality measures from weighted sample data, such as the
output of a tax-benefit microsimulation model.

The measures are split into two groups, because some of them are not
defined when any income is zero or negative:

| Function | Measures | Incomes allowed |
|---|---|---|
| [`make_poverty`](@ref) | headcount, poverty gap, Foster–Greer–Thorbecke, Sen–Shorrocks–Thon | any |
| [`make_poverty_positive`](@ref) | Watts, Sen | positive only |
| [`make_inequality`](@ref) | Gini, Hoover, Palma, median, deciles | any (total income must be positive) |
| [`make_inequality_positive`](@ref) | Theil L and T, generalised entropy, Atkinson | positive only |

The `_positive` functions throw an exception if they are given any zero or
negative income. When comparing model runs, compute them on the households
whose income is positive in every run: see [`positive_in_all`](@ref).

Every failure throws an exception: bad input, undefined measures, and
negative weights. Nothing is skipped silently. Every result has a
`diagnostics` field (an [`InputDiagnostics`](@ref)) saying how many rows were
used, how many were skipped as missing, and how many had zero or negative
incomes.

Two results of the same type can be compared with `a ≈ b`, which compares
every measure but ignores `diagnostics`.
"""
module PovertyAndInequalityMeasures

using Tables

export DEFAULT_ATKINSON_ES, DEFAULT_ENTROPIES, DEFAULT_FGT_ALPHAS
export InputDiagnostics
export PovertyMeasures, PovertyMeasuresPositive
export InequalityMeasures, InequalityMeasuresPositive
export make_poverty, make_poverty_positive
export make_inequality, make_inequality_positive
export make_gini, binify, add_decomposed_theil
export positive_in_all, time_to_exit

"""
Default values of α for the Foster–Greer–Thorbecke measures. α = 0 is the
headcount and α = 1 the poverty gap.
"""
const DEFAULT_FGT_ALPHAS = [0.0, 0.5, 1.0, 1.5, 2.0, 2.5]

"Default inequality-aversion parameters ε for the Atkinson indices."
const DEFAULT_ATKINSON_ES = [0.25, 0.50, 0.75, 1.0, 1.25, 1.50, 1.75, 2.0, 2.25]

"Default values of α for the generalised entropy indices."
const DEFAULT_ENTROPIES = [1.25, 1.50, 1.75, 2.0, 2.25, 2.5]

"""
    InputDiagnostics

What was found in the input data. Every result struct has one, in its
`diagnostics` field.

* `n_rows`: rows supplied;
* `n_missing`: rows left out because the weight or income was `missing`. This
  is only ever non-zero with `skip_missing=true`; otherwise missing values throw;
* `n_used`: rows used (`n_rows - n_missing`);
* `n_zero_weight`: rows used that have a weight of zero;
* `n_negative_income`, `n_zero_income`: rows used with negative or zero income;
* `population`: the sum of the weights used;
* `negative_income_population`, `zero_income_population`: the weighted
  population with negative or zero income.

Negative weights, and non-finite weights or incomes, are never counted here:
they always throw an `ArgumentError`.
"""
struct InputDiagnostics
    n_rows :: Int
    n_missing :: Int
    n_used :: Int
    n_zero_weight :: Int
    n_negative_income :: Int
    n_zero_income :: Int
    population :: Float64
    negative_income_population :: Float64
    zero_income_population :: Float64
end

"""
    PovertyMeasures

Poverty measures that are defined for any income, including zero and negative
incomes. Returned by [`make_poverty`](@ref).

* `line`: the poverty line used;
* `headcount`: the share of the population with income below the line;
* `gap`: the poverty gap, the population mean of `(line - y)/line` over the
  poor (zero for the non-poor). Equal to FGT(1);
* `fgt_alphas`, `foster_greer_thorbecke`: the FGT measures, one for each α.
  The normalised gap is *not* capped at 1: someone with negative income has a
  gap of more than 100% of the line, so deeper losses show up in FGT(α > 0);
* `poverty_gap_gini`: the Gini coefficient of the poverty gaps over the whole
  population, with zero gaps for the non-poor;
* `shorrocks`: the Sen–Shorrocks–Thon index, `gap * (1 + poverty_gap_gini)`;
* `diagnostics`: see [`InputDiagnostics`](@ref).
"""
struct PovertyMeasures
    line :: Float64
    headcount :: Float64
    gap :: Float64
    fgt_alphas :: Vector{Float64}
    foster_greer_thorbecke :: Vector{Float64}
    poverty_gap_gini :: Float64
    shorrocks :: Float64
    diagnostics :: InputDiagnostics
end

"""
    PovertyMeasuresPositive

Poverty measures that are only defined when every income is positive.
Returned by [`make_poverty_positive`](@ref).

* `line`: the poverty line used;
* `watts`: the Watts index, the population mean of `log(line/y)` over the poor;
* `gini_amongst_poor`: the Gini coefficient of the incomes of the poor;
* `sen`: the Sen index, `H*Gp + PG*(1 - Gp)`, with the headcount `H` and
  gap `PG` computed on the same (positive-income) population;
* `diagnostics`: see [`InputDiagnostics`](@ref).

For Morduch's average exit time, see [`time_to_exit`](@ref).
"""
struct PovertyMeasuresPositive
    line :: Float64
    watts :: Float64
    gini_amongst_poor :: Float64
    sen :: Float64
    diagnostics :: InputDiagnostics
end

"""
    InequalityMeasures

Inequality measures and summaries that are defined for any income, provided
total income is positive. Returned by [`make_inequality`](@ref).

* `gini`: the Gini coefficient. With negative incomes it can exceed 1;
* `hoover`: the Hoover (Robin Hood) index;
* `palma`: the income share of the top 10% over that of the bottom 40%;
* `median`: the income of the person at the 50% point of the weighted
  population (no interpolation: for incomes 10, 20, 30, 40 with equal weights
  it is 20);
* `total_income`, `average_income`, `population`;
* `deciles`: a 10×4 matrix from [`binify`](@ref);
* `diagnostics`: see [`InputDiagnostics`](@ref).
"""
struct InequalityMeasures
    gini :: Float64
    hoover :: Float64
    palma :: Float64
    median :: Float64
    total_income :: Float64
    average_income :: Float64
    population :: Float64
    deciles :: Matrix{Float64}
    diagnostics :: InputDiagnostics
end

"""
    InequalityMeasuresPositive

Inequality measures that are only defined when every income is positive.
Returned by [`make_inequality_positive`](@ref).

* `atkinson_es`, `atkinson`: Atkinson indices, one for each ε;
* `generalised_entropy_alphas`, `generalised_entropy`: GE(α), one for each α.
  GE(0) is Theil L, GE(1) is Theil T and GE(2) is half the squared
  coefficient of variation;
* `theil_l`, `theil_t`: the Theil indices (mean log deviation, and Theil's T);
* `total_income`, `average_income`, `population`: needed for decomposition;
  see [`add_decomposed_theil`](@ref);
* `diagnostics`: see [`InputDiagnostics`](@ref).
"""
struct InequalityMeasuresPositive
    atkinson_es :: Vector{Float64}
    atkinson :: Vector{Float64}
    generalised_entropy_alphas :: Vector{Float64}
    generalised_entropy :: Vector{Float64}
    theil_l :: Float64
    theil_t :: Float64
    total_income :: Float64
    average_income :: Float64
    population :: Float64
    diagnostics :: InputDiagnostics
end

const MeasureStruct = Union{PovertyMeasures, PovertyMeasuresPositive,
                            InequalityMeasures, InequalityMeasuresPositive}

# Two results of the same type are approximately equal (`a ≈ b`) if every
# measure is, ignoring `diagnostics`. Keyword arguments are passed on to
# `isapprox` for each field.
function Base.isapprox(a::T, b::T; kwargs...) where {T<:MeasureStruct}
    for f in fieldnames(T)
        f == :diagnostics && continue
        isapprox(getfield(a, f), getfield(b, f); kwargs...) || return false
    end
    return true
end

# ---------------------------------------------------------------------------
# input handling
# ---------------------------------------------------------------------------

# Internal: weights and incomes, as Float64, sorted by income (ascending),
# with diagnostics.
struct SortedData
    w :: Vector{Float64}
    y :: Vector{Float64}
    diagnostics :: InputDiagnostics
end

# Pick out the weight and income columns. Data can be a vector of incomes
# (with optional `weights`), a matrix (with column numbers), or a Tables.jl
# table (with column names).
function get_columns(data::AbstractVector; weights, weightcol, incomecol)
    if !(isnothing(weightcol) && isnothing(incomecol))
        throw(ArgumentError("`weightcol` and `incomecol` are for a matrix or table. With a vector of incomes, pass the weights as `weights`."))
    end
    w = isnothing(weights) ? fill(1.0, length(data)) : weights
    if length(w) != length(data)
        throw(DimensionMismatch("there are $(length(data)) incomes but $(length(w)) weights"))
    end
    return w, data
end

function get_columns(data::AbstractMatrix; weights, weightcol, incomecol)
    isnothing(weights) || throw(ArgumentError("with a matrix, give the column holding the weights as `weightcol`, not `weights`."))
    wc = something(weightcol, 1)
    ic = something(incomecol, 2)
    (wc isa Integer && ic isa Integer) || throw(ArgumentError("with a matrix, `weightcol` and `incomecol` must be column numbers"))
    ncols = size(data, 2)
    for c in (wc, ic)
        1 <= c <= ncols || throw(ArgumentError("column $c is out of range: the matrix has $ncols columns"))
    end
    return view(data, :, wc), view(data, :, ic)
end

function get_columns(data; weights, weightcol, incomecol)
    Tables.istable(data) || throw(ArgumentError("data must be a vector of incomes, a matrix, or a Tables.jl table (such as a DataFrame); got a $(typeof(data))"))
    isnothing(weights) || throw(ArgumentError("with a table, give the name of the weight column as `weightcol`, not `weights`."))
    if isnothing(weightcol) || isnothing(incomecol)
        throw(ArgumentError("with a table, give the names of both columns, as `weightcol` and `incomecol`"))
    end
    cols = Tables.columns(data)
    return Tables.getcolumn(cols, Symbol(weightcol)), Tables.getcolumn(cols, Symbol(incomecol))
end

function sorted_data(data; weights = nothing, weightcol = nothing, incomecol = nothing,
                     skip_missing::Bool = false) :: SortedData
    wcol, ycol = get_columns(data; weights, weightcol, incomecol)
    n = length(ycol)
    length(wcol) == n || throw(DimensionMismatch("there are $n incomes but $(length(wcol)) weights"))
    n > 0 || throw(ArgumentError("there is no data"))
    w = Vector{Float64}(undef, n)
    y = Vector{Float64}(undef, n)
    used = 0
    n_missing = 0
    n_negw = 0; first_negw = 0
    n_nonfinite = 0; first_nonfinite = 0
    for (row, (wi, yi)) in enumerate(zip(wcol, ycol))
        if ismissing(wi) || ismissing(yi)
            n_missing += 1
            continue
        end
        if !(wi isa Real && yi isa Real)
            throw(ArgumentError("row $row: the weight and income must be real numbers, but they are a $(typeof(wi)) and a $(typeof(yi))"))
        end
        if !(isfinite(wi) && isfinite(yi))
            n_nonfinite += 1
            first_nonfinite == 0 && (first_nonfinite = row)
            continue
        end
        if wi < 0
            n_negw += 1
            first_negw == 0 && (first_negw = row)
            continue
        end
        used += 1
        w[used] = wi
        y[used] = yi
    end
    if n_nonfinite > 0
        throw(ArgumentError("$n_nonfinite rows have a weight or income that is NaN or infinite; the first is row $first_nonfinite"))
    end
    if n_negw > 0
        throw(ArgumentError("$n_negw rows have a negative weight; the first is row $first_negw. Negative weights are not allowed. (Chi-square reweighting can produce them: use a bounded distance function instead.)"))
    end
    if n_missing > 0 && !skip_missing
        throw(ArgumentError("$n_missing of $n rows have a missing weight or income. Pass `skip_missing=true` to leave them out; the number left out is then reported in the result's `diagnostics`."))
    end
    used > 0 || throw(ArgumentError("every row has a missing weight or income"))
    resize!(w, used)
    resize!(y, used)
    p = sortperm(y)
    w = w[p]
    y = y[p]
    population = sum(w)
    population > 0 || throw(ArgumentError("the weights sum to zero"))
    n_zero_weight = count(iszero, w)
    n_negative_income = 0; negpop = 0.0
    n_zero_income = 0; zeropop = 0.0
    for i in eachindex(y)
        if y[i] < 0
            n_negative_income += 1
            negpop += w[i]
        elseif y[i] == 0
            n_zero_income += 1
            zeropop += w[i]
        end
    end
    diag = InputDiagnostics(n, n_missing, used, n_zero_weight,
                            n_negative_income, n_zero_income,
                            population, negpop, zeropop)
    return SortedData(w, y, diag)
end

function require_positive(s::SortedData, what::String)
    d = s.diagnostics
    nbad = d.n_negative_income + d.n_zero_income
    if nbad > 0
        throw(ArgumentError("$what need every income to be positive, but $(d.n_negative_income) incomes are negative and $(d.n_zero_income) are zero (weighted population $(d.negative_income_population + d.zero_income_population)). When comparing model runs, compute these measures on the observations whose income is positive in every run: see `positive_in_all`."))
    end
end

function check_line(line::Real)
    (isfinite(line) && line > 0) || throw(ArgumentError("the poverty line must be positive and finite; got $line"))
    return Float64(line)
end

function check_parameters(ps, name::String; nonnegative::Bool = true) :: Vector{Float64}
    out = Float64.(collect(ps))
    for p in out
        isfinite(p) || throw(ArgumentError("$name must be finite; got $p"))
        (nonnegative && p < 0) && throw(ArgumentError("$name must not be negative; got $p"))
    end
    return out
end

# ---------------------------------------------------------------------------
# internal calculations on sorted data
# ---------------------------------------------------------------------------

# Gini coefficient of y, which must be sorted ascending. Twice the area
# between the Lorenz curve and the diagonal, by the trapezium rule; this is
# exact for grouped data.
function gini_sorted(w::AbstractVector{Float64}, y::AbstractVector{Float64}) :: Float64
    W = sum(w)
    Y = sum(w .* y)
    Y > 0 || throw(DomainError(Y, "the Gini coefficient needs positive total income"))
    lorenz = 0.0
    cum = 0.0
    for i in eachindex(w, y)
        wy = w[i] * y[i]
        cum += wy
        lorenz += w[i] * (2.0 * cum - wy)
    end
    return 1.0 - lorenz / (Y * W)
end

# Split sorted data into `numbins` groups of exactly equal population. See
# `binify`.
function binify_sorted(s::SortedData, numbins::Integer) :: Matrix{Float64}
    numbins >= 1 || throw(ArgumentError("numbins must be at least 1; got $numbins"))
    w, y = s.w, s.y
    nrows = length(y)
    total_population = s.diagnostics.population
    total_income = sum(w .* y)
    total_income > 0 || throw(DomainError(total_income, "income shares need positive total income"))
    out = zeros(numbins, 4)
    binpop = total_population / numbins
    tol = total_population * sqrt(eps(Float64)) # weight within this of a boundary counts as on it
    bno = 1
    popaccum = 0.0
    incomeaccum = 0.0
    bin_popn = 0.0
    bin_income = 0.0
    for row in 1:nrows
        x = y[row]
        remaining = w[row]
        while (remaining > 0) && (bno <= numbins)
            room = bno * binpop - popaccum # population still needed to fill this bin
            if (bno == numbins) || (remaining < room - tol)
                take = remaining # all of what's left of this unit fits in this bin
            else
                take = max(room, 0.0) # fill this bin; the rest goes in the next
            end
            popaccum += take
            incomeaccum += take * x
            bin_popn += take
            bin_income += take * x
            remaining -= take
            if remaining <= tol
                remaining = 0.0
            end
            if (bno < numbins) && (take == max(room, 0.0))
                # bin full: record it and move on
                out[bno, 1] = bno / numbins
                out[bno, 2] = incomeaccum / total_income
                out[bno, 3] = x
                out[bno, 4] = bin_popn > 0 ? bin_income / bin_popn : x
                bno += 1
                bin_popn = 0.0
                bin_income = 0.0
            end
        end
    end
    out[numbins, 1] = 1.0
    out[numbins, 2] = incomeaccum / total_income
    out[numbins, 3] = y[nrows]
    out[numbins, 4] = bin_popn > 0 ? bin_income / bin_popn : y[nrows]
    return out
end

# ---------------------------------------------------------------------------
# public functions
# ---------------------------------------------------------------------------

const DATA_ARGUMENTS_DOC = """
The data can be given in three ways:

* a vector of incomes, with an optional vector of `weights` (equal weights if
  omitted);
* a matrix, with the weights in column `weightcol` (default 1) and incomes in
  column `incomecol` (default 2);
* any Tables.jl table, such as a DataFrame, with the names of the weight and
  income columns as `weightcol` and `incomecol` (both required).

Weights must be non-negative and incomes finite, or an `ArgumentError` is
thrown. Rows with a `missing` weight or income throw an `ArgumentError` unless
`skip_missing=true`, in which case they are left out and counted in the
result's `diagnostics`.
"""

"""
    make_poverty(data, line; weights, weightcol, incomecol,
                 fgt_alphas = DEFAULT_FGT_ALPHAS, skip_missing = false) -> PovertyMeasures

Poverty measures that are defined for any income, including zero and negative
incomes: headcount, poverty gap, Foster–Greer–Thorbecke and
Sen–Shorrocks–Thon. See [`PovertyMeasures`](@ref).

Someone is poor if their income is strictly below `line`, which must be
positive. Incomes are assumed to be already equivalised. Each α in
`fgt_alphas` must be non-negative.

$DATA_ARGUMENTS_DOC

For the Watts and Sen indices, which need positive incomes, see
[`make_poverty_positive`](@ref).

See Haughton and Khandker (2009), ch. 4, and Shorrocks (1995).
"""
function make_poverty(data, line::Real;
                      weights = nothing, weightcol = nothing, incomecol = nothing,
                      fgt_alphas = DEFAULT_FGT_ALPHAS,
                      skip_missing::Bool = false) :: PovertyMeasures
    z = check_line(line)
    alphas = check_parameters(fgt_alphas, "FGT alphas")
    s = sorted_data(data; weights, weightcol, incomecol, skip_missing)
    w, y = s.w, s.y
    W = s.diagnostics.population
    headcount = 0.0
    gap = 0.0
    fgt = zeros(length(alphas))
    for i in eachindex(y)
        y[i] < z || break # sorted, so no-one after this is poor
        g = (z - y[i]) / z # not capped at 1: negative incomes give g > 1
        headcount += w[i]
        gap += w[i] * g
        for (k, a) in enumerate(alphas)
            fgt[k] += w[i] * g^a
        end
    end
    headcount /= W
    gap /= W
    fgt ./= W
    # Gini of the gaps over the whole population, non-poor included with a
    # gap of zero. Gaps sorted ascending are incomes sorted descending.
    poverty_gap_gini = if gap > 0
        gini_sorted(reverse(w), reverse(max.(z .- y, 0.0)))
    else
        0.0 # no-one poor: all gaps equal (zero), so their Gini is 0
    end
    # Sen-Shorrocks-Thon: Shorrocks (1995), Osberg & Xu (2000).
    # SST = H × (mean gap ratio among the poor) × (1 + Gini of gaps).
    # `gap` is FGT(1), averaged over the whole population, which already
    # equals H × (mean gap ratio among the poor).
    shorrocks = gap * (1.0 + poverty_gap_gini)
    return PovertyMeasures(z, headcount, gap, alphas, fgt,
                           poverty_gap_gini, shorrocks, s.diagnostics)
end

"""
    make_poverty_positive(data, line; weights, weightcol, incomecol,
                          skip_missing = false) -> PovertyMeasuresPositive

Poverty measures that need every income to be positive: the Watts and Sen
indices. See [`PovertyMeasuresPositive`](@ref). Throws an `ArgumentError` if
any income is zero or negative.

When comparing model runs, compute these on the observations whose income is
positive in every run, so that every run is measured on the same population:
see [`positive_in_all`](@ref).

$DATA_ARGUMENTS_DOC

See Haughton and Khandker (2009), ch. 4.
"""
function make_poverty_positive(data, line::Real;
                               weights = nothing, weightcol = nothing, incomecol = nothing,
                               skip_missing::Bool = false) :: PovertyMeasuresPositive
    z = check_line(line)
    s = sorted_data(data; weights, weightcol, incomecol, skip_missing)
    require_positive(s, "The Watts and Sen indices")
    w, y = s.w, s.y
    W = s.diagnostics.population
    npoor = 0
    headcount = 0.0
    gap = 0.0
    watts = 0.0
    for i in eachindex(y)
        y[i] < z || break
        npoor = i
        headcount += w[i]
        gap += w[i] * (z - y[i]) / z
        watts += w[i] * log(z / y[i])
    end
    headcount /= W
    gap /= W
    watts /= W
    gini_amongst_poor = if headcount > 0
        gini_sorted(view(w, 1:npoor), view(y, 1:npoor))
    else
        0.0
    end
    sen = headcount * gini_amongst_poor + gap * (1.0 - gini_amongst_poor)
    return PovertyMeasuresPositive(z, watts, gini_amongst_poor, sen, s.diagnostics)
end

"""
    time_to_exit(watts, growth)
    time_to_exit(p::PovertyMeasuresPositive, growth)

Morduch's (1998) average exit time: the number of periods it would take, on
average over the whole population (the non-poor counting as zero), for
everyone to reach the poverty line if every income grew at `growth` per
period. It is `watts / growth`.

`growth` is a continuously compounded rate. For a per-period rate `r` (0.05 for
5%), pass `log(1 + r)`. To average over the poor only, divide the result by
the headcount.
"""
function time_to_exit(watts::Real, growth::Real)
    (isfinite(growth) && growth > 0) || throw(ArgumentError("growth must be positive and finite; got $growth"))
    return watts / growth
end

time_to_exit(p::PovertyMeasuresPositive, growth::Real) = time_to_exit(p.watts, growth)

"""
    make_inequality(data; weights, weightcol, incomecol,
                    skip_missing = false) -> InequalityMeasures

Inequality measures that are defined for any income, provided total income is
positive: Gini, Hoover and Palma, plus the median, totals and deciles. See
[`InequalityMeasures`](@ref).

Throws a `DomainError` if total income, or the income share of the bottom 40%
(needed for the Palma), is not positive.

$DATA_ARGUMENTS_DOC

For Theil, generalised entropy and Atkinson indices, which need positive
incomes, see [`make_inequality_positive`](@ref).

See Haughton and Khandker (2009), chs. 5 and 6, and Cobham and Sumner (2014)
on the Palma.
"""
function make_inequality(data;
                         weights = nothing, weightcol = nothing, incomecol = nothing,
                         skip_missing::Bool = false) :: InequalityMeasures
    s = sorted_data(data; weights, weightcol, incomecol, skip_missing)
    w, y = s.w, s.y
    W = s.diagnostics.population
    Y = sum(w .* y)
    Y > 0 || throw(DomainError(Y, "inequality measures need positive total income"))
    ybar = Y / W
    gini = gini_sorted(w, y)
    hoover = sum(w .* abs.(y .- ybar)) / (2.0 * Y)
    deciles = binify_sorted(s, 10)
    bottom40 = deciles[4, 2]
    bottom40 > 0 || throw(DomainError(bottom40, "the Palma ratio needs the bottom 40% to have a positive income share"))
    palma = (1.0 - deciles[9, 2]) / bottom40
    median = deciles[5, 3]
    return InequalityMeasures(gini, hoover, palma, median, Y, ybar, W,
                              deciles, s.diagnostics)
end

"""
    make_inequality_positive(data; weights, weightcol, incomecol,
                             atkinson_es = DEFAULT_ATKINSON_ES,
                             generalised_entropy_alphas = DEFAULT_ENTROPIES,
                             skip_missing = false) -> InequalityMeasuresPositive

Inequality measures that need every income to be positive: Theil L and T,
generalised entropy GE(α) and Atkinson A(ε). See
[`InequalityMeasuresPositive`](@ref). Throws an `ArgumentError` if any income is
zero or negative.

Each ε must be non-negative. Any finite α is allowed; α = 0 and α = 1 give
Theil L and Theil T.

When comparing model runs, compute these on the observations whose income is
positive in every run, so that every run is measured on the same population:
see [`positive_in_all`](@ref).

$DATA_ARGUMENTS_DOC

See Haughton and Khandker (2009), ch. 6, and Cowell (2011).
"""
function make_inequality_positive(data;
                                  weights = nothing, weightcol = nothing, incomecol = nothing,
                                  atkinson_es = DEFAULT_ATKINSON_ES,
                                  generalised_entropy_alphas = DEFAULT_ENTROPIES,
                                  skip_missing::Bool = false) :: InequalityMeasuresPositive
    es = check_parameters(atkinson_es, "Atkinson ε values")
    alphas = check_parameters(generalised_entropy_alphas, "generalised entropy α values"; nonnegative = false)
    s = sorted_data(data; weights, weightcol, incomecol, skip_missing)
    require_positive(s, "Theil, generalised entropy and Atkinson indices")
    w, y = s.w, s.y
    W = s.diagnostics.population
    Y = sum(w .* y)
    ybar = Y / W
    r = y ./ ybar # incomes relative to the mean
    theil_l = -sum(w .* log.(r)) / W
    theil_t = sum(w .* r .* log.(r)) / W
    ge = map(alphas) do a
        if a == 0
            theil_l
        elseif a == 1
            theil_t
        else
            (sum(w .* r .^ a) / W - 1.0) / (a * (a - 1.0))
        end
    end
    atk = map(es) do e
        if e == 1
            1.0 - exp(sum(w .* log.(r)) / W) # 1 - geometric mean / mean
        else
            1.0 - (sum(w .* r .^ (1.0 - e)) / W)^(1.0 / (1.0 - e))
        end
    end
    return InequalityMeasuresPositive(es, atk, alphas, ge, theil_l, theil_t,
                                      Y, ybar, W, s.diagnostics)
end

"""
    make_gini(data; weights, weightcol, incomecol, skip_missing = false) -> Float64

The Gini coefficient on its own. Throws a `DomainError` if total income is not
positive.

$DATA_ARGUMENTS_DOC
"""
function make_gini(data;
                   weights = nothing, weightcol = nothing, incomecol = nothing,
                   skip_missing::Bool = false) :: Float64
    s = sorted_data(data; weights, weightcol, incomecol, skip_missing)
    return gini_sorted(s.w, s.y)
end

"""
    binify(data, numbins; weights, weightcol, incomecol, skip_missing = false) -> Matrix

Split the data, sorted by income, into `numbins` groups of exactly equal
population: for example deciles, or points for a Lorenz curve. A unit whose
weight straddles a boundary is split between the two groups in proportion, so
every group holds exactly `1/numbins` of the population.

Returns a `numbins`×4 matrix:

1. cumulative population share at the top of the group (`k/numbins`);
2. cumulative income share at the top of the group (a Lorenz curve point);
3. the income of the unit at the top boundary of the group;
4. the mean income in the group.

Throws a `DomainError` if total income is not positive.

$DATA_ARGUMENTS_DOC
"""
function binify(data, numbins::Integer;
                weights = nothing, weightcol = nothing, incomecol = nothing,
                skip_missing::Bool = false) :: Matrix{Float64}
    s = sorted_data(data; weights, weightcol, incomecol, skip_missing)
    return binify_sorted(s, numbins)
end

"""
    positive_in_all(runs::AbstractMatrix) -> BitVector
    positive_in_all(run1, run2, ...) -> BitVector

Which observations have a positive income in every run. Give the incomes
either as a matrix with one column per run, or as one vector per run.
Observations must be in the same order in every run.

Use the result to select the observations for
[`make_poverty_positive`](@ref) and [`make_inequality_positive`](@ref), so that
every run is measured on the same population. Report how many observations,
and what weighted population, this leaves out.
"""
function positive_in_all(runs::AbstractMatrix) :: BitVector
    return positive_in_all(eachcol(runs)...)
end

function positive_in_all(runs::AbstractVector...) :: BitVector
    isempty(runs) && throw(ArgumentError("give the incomes for at least one run"))
    n = length(runs[1])
    mask = trues(n)
    for (k, run) in enumerate(runs)
        length(run) == n || throw(DimensionMismatch("run 1 has $n incomes but run $k has $(length(run))"))
        for (i, y) in enumerate(run)
            (y isa Real && isfinite(y)) || throw(ArgumentError("run $k, row $i: the income must be a finite real number; got $y"))
            mask[i] &= y > 0
        end
    end
    return mask
end

"""
    add_decomposed_theil(population, subgroups) -> NamedTuple

Decompose Theil L and Theil T into within-group and between-group parts.
`population` is the [`InequalityMeasuresPositive`](@ref) for the whole
population and `subgroups` a vector of them, one for each group. The groups must
cover the whole population exactly once, or an `ArgumentError` is thrown.

Returns `(between_l, within_l, between_t, within_t)`. The within and between
parts add up to the population's index.

See Haughton and Khandker (2009), eqns. 6.7 and 6.8.
"""
function add_decomposed_theil(popindc::InequalityMeasuresPositive,
                              subindices::AbstractVector{InequalityMeasuresPositive}) :: NamedTuple
    popn = popindc.population
    income = popindc.total_income
    avinc = popindc.average_income
    within_l = 0.0
    within_t = 0.0
    between_l = 0.0
    between_t = 0.0
    totalpop = 0.0
    totalinc = 0.0
    for ind in subindices
        popshare = ind.population / popn
        incshare = ind.total_income / income
        totalpop += popshare
        totalinc += incshare
        within_l += ind.theil_l * popshare
        between_l += popshare * log(avinc / ind.average_income)
        within_t += ind.theil_t * incshare
        between_t += incshare * log(incshare / popshare)
    end
    if !(totalpop ≈ 1.0 && totalinc ≈ 1.0)
        throw(ArgumentError("the subgroups do not add up to the population: they hold $(totalpop) of its population and $(totalinc) of its income"))
    end
    if !(within_l + between_l ≈ popindc.theil_l && within_t + between_t ≈ popindc.theil_t)
        throw(ArgumentError("the decomposition does not add up, so the subgroups are not a partition of the population: Theil L $(popindc.theil_l) vs $(within_l + between_l); Theil T $(popindc.theil_t) vs $(within_t + between_t)"))
    end
    return (between_l = between_l, within_l = within_l,
            between_t = between_t, within_t = within_t)
end

end # module
