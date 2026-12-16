# Bayesian tutorial — from deaths to a posterior

**What mortality intensity is consistent with four deaths in 100 lives?** Estimate a common intensity, turn it into a one-year prediction, then assess whether the experience supports a change to a baseline assumption.

Start in a fresh session with [ExperienceAnalysis 3](index.md) and run the blocks in order. This tutorial uses an exact Gamma update. No sampler is required. The [Turing tutorial](turing.md) uses the same data to fit a hierarchical model.

## 1. Measure time at risk

Group 1 has 75 lives and group 2 has 25. In each group two people die on July 1, day 183 of a 366-day year. Everyone else remains under observation through December 31. Use `EventIntensity()` because the timing of each death is available. The census has an `event` column, which `exposure_table` reads by default.

```@example posterior
using Dates, DataFrames, ExperienceAnalysis

died = [id in (1, 2, 76, 77) for id in 1:100]

census = DataFrame(
    group = [id <= 75 ? 1 : 2 for id in 1:100],
    issue_date = Date(2024, 1, 1),
    end_date = [d ? Date(2024, 7, 1) : Date(2024, 12, 31) for d in died],
    event = died,
)
first(census, 3)
```

Build the rows with a baseline intensity of 0.04, then add them up:

```@example posterior
study = Study(Anniversary(Year(1)), EventIntensity())
at_risk = exposure_table(study, census; expected = 0.04)

observed = only(experience_summary(at_risk)) # hide
@assert observed.events == 4 && observed.exposure == 98 # hide
@assert observed.expected ≈ 3.92 # hide
DataFrame(experience_summary(at_risk))
```

There are `96 + 4 * 0.5 = 98` years at risk. The crude rate is `4 / 98`, about 4.08 deaths per 100 exposure years. A baseline intensity of 0.04 implies 3.92 expected deaths. The baseline lets us compute A/E. We choose the prior separately.

## 2. Choose a prior and update it

Assume that the lives are independent and share one constant intensity `m`. Assume also that the end of observation on December 31 says nothing about a life's mortality. This is noninformative censoring. With `D` deaths and `T` years at risk, the likelihood is proportional to `m^D * exp(-m * T)`. Using the recorded event day in the exposure is a daily approximation to continuous event times.

Use a Gamma prior with **shape 2 and rate 50**. Its mean is `2 / 50 = 0.04`. The rate contributes the equivalent of 50 exposure years to this update. These are illustrative assumptions. Choose the strength from information independent of the study to avoid counting the same experience twice.

!!! tip "Why use a Gamma prior?"
    For a constant intensity, a Gamma prior gives a Gamma posterior. The update is exact: add the deaths to the shape and the years at risk to the rate. It needs no sampler and no convergence checks. The result is a full distribution, so it gives credible intervals and predictive probabilities as well as a point estimate.

    The posterior mean is a weighted average of the prior mean and the crude rate. Here it is `(50 / 148) * 0.04 + (98 / 148) * (4 / 98)`, where `148 = 50 + 98`. The weight on the study, `98 / 148`, grows with the years at risk, like a credibility factor.

    Separate groups still have exact updates, as section 5 shows. Many models that link the intensities have no exact update, for example a mortality curve across ages or groups that share information through a common prior. Then sample the posterior with MCMC instead, as in the [Turing tutorial](turing.md) and the [Bayesian Mortality Modeling](https://modernfinancialmodeling.com/bayesian-mortality) chapter of *Modern Financial Modeling*.

```@example posterior
post = only(gamma_posterior(at_risk; shape = 2, rate = 50, level = 0.95))
@assert post.shape == 2 + observed.events # hide
@assert post.rate == 50 + observed.exposure # hide
@assert post.mean ≈ 6 / 148 # hide
DataFrame([post])
```

The posterior has shape 6 and rate 148. Its mean is **4.05 deaths per 100 exposure years**. The equal-tailed 95% credible interval ranges from about 1.49 to 7.88 deaths per 100 exposure years. Under this model and prior, 95% of the posterior probability for the intensity lies in that interval. A future death count has additional uncertainty.

The field `post.rate` is the **Gamma rate parameter**. Use `post.mean` for the posterior mean intensity. Distributions.jl takes a scale as its second argument, so the equivalent distribution is `Gamma(post.shape, inv(post.rate))`.

## 3. Predict a one-year outcome

What probability of death would you assign to one new life from this population? At a fixed intensity `m`, one-year survival is `exp(-m)`. Average survival over the Gamma posterior with shape `a` and rate `b` to get `(b / (b + 1))^a`. This assumes the new life faces the same intensity for the full year with no competing exit.

```@example posterior
one_year_survival = (post.rate / (post.rate + 1))^post.shape
next_year_q = 1 - one_year_survival
@assert isapprox(next_year_q, 0.0395988268; atol=1e-9) # hide
next_year_q # hide
```

The predictive probability is **3.96%**. An annual intensity and a one-year probability have different units. Averaging survival across the posterior also accounts for uncertainty in the intensity.

## 4. Estimate a multiplier on expected events

Suppose each intensity is its baseline times an unknown multiplier `k`. Give `k` a Gamma prior with mean one. With `offset = :expected`, the update adds the deaths to the shape and the expected deaths to the rate.

```@example posterior
multiplier = only(
    gamma_posterior(at_risk; shape = 2, rate = 2, offset = :expected)
)
@assert multiplier.offset ≈ 98 * 0.04 # hide
@assert multiplier.mean ≈ 6 / (2 + 3.92) # hide
DataFrame([multiplier])
```

The raw A/E is 1.020. The posterior mean multiplier is 1.014, with a 95% credible interval of about 0.372 to 1.971. One is well inside this interval. Four deaths leave substantial uncertainty about the size and direction of a change.

Here all policies have the same baseline. The two priors are consistent under `m = 0.04 * k`, which gives a useful check.

```@example posterior
@assert post.lower ≈ 0.04 * multiplier.lower # hide
@assert post.upper ≈ 0.04 * multiplier.upper # hide
@assert post.mean ≈ 0.04 * multiplier.mean # hide
post.mean ≈ 0.04 * multiplier.mean
```

With varying baseline intensities, the multiplier preserves their relative differences. Supply the annual inputs to `exposure_table` using a column or a function. If an event has zero expected deaths, check the assumption lookup. No finite multiplier can explain that event.

## 5. Decide which observations belong together

**Separate estimates.** Use `by` for an independent update in each group. Each group starts with the same fixed prior.

```@example posterior
groups = gamma_posterior(at_risk; shape = 2, rate = 50, by = :group)
@assert [g.offset for g in groups] == [74, 24] # hide
@assert [g.mean for g in groups] ≈ [4/124, 4/74] # hide
DataFrame(groups)
```

The same results as rates per 100 years, with the crude rate for comparison:

| Group | Deaths | Exposure years | Crude rate per 100 years | Posterior mean per 100 years |
|:---|---:|---:|---:|---:|
| 1 | 2 | 74 | 2.70 | 3.23 |
| 2 | 2 | 24 | 8.33 | 5.41 |

The prior contributes 50 of 124 years in the first group and 50 of 74 in the second. That explains why the smaller group's estimate moves further toward 4 per 100 years. The groups do not learn from one another in this calculation.

**One estimate across batches.** If the two batches represent a single population, combine their sufficient statistics and apply the prior once. A common intensity needs only the event count and time at risk.

```@example posterior
batch1 = experience_totals(at_risk[1:75])
batch2 = experience_totals(at_risk[76:100])
totals = batch1 + batch2

@assert only(gamma_posterior(totals; shape=2, rate=50)) == post # hide
@assert study_loglikelihood(0.04, totals) ≈ study_loglikelihood(0.04, at_risk) # hide
DataFrame(gamma_posterior(totals; shape = 2, rate = 50))
```

This is the posterior from section 2.

**Partial pooling.** To estimate how much the groups differ using the data, continue to [Partial pooling with Turing](turing.md). Keep the individual rows for covariates and binary observation windows. A Gamma intensity update requires unweighted `EventIntensity()` observations. For annual probabilities use [`study_loglikelihood`](@ref) with `AnnualProbability()` rows.
