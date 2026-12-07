# Review of PovertyAndInequalityMeasures.jl: 6 December 2026

This is a sceptical review of PovertyAndInequalityMeasures.jl version 1.1.0, at commit `26f3b97`. It was written by Claude (Opus 5.5) in a Claude Code session with Graham Stark.

The checks below were run in Julia 1.13.4. Some of them used the HBAI 2021/22 individual file (`i2122e_2122prices.tab`, with weight `GS_INDPP`) on Graham's machine. That data was only read locally.

The review was asked to cover:

- whether the formulas are correct;
- how weighted data is used;
- how zero and negative incomes are handled;
- documentation;
- suggestions for more measures;
- plot recipes for Makie and Plots.

## Summary

The core formulas are mostly right. There are three real bugs:

1. **The Shorrocks index is wrong** whenever anyone is not poor.
2. **The Watts index collapses** when the poorest person's income reaches zero.
3. **Theil L, Theil T and Atkinson mix two populations** when there are zero or negative incomes, and can give impossible negative values.

Around those, there are problems with input checking, the tests, the dependencies and the docs.

## Formulas

### What is correct

Each formula was checked against its textbook definition, and where possible against an independent calculation.

| Measure | How it was checked |
|---|---|
| Gini | Its trapezium sum equals the mean absolute difference divided by 2μ exactly |
| Headcount, poverty gap, Foster–Greer–Thorbecke (FGT) | Against the textbook formulas |
| Sen | The package's `H·Gp + PG·(1−Gp)` is the same as the usual `H[I + (1−I)Gp]`, because `H·I = PG` |
| Hoover, Palma | Against the textbook formulas |
| Generalised entropy, GE(α) | GE(2) equals half the squared coefficient of variation |
| Atkinson | A(1) equals 1 − exp(−Theil L) |
| Theil decomposition | Both the between-group and within-group terms |

### Bug 1: the Shorrocks index is off by a factor of the headcount

The code computes `headcount × gap × (1 + Gini of gaps)`.

The Sen–Shorrocks–Thon index is defined as headcount × (average gap among the **poor**) × (1 + Gini of the gaps across the whole population). Headcount × (average gap among the poor) is just the ordinary poverty gap, so the correct value is `gap × (1 + Gini of gaps)`. The code uses the gap averaged over everyone, which counts the headcount twice.

| Data | Package | Correct |
|---|---|---|
| Test country C | 0.0625 | 0.125 |
| HBAI after housing costs (AHC) | 0.033 | 0.153 |
| HBAI before housing costs (BHC) | 0.016 | 0.094 |

For country C, the correct 0.125 was confirmed with Shorrocks' (1995) direct formula, (1/n²) Σᵢ (2n − 2i + 1)·gᵢ/z. The test expects 0.0625, so it has the same mistake built in.

### Smaller points

- **Shorrocks when nobody is poor:** it returns `NaN` instead of 0, because the Gini of all-zero gaps is 0/0.
- **"Time to exit":** this is Morduch's (1998) measure averaged over the *whole* population, not over the poor. It also treats `growth` as a continuous rate. For growth of 5% per period, the exact figure would divide by ln(1.05) rather than 0.05. The docs should say both.
- **Median:** this is the income of the person whose weight crosses the 50% point. For the World Bank example (10, 15, …, 90) it gives 25, where the usual median is 27.5. That's defensible for weighted data, but it isn't documented.
- **Spelling:** it's Foster–Greer–**Thorbecke** (Erik Thorbecke), not "Thorndyke". The misspelling is in a field name, `foster_greer_thorndyke`, so fixing it is a breaking change.

## Zero and negative incomes

### Bug 2: Watts collapses at zero income

Incomes of zero or below are left out of the Watts sum. In this test, one person has income y and three others have incomes well above the line of 125:

| Poorest income | Watts | Headcount | Gap |
|---|---|---|---|
| 10 | 0.687 | 0.5 | 0.280 |
| 1 | 1.263 | 0.5 | 0.298 |
| 0 | **0.056** | 0.5 | 0.300 |
| −10 | **0.056** | 0.5 | 0.320 |

When the poorest person loses their last pound, measured poverty falls by more than 95%.

### Bug 3: two populations mixed in one formula

The measures skip non-positive incomes inconsistently:

- Theil L, Theil T and Atkinson add up only positive incomes and divide by the number of people with positive incomes, but the mean ȳ inside the formula includes everyone.
- GE(α) leaves out negative incomes but divides by the whole population.

This can give impossible values. With incomes y, 20, 30 and 40:

| y | Gini | Theil L | Theil T | GE(2) | Atkinson(0.5) | Atkinson(2) |
|---|---|---|---|---|---|---|
| 10 | 0.250 | 0.122 | 0.106 | 0.100 | 0.056 | 0.232 |
| 1 | 0.349 | 0.603 | 0.277 | 0.201 | 0.180 | 0.841 |
| 0 | 0.361 | **−0.248** | 0.434 | 0.216 | **−0.308** | **−0.231** |
| −10 | 0.500 | **−0.366** | 0.665 | 0.406 | **−0.471** | **−0.385** |

On real data the effect is quieter but still there:

| Data | Share with zero income | Share with negative income | | Gini | Theil L | Atkinson(1) | Atkinson(2) |
|---|---|---|---|---|---|---|---|
| HBAI AHC | 0.04% | 1.54% | package | 0.381 | 0.231 | 0.206 | 0.480 |
| | | | positive incomes only | 0.368 | 0.249 | 0.221 | 0.489 |
| HBAI BHC | 0.72% | 0% | package | 0.341 | 0.196 | 0.178 | 0.397 |
| | | | positive incomes only | 0.336 | 0.204 | 0.184 | 0.401 |

### What each measure can handle

| Measure | Valid with zero incomes? | Valid with negative incomes? |
|---|---|---|
| Gini, Hoover, Palma, income shares, percentiles, GE(2), headcount, poverty gap, FGT | yes | yes (Gini can then exceed 1) |
| Theil T, GE(α > 0), Atkinson(ε < 1) | yes (they contribute 0) | no |
| Theil L, Atkinson(ε ≥ 1), GE(α ≤ 0), Watts | no | no |

### Suggested policy

By default, throw an error if a measure is asked for on data where it isn't defined. A keyword then lets the caller choose explicitly what to do instead:

- compute those measures on the positive incomes *consistently*, with their own mean and population, and report how many people were left out;
- or set every income below a floor value to that floor.

Never quietly mix the two populations. With this policy, the Theil decomposition adds up exactly again.

For poverty gaps, another common choice is to treat negative incomes as zero, so that no one's gap can be more than 100% of the line.

*This policy was revised on 7 December 2026, once comparisons between model runs were taken into account. The original is kept here so the reasoning can be followed: see "Zero and negative incomes when comparing runs" at the end of this review.*

## Weighted data

The weights are treated as frequency weights, which is right for point estimates.

The test that copies a dataset 100,000 times gives identical results. That test was commented out, but it now passes and can go back in.

The problems are all in input checking:

- **Missing values are dropped silently** from DataFrames, in both the weight and income columns.
- **`NaN`** incomes give `NaN` results with no error.
- **Weights summing to zero** give `NaN`.
- **A negative weight** fails with an accidental `DomainError`. Negative weights are plausible inputs, because chi-square reweighting can produce them.
- **Empty data** gives a `BoundsError`.
- **There are no standard errors.** For survey data, a bootstrap option would be worth offering.

## Code and API

- **Dependencies.** The package depends on CSV (only the tests use it), DataFrames, IterableTables, IteratorInterfaceExtensions, TableTraits and TableTraitsUtils. Tables.jl alone would replace them all. Loading currently takes 1.1 s.
- **Arguments.**
  - There are separate methods for a `Matrix` with column positions and for a table with column names.
  - The optional arguments are positional, as in `make_poverty(data, line, growth, 1, 2, alphas)`.
  - Matrix views are rejected with a `MethodError`.
  - Integer FGT α values are rejected too, because the struct's number type is taken from the α vector rather than from the data.

  Keyword arguments, Tables.jl, and a plain form such as `make_inequality(incomes; weights=…)` would be easier to use.
- **Errors.** Every check is an `@assert`. These should be proper exceptions, as in SurveyDataWeighting.jl version 2.
- **Structs.** `PovertyMeasures` and `InequalityMeasures` are `mutable` without needing to be. `negative_or_zero_income_count` is declared with the abstract type `Real`. The docstrings say the functions return a Dict.
- **Speed.** 1 million rows takes 0.84 s for `make_inequality` and 0.53 s for `make_poverty`, which is acceptable. `sortperm` on the income column alone takes 0.16 s, so sorting that way instead of with `sortslices` and a custom comparison would save time.
- **Other code points.** `using Base: Real` does nothing, and the `delete_negatives` option in `make_augmented` can't be reached from the public functions.

## Tests

- **The test suite crashes on Graham's machine.** The HBAI block runs if `/mnt/data/hbai/tab/` exists, but it expects `h1819.tab`, and the files are now named like `i2122e_2122prices.tab`. The block contains no `@test` either, so it belongs in `examples/`.
- **The Shorrocks test** expects the wrong value, 0.0625; it should be 0.125.
- **The decile tests** use random numbers without a fixed seed, so a failure can't be repeated.
- **Leftovers:** a lot of printing, and an unused `primitive type Amount`.

## Documentation

### Current problems

- The README and `docs/src/index.md` repeat each other.
- "Theil" is listed twice.
- The link to `biblio.md` points to a page that doesn't exist.
- The `@autodocs` block is missing `Order =`.

### What would help most

- **A page of formulas.** Give each measure as an equation, with its reference and the incomes it can handle, as in the table above.
- **A short worked example** on realistic data.
- **A section on weights**, explaining that they are treated as frequency weights.
- **Field descriptions** for the result structs, including the four columns of `deciles`.

## Measures worth adding

For tax-benefit work, these would earn their place first:

- **Concentration index, Kakwani and Reynolds–Smolensky indices.** These measure tax progressivity and redistribution:
  - Kakwani = concentration index of tax − pre-tax Gini;
  - Reynolds–Smolensky = pre-tax Gini − post-tax concentration index.

  The existing Gini code already does almost all the work.
- **S80/S20 and percentile ratios** (P90/P10, P90/P50, P50/P10). These are the headline measures in EU and HBAI statistics.
- **Top income shares** (top 1% and top 10%), and the **coefficient of variation**.
- **Welfare measures**: the equally distributed equivalent income, ȳ(1 − Atkinson), and Sen's welfare measure, ȳ(1 − Gini).
- **A relative poverty line helper**, such as 60% of the median.
- **Other poverty indices**: Clark–Hemming–Ulph / Chakravarty, Takayama and Kakwani.
- **TIP curves** (Jenkins and Lambert's "three I's of poverty") and checks for poverty dominance.
- **Later on**: the generalised (S-)Gini, polarisation measures (Wolfson, Duclos–Esteban–Ray) and Alkire–Foster multidimensional poverty.

## Plot recipes

The approach from BudgetConstraints.jl carries over. RecipesBase and Makie are added as optional dependencies, with package extensions, so they only load when the user has loaded Plots or Makie.

A recipe has to dispatch on a type the package owns. `binify` returns a plain `Matrix`, and a recipe for `Matrix` would change every matrix plot in the session. So the first step is a few small result types:

| Type | What its recipe would draw |
|---|---|
| `LorenzCurve`, and a generalised Lorenz curve | The curve plus the 45° line |
| `TIPCurve` | Jenkins–Lambert poverty curves |
| `PensParade` | Income against population rank |
| `InequalityMeasures` (already owned) | Mean income by decile, as a bar chart |

## Housekeeping

- `src/PovertyAndInequality.py` doesn't belong in `src/`.
- `.travis.yml` is dead, and the Travis and Codecov badges in the README are broken.
- There's no CI test workflow, and the Documenter workflow uses outdated actions and the old `repo=` string.
- `examples/hbai-scotland.jl` uses the deprecated PyPlot backend.

## Suggested order

1. Fix the Shorrocks index and its test.
2. Decide the policy for zero and negative incomes, then fix Watts and the mixed-population sums.
3. Check inputs, and throw exceptions instead of using `@assert`.
4. Move to Tables.jl and keyword arguments, and fix the spelling of Thorbecke. This is a breaking change, so it means version 2.0.
5. Add the plot types and recipes.
6. Add the new measures, starting with Kakwani and Reynolds–Smolensky.
7. Write the docs and do the housekeeping.

The policy for zero and negative incomes in step 2 is Graham's decision.

## References

These citations are given from memory, apart from those already in the package's bibliography. Check them before publishing.

- Cobham, Alex, and Andy Sumner. "Is Inequality All about the Tails?: The Palma Measure of Income Inequality." *Significance* 11, no. 1 (2014): 10–13. https://doi.org/10.1111/j.1740-9713.2014.00718.x
- Cowell, Frank. *Measuring Inequality*. 3rd ed. Oxford University Press, 2011.
- Foster, James, Joel Greer, and Erik Thorbecke. "A Class of Decomposable Poverty Measures." *Econometrica* 52, no. 3 (1984): 761–66.
- Haughton, Jonathan, and Shahidur R. Khandker. *Handbook on Poverty and Inequality*. World Bank, 2009.
- Jenkins, Stephen P., and Peter J. Lambert. "Three 'I's of Poverty Curves, with an Analysis of UK Poverty Trends." *Oxford Economic Papers* 49, no. 3 (1997): 317–27.
- Kakwani, Nanak C. "Measurement of Tax Progressivity: An International Comparison." *Economic Journal* 87, no. 345 (1977): 71–80.
- Morduch, Jonathan. "Poverty, Economic Growth, and Average Exit Time." *Economics Letters* 59, no. 3 (1998): 385–90.
- Osberg, Lars, and Kuan Xu. "International Comparisons of Poverty Intensity: Index Decomposition and Bootstrap Inference." *Journal of Human Resources* 35, no. 1 (2000): 51–81.
- Reynolds, Morgan, and Eugene Smolensky. *Public Expenditures, Taxes, and the Distribution of Income: The United States, 1950, 1961, 1970*. Academic Press, 1977.
- Sen, Amartya. "Poverty: An Ordinal Approach to Measurement." *Econometrica* 44, no. 2 (1976): 219–31.
- Shorrocks, Anthony F. "Revisiting the Sen Poverty Index." *Econometrica* 63, no. 5 (1995): 1225–30.
- Watts, Harold W. "An Economic Definition of Poverty." In *On Understanding Poverty*, edited by Daniel P. Moynihan. Basic Books, 1968.

## Further reading

Like the references above, these are given from memory. Check them before citing.

### General textbooks

These go alongside Cowell and Haughton & Khandker.

- **Lambert, Peter J. *The Distribution and Redistribution of Income*.** 3rd ed. Manchester University Press, 2001. Concentration curves, Kakwani and Reynolds–Smolensky, how the Gini breaks down into redistribution and reranking, and dominance. The best next book for tax-benefit work.
- **Duclos, Jean-Yves, and Abdelkrim Araar. *Poverty and Equity: Measurement, Policy and Estimation with DAD*.** Springer/IDRC, 2006. Covers almost every measure in the package and in "Measures worth adding". Unusually careful about estimating them from weighted survey data and computing standard errors.
- **Foster, James, Suman Seth, Michael Lokshin, and Zurab Sajaia. *A Unified Approach to Measuring Poverty and Inequality*.** World Bank, 2013. The ADePT handbook.
- **Jenkins, Stephen P., and Philippe Van Kerm. "The Measurement of Economic Inequality."** In *The Oxford Handbook of Economic Inequality*, edited by Wiemer Salverda, Brian Nolan, and Timothy M. Smeeding. Oxford University Press, 2009. A good short survey.

### Poverty indices

- **Zheng, Buhong. "Aggregate Poverty Measures."** *Journal of Economic Surveys* 11, no. 2 (1997): 123–62. Surveys the axioms and compares Sen, SST, Watts, Clark–Hemming–Ulph/Chakravarty, Takayama, FGT and others.
- **Shorrocks (1995)** and **Osberg & Xu (2000)**, listed under References. Osberg & Xu write SST as headcount × average gap among the poor × (1 + Gini of the gaps). That is what the code meant to do, and it shows where the extra headcount factor in Bug 1 came from.
- **Jenkins & Lambert (1997)**, listed under References, for TIP curves.

### Weighted data and estimation

- **Lerman, Robert I., and Shlomo Yitzhaki. "Improving the Accuracy of Estimates of Gini Coefficients."** *Journal of Econometrics* 42, no. 1 (1989): 43–47. Weighted Gini computed from the ranks, including how ties are handled.
- **Binder, David A., and Milorad S. Kovacevic. "Estimating Some Measures of Income Inequality from Survey Data: An Application of the Estimating Equations Approach."** *Survey Methodology* 21, no. 2 (1995): 137–45. Variance estimates for the Gini and similar measures under a complex survey design.
- **Davidson, Russell, and Jean-Yves Duclos. "Statistical Inference for Stochastic Dominance and for the Measurement of Poverty and Inequality."** *Econometrica* 68, no. 6 (2000): 1435–64.

### Zeros, negatives and extreme values

- **Chen, Chau-Nan, Tien-Wang Tsaur, and Tong-Shieng Rhai. "The Gini Coefficient and Negative Income."** *Oxford Economic Papers* 34, no. 3 (1982): 473–78.
- **Raffinetti, Emanuela, Elena Siletti, and Achille Vernizzi. "On the Gini Coefficient Normalization When Attributes with Negative Values Are Considered."** *Statistical Methods & Applications* 24 (2015): 507–21.
- **Cowell, Frank A., and Emmanuel Flachaire. "Income Distribution and Inequality Measurement: The Problem of Extreme Values."** *Journal of Econometrics* 141, no. 2 (2007): 1044–72. Explains why measures that use the log or a negative power of income (Theil L, Atkinson with ε ≥ 1, Watts, GE(α ≤ 0)) react so strongly to tiny incomes. That is the problem behind Bugs 2 and 3.
- **Department for Work and Pensions. *Households Below Average Income: Quality and Methodology Information Report*.** Published with each release. Sets out the official UK conventions for negative and very low incomes.

### Other measures in "Measures worth adding"

- **Atkinson, Anthony B. "On the Measurement of Inequality."** *Journal of Economic Theory* 2, no. 3 (1970): 244–63. The source for the Atkinson index and the equally distributed equivalent income.
- **Wolfson, Michael C. "When Inequalities Diverge."** *American Economic Review* 84, no. 2 (1994): 353–58. Polarisation.
- **Duclos, Jean-Yves, Joan Esteban, and Debraj Ray. "Polarization: Concepts, Measurement, Estimation."** *Econometrica* 72, no. 6 (2004): 1737–72.
- **Alkire, Sabina, and James Foster. "Counting and Multidimensional Poverty Measurement."** *Journal of Public Economics* 95, no. 7–8 (2011): 476–87.

If you read only two: Lambert for the redistribution measures, and Duclos & Araar for estimating everything from weighted survey data.

## Standard errors without bootstrapping

Added after the review, in answer to a question. Like the reading list, these sources are given from memory, so check them before relying on them.

The main alternative to the bootstrap is **linearisation**, also called the delta method or the influence-function approach. Eurostat uses it for its official poverty and inequality statistics. There are also older direct formulas for particular measures.

### How linearisation works

For each observation, you work out an influence value z_i: roughly, how much that observation shifts the measure. The measure's variance is then approximately the variance of the weighted total Σ wᵢzᵢ. A total is the easiest thing in survey sampling to get a variance for, and the standard formulas for a total already allow for strata and clustering.

- **FGT measures** are weighted means, so z_i is almost immediate. A relative poverty line such as 60% of the median is itself estimated, which adds an extra term involving the income density at the line. See Berger & Skinner, "Variance Estimation for a Low Income Proportion", *Journal of the Royal Statistical Society C* (2003), and Preston, *Journal of Official Statistics* (1995).
- **Gini, quintile share ratio, Theil, GE and Atkinson** all have known influence functions:
  - Deville, "Variance Estimation for Complex Statistics and Estimators: Linearization and Residual Techniques", *Survey Methodology* (1999), gives the general method.
  - Osier, "Variance Estimation for Complex Indicators of Poverty and Inequality Using Linearization Techniques", *Survey Research Methods* (2009), works through the Eurostat measures.
  - Binder & Kovacevic (1995), in "Further reading", does the same through estimating equations.
- **Calibrated weights fit in neatly.** If the weights came from calibration, as SurveyDataWeighting produces them, you regress z on the calibration variables and use the residuals in place of z (Deville & Särndal 1992). The variance falls, often by a lot, because calibration removes the part of the variation the targets explain. This would make a natural follow-on to SurveyDataWeighting.jl.

### Formulas for particular measures (simple random sampling)

- Kakwani, "Statistical Inference in the Measurement of Poverty", *Review of Economics and Statistics* (1993), covers FGT, Sen and Watts.
- Bishop, Formby & Zheng (1997) cover the Sen index.
- For the Gini:
  - Yitzhaki's jackknife shortcut, *Journal of Business & Economic Statistics* (1991);
  - Ogwang's regression trick (2000);
  - Davidson, "Reliable Inference for the Gini Index", *Journal of Econometrics* (2009). Davidson also points out that the usual asymptotic intervals cover badly in heavy-tailed samples.

### Other replication methods

The jackknife and balanced repeated replication resample like the bootstrap, but are often cheaper and better understood for stratified, clustered designs. If you do bootstrap, the Rao–Wu rescaling bootstrap is the version that respects the survey design.

### Practical points

1. **Without the sample design, every method is optimistic.** The FRS is a clustered, stratified sample, so formulas or a bootstrap that treat it as a simple random sample understate the error. You need the primary sampling unit (PSU) and stratum for each household. It is not certain that the End User Licence version includes them, but DWP publishes design factors that could be used to scale up the simple-random-sampling errors.
2. **Existing implementations to check against:**
   - R's **convey** package does linearised standard errors for most of these measures, with full survey design. It would be an excellent reference for tests.
   - **laeken** and **vardpoor** in R.
   - **DASP**, the Stata package by Araar & Duclos.

Linearised standard errors would suit this package well. Most of the influence functions are only a few lines once the measure itself is computed. The new code would then just need an optional cluster/stratum argument.

## Zero and negative incomes when comparing runs

Added on 7 December 2026. This section adds to the "Suggested policy" earlier in the review rather than replacing it, so that the reasoning can be followed. It went through three stages.

### Stage 1: the problem

Scotben results are mostly comparisons between at least two runs of the model, a base and one or more reforms, on the same households. One run may produce more zero or negative incomes than another.

The earlier policy offered "positive incomes only, computed consistently" as an option. Running each scenario twice (full sample, then positives only) does not by itself solve the problem. If each run drops its *own* non-positive incomes, base and reform are measured on different populations, and the results can be perverse. For example, a reform that pushes a poor household from £5 a week to −£2 removes it from Theil L. Measured inequality can then fall because someone got poorer.

This happens in practice. Benefits cannot be negative, but council tax and, for AHC, housing costs are subtracted from net income. So reforms to council tax, council tax reduction or housing support change how many incomes are negative.

### Stage 2: Claude's first answer

Claude suggested three options, from best to worst.

1. **The same floor in every run.** Set any income below a small floor to the floor, using the same floor in every scenario, and keep every household. Report two or three floors as a sensitivity check (Cowell & Flachaire 2007).
2. **A fixed population**, chosen before looking at reform results. For example, exclude households with non-positive income in any scenario being compared.
3. **Headline measures that do not need positive incomes**, such as Gini and FGT. Theil L, Atkinson ε ≥ 1 and Watts would be secondary measures, computed with option 1.

Claude recommended options 1 and 3 together, plus diagnostics: the weighted count of non-positive incomes in each run, and the number of households that crossed zero.

### Stage 3: the design adopted

Graham objected to floors:

> I worry about putting floors in because you could easily imagine e.g. cutting benefits from self-employed people who are making losses & I dislike the idea of saying their position hasn't changed (is that what setting a floor would do?).

That is what a floor does. Suppose a self-employed household is at −£20 a week before the reform and −£60 after. With a floor of £1, both runs record £1, so the log-based measures record no change. A floor only records a change for households that start above it.

Graham proposed instead:

1. run Scotben on the full sample;
2. compute every measure that can handle negative incomes on all the output;
3. in Scotben, take the subset of households whose income is positive in **every** run, and compute the remaining measures on that subset.

This is Claude's option 2, with the population chosen as "positive in all runs". It is better than the floor. No incomes are invented. The measures that can handle negatives see everyone, including the loss-making households. The other measures are honestly limited to a group that can be described, and that group is the same in every run.

Points to settle when building it:

1. **Which measures go in which group.** This isn't quite "supports negatives or not":
   - **Full sample:**
     - headcount, FGT gap measures;
     - Sen–Shorrocks–Thon: the gaps are always ≥ 0, so their Gini is fine;
     - Gini of the whole distribution, which is fine while total income is positive;
     - Hoover, Palma, the median and percentiles.
   - **Positive subset:** Theil L and T, every GE(α), every Atkinson ε, Watts and time to exit.
   - **Sen also belongs in the subset.** It uses the Gini of incomes *among the poor*. Where many of the poor have negative incomes, their total income can be near zero or negative, and then that Gini makes no sense.
   - **Theil T, GE(α > 0) and Atkinson with ε < 1** cope with zeros but not negatives, so they belong in the subset too.
2. **FGT with negative incomes.** With income y below zero, the gap (z − y)/z is greater than 1. Many implementations cap y at 0, which is a floor again. Leaving the gap uncapped fits the objection to floors: FGT(1) and FGT(2) then grow as losses deepen. That is what makes the full-sample results show the self-employed example. Check what the code does now, and state the choice in the docs.
3. **The subset depends on which runs are included.** Adding a scenario can shrink the subset, and then earlier results for the subset measures change. Either fix the set of runs for each piece of analysis, or report the subset's definition and size alongside every result.
4. **Near-zero positive incomes.** An income of £0.50 a week is positive, but it can still dominate Theil L and Watts. A small positive threshold for joining the subset is one option. It only excludes households, and doesn't change anyone's income. Either way, report how sensitive the results are.
5. **Diagnostics to report with every comparison:**
   - the weighted share of the population in the subset;
   - the number of households that are positive in the base run but not in the reform. These are the households the reform pushed out of view of the subset measures.
6. **It works with bootstrapping.** Membership of the subset is a fixed property of each household, worked out across runs, so it doesn't depend on the weights. In each replicate, compute the subset measures over the resampled households that are in the subset, with the same calibrated weights. Don't recalibrate to the subset.

### What this means for the package

- **Subset-only measures throw an exception** if they are given any non-positive income. If Scotben forgets to take the subset, the program dies rather than reporting nonsense. This keeps the error-by-default rule from the original policy.
- **`make_inequality` should be split.** At present it computes everything in one call. It should become a function that is safe with negatives and one that needs positive incomes, or take a keyword saying which group of measures to compute. The same goes for Sen, Watts and time to exit in `make_poverty`.
- **The `floor` option is dropped.** The "positive incomes only" option is also dropped from the package, because taking the subset across runs is Scotben's job.
- **An optional helper**, such as `positive_in_all(incomes)`, could return the subset mask from a matrix of incomes with one column per run.
