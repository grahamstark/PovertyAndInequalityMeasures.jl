```@meta
CurrentModule = PovertyAndInequalityMeasures
```

# PovertyAndInequalityMeasures

This package computes standard measures of poverty and inequality from weighted
sample data, such as a household survey or the output of a tax-benefit
microsimulation model.

Most of the measures follow chs. 4–6 of Haughton and Khandker's *Handbook on
Poverty and Inequality* (World Bank, 2009). The tests reproduce its worked
examples.

## Quick start

```julia
using PovertyAndInequalityMeasures, DataFrames

df = DataFrame(weight = [1.0, 1, 1, 1], income = [100.0, 110, 150, 160])

pov  = make_poverty(df, 125.0; weightcol = :weight, incomecol = :income)
ineq = make_inequality(df; weightcol = :weight, incomecol = :income)

pov.headcount, pov.shorrocks, ineq.gini, ineq.palma
```

Data can also be a plain vector of incomes, with optional `weights`, or a
matrix with the weights and incomes in columns `weightcol` and `incomecol`
(1 and 2 by default):

```julia
make_inequality([100.0, 110, 150, 160]; weights = [1.0, 1, 1, 1])
make_inequality([1.0 100; 1 110; 1 150; 1 160])
```

## Two groups of measures

Some measures are not defined when any income is zero or negative, because
they take logs or negative powers of income. They are kept in separate
functions, which throw an exception if they get a zero or negative income:

| Function | Returns | Measures | Incomes allowed |
|---|---|---|---|
| [`make_poverty`](@ref) | [`PovertyMeasures`](@ref) | headcount, poverty gap, Foster–Greer–Thorbecke, Sen–Shorrocks–Thon | any |
| [`make_poverty_positive`](@ref) | [`PovertyMeasuresPositive`](@ref) | Watts, Sen | positive only |
| [`make_inequality`](@ref) | [`InequalityMeasures`](@ref) | Gini, Hoover, Palma, median, deciles | any, if total income is positive |
| [`make_inequality_positive`](@ref) | [`InequalityMeasuresPositive`](@ref) | Theil L and T, generalised entropy, Atkinson | positive only |

Notes on the measures that allow any income:

* poverty gaps are **not** capped at 100% of the line. Someone with negative
  income has a gap of more than 1, so deeper losses show up in FGT(α > 0);
* the Gini coefficient can exceed 1 when some incomes are negative;
* the Palma ratio needs the bottom 40% to have a positive income share, and
  `make_inequality` throws a `DomainError` if they don't.

## Comparing model runs

When comparing a base run with one or more reforms on the same households,
some households may have zero or negative income in one run but not in
another. If each run simply left out its own non-positive incomes, the runs
would be measured on different populations: a reform that pushed someone
below zero would remove them from the Theil index, and measured inequality
could fall because someone got poorer.

The recommended approach is:

1. compute [`make_poverty`](@ref) and [`make_inequality`](@ref) on the full
   sample for every run;
2. find the observations whose income is positive in **every** run, with
   [`positive_in_all`](@ref);
3. compute [`make_poverty_positive`](@ref) and
   [`make_inequality_positive`](@ref) on just those observations, for every run.

```julia
keep = positive_in_all(base.income, reform.income)
ineq_base   = make_inequality_positive(base[keep, :];   weightcol = :weight, incomecol = :income)
ineq_reform = make_inequality_positive(reform[keep, :]; weightcol = :weight, incomecol = :income)
```

Report what the subset leaves out: the number of observations, and their
weighted population. The subset depends on which runs are included, so adding
a run can change it.

The package deliberately has no option to set incomes below a floor. A floor
would record no change for someone whose loss gets deeper but who stays below
it.

## Input checks and diagnostics

Every failure throws an exception; nothing is skipped silently.

* A negative weight throws an `ArgumentError`, giving how many rows have one
  and the first of them. (Chi-square reweighting can produce negative weights;
  use a bounded distance function instead.)
* A `NaN` or infinite weight or income throws an `ArgumentError`.
* Weights that sum to zero, or empty data, throw an `ArgumentError`.
* A `missing` weight or income throws an `ArgumentError`, unless you pass
  `skip_missing = true`. Then the row is left out and counted.

Every result has a `diagnostics` field, an [`InputDiagnostics`](@ref), with the
number of rows supplied, skipped as missing and used, and the number and
weighted population with zero or negative income.

```julia
p = make_poverty(df, 125.0; weightcol = :weight, incomecol = :income, skip_missing = true)
p.diagnostics.n_missing, p.diagnostics.n_negative_income
```

## Lorenz curves and deciles

[`binify`](@ref) splits the data into groups of exactly equal population, such
as deciles, giving cumulative population and income shares (points on the
Lorenz curve), the income at each boundary and each group's mean income. A
unit that straddles a boundary is split between the two groups.

## Changes in version 2

Version 2 is a breaking release. The main changes:

* **Shorrocks was wrong in version 1.** It was multiplied by the headcount a
  second time, so it was too low by that factor. It is now
  `FGT(1) × (1 + Gini of the poverty gaps)` (Shorrocks 1995).
* Measures that need positive incomes are now in separate functions, which
  throw on zero or negative incomes. In version 1 they silently left those
  incomes out of some sums but not others, which could give impossible values
  such as a negative Theil index.
* All failures throw exceptions instead of using `@assert`, returning `NaN`,
  or dropping missing values silently. Negative weights are rejected.
* Results have a `diagnostics` field.
* Arguments are keywords. Data can be a vector, a matrix (including views) or
  any Tables.jl table. The only dependency is Tables.jl, and loading is much
  faster.

| Version 1 | Version 2 |
|---|---|
| `make_poverty(df, line, growth, :w, :y)` | `make_poverty(df, line; weightcol = :w, incomecol = :y)` |
| `make_poverty(m, line, growth, 1, 2, alphas)` | `make_poverty(m, line; fgt_alphas = alphas)` |
| `make_inequality(df, :w, :y)` | `make_inequality(df; weightcol = :w, incomecol = :y)` and `make_inequality_positive(...)` |
| `binify(df, 10, :w, :y)` | `binify(df, 10; weightcol = :w, incomecol = :y)` |
| `pov.foster_greer_thorndyke` | `pov.foster_greer_thorbecke` |
| `pov.watts`, `pov.sen`, `pov.gini_amongst_poor` | in `make_poverty_positive` |
| `pov.time_to_exit` | `time_to_exit(make_poverty_positive(...), growth)` |
| `ineq.theil_l`, `.theil_t`, `.atkinson`, `.generalised_entropy` | in `make_inequality_positive` |
| `ineq.total_population` | `ineq.population` |
| `ineq.negative_or_zero_income_count` | `ineq.diagnostics` |
| `povs_equal(a, b)`, `ineqs_equal(a, b)` | `a ≈ b` |
| `make_gini(augmented_matrix)` | `make_gini(data; ...)` |
| `add_decomposed_theil(::InequalityMeasures, ...)` | `add_decomposed_theil(::InequalityMeasuresPositive, ...)` |

## Reference

```@index
```

```@autodocs
Modules = [PovertyAndInequalityMeasures]
Order = [:module, :constant, :type, :function]
```

## Bibliography

Cobham, Alex, and Andy Sumner. "Is Inequality All about the Tails?: The Palma Measure of Income Inequality." *Significance* 11, no. 1 (2014): 10–13. [https://doi.org/10.1111/j.1740-9713.2014.00718.x](https://doi.org/10.1111/j.1740-9713.2014.00718.x).

Cowell, Frank. *Measuring Inequality*. 3rd ed. Oxford University Press, 2011.

Haughton, Jonathan, and Shahidur R. Khandker. *Handbook on Poverty and Inequality*. The World Bank, 2009. [http://documents.worldbank.org/curated/en/488081468157174849/Handbook-on-poverty-and-inequality](http://documents.worldbank.org/curated/en/488081468157174849/Handbook-on-poverty-and-inequality).

Morduch, Jonathan. "Poverty, Economic Growth, and Average Exit Time." *Economics Letters* 59, no. 3 (1998): 385–90.

Preston, Ian. "Inequality and Income Gaps." IFS Working Paper 06/25. Institute for Fiscal Studies, 2006. [https://econpapers.repec.org/paper/ifsifsewp/06_2f25.htm](https://econpapers.repec.org/paper/ifsifsewp/06_2f25.htm).

Reed, Howard, and Graham Stark. "Tackling Child Poverty Delivery Plan – Forecasting Child Poverty in Scotland." Scottish Government, 2018. [http://www.gov.scot/Publications/2018/03/2911/0](http://www.gov.scot/Publications/2018/03/2911/0).

Shorrocks, Anthony F. "Revisiting the Sen Poverty Index." *Econometrica* 63, no. 5 (1995): 1225–30.
