# Claude Code session: PovertyAndInequalityMeasures.jl, 6–7 December 2026

This is a record of a Claude Code session between Graham Stark and Claude (Opus 5.5), which took PovertyAndInequalityMeasures.jl from version 1.1.0 to 2.0.0.

The user's messages are quoted exactly. Claude's replies are condensed, and tool output is left out except where the numbers matter. The full review, with its later additions, is in [claude_review_2026-12-06.md](claude_review_2026-12-06.md).

---

## 1. The review

> **User:** A third package I'd like you to roast is ../PovertyAndInequalityMeasures.jl . Things I'm especially interested in: correctness of the formulas I use, use of weighted data, handling of zeros and negatives, better (any!) documentation suggestions for additional measures, and your clever trick with Makie and Plots recepies. But anything else you see as well. Thanks.

**Claude** read the whole package, checked each formula against its textbook definition, and wrote probe scripts that tested the package on small examples and on HBAI data. Its findings were as follows.

**Correct:** Gini, headcount, poverty gap, FGT, Sen, Hoover, Palma, generalised entropy, Atkinson and the Theil decomposition.

**Three bugs.**

1. **Shorrocks** was multiplied by the headcount twice. For the World Bank's Country C it gave 0.0625 rather than 0.125; on HBAI it gave 0.033 rather than 0.153 (AHC) and 0.016 rather than 0.094 (BHC).
2. **Watts** collapsed from 1.263 to 0.056 when the poorest income went from 1 to 0, because zero incomes were skipped.
3. **Two populations mixed in one formula.** Theil, GE and Atkinson summed over positive incomes only, but used a mean taken over everyone. With a zero income, Theil L and Atkinson went negative. On HBAI AHC, where 1.54% of incomes are negative, Theil L was 0.231, against 0.249 computed consistently on positive incomes.

**Silent failures.** Missing values were dropped without a word, `NaN` gave `NaN` results, zero total weight gave `NaN`, and a negative weight, empty data, a matrix view or integer FGT α each failed with an accidental error. Every check was an `@assert`.

**Other points.** The median is the lower weighted median, which is defensible but undocumented. "Thorbecke" was misspelt in a field name. Loading took 1.1 s because of five table-handling dependencies. The test suite crashed on Graham's machine because it expected an HBAI file that had been renamed.

Claude also suggested further measures, a design for plot recipes that avoids type piracy, and an order of work.

> **User:** yes, please.

**Claude** wrote the review to `docs/claude_review_2026-12-06.md`. It asked for two decisions: a policy for zero and negative incomes, and where to start.

## 2. Reading

> **User:** Wow, that's more mitakes than I expected. Could you suggest some reading on the measures you propose (I only know the World Bank one and Cowell's book)? Also, commit the review please.

**Claude** committed the review (`ca7e71b`) and suggested reading, given from memory and to be checked. If only two: Lambert, *The Distribution and Redistribution of Income*, for the redistribution measures; and Duclos & Araar, *Poverty and Equity*, for estimating everything from weighted survey data. Others included Zheng's 1997 survey of poverty indices, Lerman & Yitzhaki and Binder & Kovacevic on weighted data, and Cowell & Flachaire on why log-based measures react so strongly to tiny incomes.

> **User:** add the reading list to the review and commit

Committed as `6ce499e`. The version in the file adds volume and page numbers, also from memory.

> **User:** scotben's weighting tests all run fine with the new surveydataweighting, btw.

## 3. Standard errors

> **User:** To your knowledge, are there methods for calculating standard errors for these measures other than bootstrapping?

**Claude:** yes. The main alternative is **linearisation** (the influence-function approach), which Eurostat uses. Each observation gets an influence value, and the measure's variance is approximately the variance of a weighted total, for which the standard survey formulas already allow for strata and clustering. If the weights came from calibration, the residuals from regressing the influence values on the calibration variables give smaller, correct variances (Deville & Särndal 1992), which ties in with SurveyDataWeighting.jl. There are also direct formulas for particular measures (Kakwani 1993 for FGT, Sen and Watts; several for the Gini), and other replication methods. Without the PSU and stratum for each household, every method understates the error. R's `convey` package would be a good reference for tests.

> **User:** add this to the review and commit

Committed as `cbcc5cb`.

## 4. Bootstrapping a whole model and comparing reforms

> **User:** I have a vague plan to bootstrap the entire Scottish Tax Benefit model - all the outputs, including the poverty and inequality measures. One possibly important conideration is that we're mainly interested in comparing poverty under a reform: can we be certain poverty/inequality would change after a certain benefit or tax was reformed?

**Claude** made these points. This discussion is not in the review.

1. **Bootstrap the difference, not the two levels.** Base and reform use the same households, so their estimates are strongly correlated and the change has a much smaller standard error than either level. Each replicate must run both and record the difference. Comparing two separate confidence intervals for overlap will wrongly find "no significant change". (Goedemé et al. for EUROMOD; Pudney & Sutherland 1994 for a UK model.)
2. **The model probably needn't be rerun.** A bootstrap resample just multiplies each household's weight. If simulated incomes don't depend on the weights, run base and reform once and recompute only the measures with each set of replicate weights. Anything that depends on weighted aggregates, such as revenue neutrality, does need a rerun.
3. **Recalibrate inside each replicate,** rerunning SurveyDataWeighting on the resampled weights. Leaving it out generally makes the errors too wide.
4. **Resample PSUs within strata** (the Rao–Wu rescaling bootstrap), not households.
5. **Small reforms give lumpy results,** because a change in headcount comes only from the few households that cross the line. Use percentile intervals and report how many sample households changed status.
6. **Sometimes the direction is certain.** If no one is worse off and the line is fixed, FGT cannot rise. With a relative line it can.
7. **Sampling error isn't the whole uncertainty.** Take-up, benefit under-reporting, uprating and behaviour are often larger.
8. **Linearisation handles paired differences too,** with z_reform − z_base for each household.

For the package, this suggests measures that accept replicate-weight matrices, and a helper that returns the distribution of each change.

## 5. Fixing Shorrocks

> **User:** I see what you mean about Shorrocks. I misread the formula.

**Claude:** an easy mistake. SST is written both as H · Ī_p · (1 + Gᵖ), with Ī_p the average gap *among the poor*, and as FGT(1) · (1 + Gᵖ). The package's `gap` is FGT(1), which already includes H.

> **User:** go ahead and fix Shorrocks

**Claude** fixed the formula, made Shorrocks and the Gini of the gaps 0 rather than `NaN` when no one is poor, and corrected the test to 0.125.

## 6. Zero and negative incomes when comparing runs

> **User:** On measures that can't handle zeros or negatives: I have a new worry: we're comparing results from at least tax-benefit model runs, so what if one run produces more negatives that the other? i suspect we have to run all this twice, as you suggest, once for the whole dataset and once for just positive incomes.

**Claude:** running each scenario on its own positive incomes measures base and reform on different populations. A reform that pushes someone below zero removes them from Theil L, so measured inequality can fall because someone got poorer. This happens in practice, because council tax and housing costs are subtracted from net income. Claude suggested the same floor in every run, a fixed population, and headline measures that don't need positive incomes.

> **User:** what about: 1) we run scotben with the full sample; 2) we compute all the poverty measures that support negatives on all the output; 3) we make a subset of all the hhlds that are positive in all the runs and do the rest of the measures on those? Step 3) would have to be done in scotben, but is easy enough. I worry about putting floors in because you could easily imagine e.g. cutting benefits from self-employed people who are making losses & I dislike the idea of saying their position hasn't changed (is that what setting a floor would do?).

**Claude:** yes, that is what a floor does: a household at −£20 before and −£60 after is recorded at the floor both times. Graham's design is better. It invents no incomes, the measures that can handle negatives see everyone, and the others use the same described population in every run. Claude listed which measures belong in which group (Sen goes with the positive group, because it uses the Gini of incomes among the poor), recommended leaving FGT gaps uncapped, and noted that the subset depends on which runs are included, that near-zero incomes still matter, which diagnostics to report, and that it works with bootstrapping.

> **User:** please update the review, but could you add this on rather than replace what was there. It's useful to me to see your (our?) reasoning evolve.

**Claude** added a section in three stages: the problem, its first answer, and the design adopted. The original policy was kept, with a one-line pointer to the update.

> **User:** commit them separately, please

Committed as `5d8577c` (the Shorrocks fix) and `a623c83` (the review).

## 7. Version 2.0.0

> **User:** I think we have a good solution here for the negatives values. So we should go ahead with these changes. One thing I'd like to have an additional check for  is negative weights on input. As you note that can happen with chi-square weighting but it's definitely not acceptable. It would be useful if the new output included some diagnostic information, such as the number of missing and negative values encountered. You mentioned a number of possible additional poverty and inequality measures: I'd rather not have those included in the live module just yet as I haven't actually read the papers you suggested yet, but a seperate file with suggested implementations would be nice. Since we're likely bumping versions I'm happy if there are breaking changes.

**Claude** checked how Scotben calls the package, then rewrote the module.

> **User:** Don't worry about breaking ScotBen: I'm happy to rewrite those bits.

**The negatives design.**

- `make_poverty` (headcount, gap, FGT, Shorrocks) and `make_inequality` (Gini, Hoover, Palma, median, deciles) accept any income. Poverty gaps are not capped at 1.
- `make_poverty_positive` (Watts, Sen) and `make_inequality_positive` (Theil, GE, Atkinson) throw on any zero or negative income.
- `positive_in_all(base, reform, ...)` returns the mask of observations positive in every run.
- `make_inequality` also throws if total income, or the bottom 40%'s share needed for the Palma, isn't positive. In the first test data Claude wrote, the bottom 40% had a negative share, and the function correctly refused.

**Input checks.** Negative weights throw, giving the count and the first row. `NaN`, infinite values, zero total weight, empty data, a non-positive poverty line, and negative α or ε all throw. Missing values throw unless `skip_missing=true`.

**Diagnostics.** Every result has an `InputDiagnostics`: rows supplied, missing and used, zero-weight rows, and the count and weighted population with zero and negative incomes.

**Other changes.** Keyword arguments; data as a vector, matrix (including views) or any Tables.jl table; Tables.jl the only dependency, so loading fell from 1.1 s to 0.014 s; `foster_greer_thorbecke` spelt correctly; `time_to_exit` a function; `a ≈ b` in place of `povs_equal` and `ineqs_equal`. The tests (249, all passing) no longer read local HBAI data and use fixed seeds. The docs were rewritten, with a section on comparing runs and a table mapping version 1 calls to version 2.

**Checked on HBAI 2021/22:** Gini 0.381, Theil L on positive incomes 0.249, Atkinson(1) 0.221 and Atkinson(2) 0.489 (AHC), and Shorrocks 0.153 (AHC) and 0.094 (BHC), all matching the review's independent figures.

**Proposed measures.** `proposals/AdditionalMeasures.jl`, not loaded by the package, has suggested implementations of quantiles and percentile ratios, S80/S20, top shares, CV, equally distributed equivalent income, Sen welfare, relative poverty lines, concentration, Kakwani and Reynolds–Smolensky indices, CHU, Chakravarty and Takayama poverty indices, TIP curves, poverty dominance, the generalised Gini, Wolfson polarisation and Alkire–Foster. `proposals/test_additional_measures.jl` has 82 checks against the package and against identities from the literature, such as RS = t/(1−t)·K when nobody is reranked. All pass, but the formulas are from memory and should be checked against the papers.

> **User:** COmmit please. Thank you very much.

Committed as `ab405d0`, version 2.0.0.

> **User:** Let me read through all this for a wee while. Could you write a transcript into docs/ please?

That is this file.

## Still to do

- **Release:** push, then comment `@JuliaRegistrator register` on the version 2.0.0 commit, with release notes starting "Breaking:". The registry waits 3 days before merging a breaking release.
- **Scotben:** allow version 2 in the compat entry, and change the calls using the table in the docs.
- **Not yet done:** plot recipes, a CI test workflow (the README still has a Travis badge), replicate-weight and bootstrap helpers, and the HBAI example, which was updated but not run.
- **For you to decide:** whether missing values should throw by default, and which of the proposed measures to adopt once you've read the papers.
