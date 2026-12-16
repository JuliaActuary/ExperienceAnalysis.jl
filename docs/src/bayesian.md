# A Bayesian mortality study

We expected 3.92 deaths and observed four. The counts are close, but how much can four deaths tell us about the underlying mortality?

Start a fresh Julia session with [ExperienceAnalysis 3](index.md) and run the examples in order.

## Four deaths among 100 lives

We have 75 lives in group 1 and 25 in group 2. In each group two people died on July 1, day 183 of a 366-day year. We followed everyone else through December 31.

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

`EventIntensity()` counts time at risk through the day of death. `exposure_table` reads the `event` column by default. We'll calculate A/E using a baseline intensity of 0.04 per year.

```@example posterior
study = Study(Anniversary(Year(1)), EventIntensity())
at_risk = exposure_table(study, census; expected = 0.04)

observed = only(experience_summary(at_risk)) # hide
@assert observed.events == 4 && observed.exposure == 98 # hide
@assert observed.expected ≈ 3.92 # hide
DataFrame(experience_summary(at_risk))
```

Each death contributes half a year, giving us `96 + 4 * 0.5 = 98` years at risk and 3.92 expected deaths. The crude rate is `4 / 98`, about 4.08 deaths per 100 exposure years.

## How much weight should the experience get?

Suppose the lives are independent and all have the same constant force of mortality, or intensity, `m`. We also assume that ending observation on December 31 tells us nothing about a person's mortality. This is called *noninformative censoring*.

The *likelihood* tells us how well each possible `m` explains the experience. For `D` deaths in `T` years at risk, it's proportional to `m^D * exp(-m * T)`. The model uses continuous time, which we approximate by counting through the recorded day of death.

A *prior* is a probability distribution for `m` that describes our uncertainty before seeing this experience. We'll use a Gamma distribution with shape 2 and rate 50. We've chosen its mean, `2 / 50 = 0.04`, to match our A/E assumption. The rate gives the prior the weight of 50 exposure years. These values are illustrative. Choose them independently of this study to avoid counting the same experience twice.

The *posterior* is the distribution of `m` after we update the prior with the likelihood. Here it's another Gamma distribution. We can calculate it exactly by adding deaths to the shape and years at risk to the rate, without simulation or convergence checks.

```@example posterior
post = only(gamma_posterior(at_risk; shape = 2, rate = 50, level = 0.95))
@assert post.shape == 2 + observed.events # hide
@assert post.rate == 50 + observed.exposure # hide
@assert post.mean ≈ 6 / 148 # hide
DataFrame([post])
```

The posterior has shape 6 and rate 148. Its mean is 4.05 deaths per 100 exposure years. The equal-tailed 95% *credible interval* runs from about 1.49 to 7.88 deaths per 100 exposure years. Given the model, prior and data, the intensity has a 95% probability of lying in this range, with equal probability in each tail. A future death count has additional uncertainty.

!!! tip "Reading the Gamma parameters"
    `post.rate` is the rate parameter of the Gamma distribution. For the mortality estimate, use `post.mean`. Distributions.jl takes a scale as its second argument, so write `Gamma(post.shape, inv(post.rate))`.

The posterior mean is a weighted average of the prior mean and the crude rate. Since `148 = 50 + 98`, we get `(50 / 148) * 0.04 + (98 / 148) * (4 / 98)`. The weight on experience, `98 / 148`, grows with exposure, much like a credibility factor.

## A probability for one new life

Suppose a new life faces the same intensity for a full year with no competing exit. For a given `m`, one-year survival is `exp(-m)`. We can allow for uncertainty in `m` by averaging survival over the posterior. For a Gamma distribution with shape `a` and rate `b`, this gives `(b / (b + 1))^a`.

```@example posterior
one_year_survival = (post.rate / (post.rate + 1))^post.shape
next_year_q = 1 - one_year_survival
@assert isapprox(next_year_q, 0.0395988268; atol=1e-9) # hide
next_year_q # hide
```

The predictive probability of death is 3.96%. That's the chance of death for one new life over a year. The intensity of 4.05 measures deaths per 100 exposure years.

## How much should we change the assumption?

Suppose we want to multiply each baseline intensity by the same factor `k`, preserving the relative differences between lives. The annual intensities can come from a column or a function passed to `exposure_table`.

### Check the prior before using the deaths

How far off could the table be for these lives? A Gamma prior with shape and rate both 2 has mean 1. So does one with shape and rate both 25. A rate of 25 gives the prior as much weight as experience with 25 expected deaths, compared with 3.92 in this study. On this exposure each multiplier implies `3.92 * k` expected deaths.

Add Distributions.jl with `Pkg.add("Distributions")`. We pass `1 / n` as the scale for a Gamma distribution with rate `n`.

```@example posterior
using Distributions: Gamma, cdf, ccdf, quantile

function check_prior(n)
    prior = Gamma(n, 1 / n)
    lo = quantile(prior, 0.025)
    hi = quantile(prior, 0.975)
    return (
        shape_and_rate = n,
        lower = lo,
        upper = hi,
        below_half = cdf(prior, 0.5),
        above_double = ccdf(prior, 2),
    )
end

priors = DataFrame(check_prior.([2, 25]))
@assert round.(priors.lower; digits = 2) == [0.12, 0.65] # hide
@assert round.(priors.upper; digits = 2) == [2.79, 1.43] # hide
@assert round(100 * priors.below_half[1]) == 26 # hide
@assert round(100 * priors.above_double[1]) == 9 # hide
priors
```

Under the first prior there's about a 26% chance that mortality is below half the table rate and a 9% chance it's more than double. The central 95% range for `k` is about 0.12 to 2.79. Now multiply each range by the expected deaths in the study.

```@example posterior
baseline = sum(row.expected for row in at_risk)
deaths = DataFrame(
    shape_and_rate = priors.shape_and_rate,
    deaths_lower = baseline .* priors.lower,
    deaths_upper = baseline .* priors.upper,
)
@assert baseline ≈ 3.92 # hide
@assert round.(deaths.deaths_lower; digits = 2) == [0.47, 2.54] # hide
@assert round.(deaths.deaths_upper; digits = 2) == [10.92, 5.60] # hide
deaths
```

That's 0.47 to 10.92 expected deaths, compared with 2.54 to 5.60 under the tighter prior. Actual counts can vary even if we know `k` exactly.

Would you allow that much variation for a standard table fitted to similar lives? Choose the prior using independent experience and what you know about how the table was built. Don't tune it to the A/E you observed.

### Update both priors

With `offset = :expected` we still add deaths to the shape, but now we add expected deaths to the rate. We'll start with the wider prior.

```@example posterior
multiplier = only(
    gamma_posterior(at_risk; shape = 2, rate = 2, offset = :expected)
)
@assert multiplier.offset ≈ 98 * 0.04 # hide
@assert multiplier.mean ≈ 6 / (2 + 3.92) # hide
DataFrame([multiplier])
```

The raw A/E is 1.020 and the posterior mean multiplier is 1.014. The 95% credible interval runs from about 0.372 to 1.971. A multiplier of 1 would leave the assumption unchanged. Four deaths tell us little about the direction or size of a change.

Now update the tighter prior with the same four deaths.

```@example posterior
tighter = only(
    gamma_posterior(at_risk; shape = 25, rate = 25, offset = :expected)
)
comparison = DataFrame(
    prior = ["Wider", "Tighter"],
    mean = [multiplier.mean, tighter.mean],
    lower = [multiplier.lower, tighter.lower],
    upper = [multiplier.upper, tighter.upper],
)
@assert tighter.events == multiplier.events == 4 # hide
@assert round(4 / baseline; digits = 3) == 1.020 # hide
@assert round.(comparison.mean; digits = 3) == [1.014, 1.003] # hide
@assert round.(comparison.lower; digits = 3) == [0.372, 0.672] # hide
@assert round.(comparison.upper; digits = 3) == [1.971, 1.399] # hide
comparison
```

With deaths so close to expected, the posterior mean hardly changes. It's now 1.003, with a 95% credible interval of 0.672 to 1.399. The extra precision comes from the prior.

Our wider prior for `k` implies the original prior for `m`. Since `m = 0.04 * k` for everyone here, scaling the mean multiplier by 0.04 should recover our earlier estimate.

```@example posterior
@assert post.lower ≈ 0.04 * multiplier.lower # hide
@assert post.upper ≈ 0.04 * multiplier.upper # hide
@assert post.mean ≈ 0.04 * multiplier.mean # hide
post.mean ≈ 0.04 * multiplier.mean
```

If a death occurs on a row with zero expected deaths, check the rate lookup. No finite multiplier can account for that death.

## Two groups or two batches?

Each group had two deaths. To estimate mortality separately, use `by = :group`. Each group starts with the same fixed prior and updates it using only its own experience.

```@example posterior
groups = gamma_posterior(at_risk; shape = 2, rate = 50, by = :group)
@assert [g.offset for g in groups] == [74, 24] # hide
@assert [g.mean for g in groups] ≈ [4/124, 4/74] # hide
DataFrame(groups)
```

Here are the estimates alongside the crude rates, both per 100 exposure years.

| Group | Deaths | Exposure years | Crude rate per 100 years | Posterior mean per 100 years |
|:---|---:|---:|---:|---:|
| 1 | 2 | 74 | 2.70 | 3.23 |
| 2 | 2 | 24 | 8.33 | 5.41 |

The prior supplies 50 of 124 years in group 1 and 50 of 74 in group 2. That's why the smaller group's estimate moves further toward 4 per 100 years.

If the records simply arrived in two batches from one population, we'd want one estimate. For a common intensity we can add the death counts and time at risk, then apply the prior once.

```@example posterior
batch1 = experience_totals(at_risk[1:75])
batch2 = experience_totals(at_risk[76:100])
totals = batch1 + batch2

@assert only(gamma_posterior(totals; shape=2, rate=50)) == post # hide
@assert study_loglikelihood(0.04, totals) ≈ study_loglikelihood(0.04, at_risk) # hide
DataFrame(gamma_posterior(totals; shape = 2, rate = 50))
```

We get the same posterior as when we used all 100 lives together. The Gamma update requires unweighted `EventIntensity()` observations. Keep individual rows if you need policy characteristics in the likelihood or observe only whether a death occurred in each period. For annual probabilities, use [`study_loglikelihood`](@ref) with `AnnualProbability()` rows.

Models that link groups or fit a mortality curve across ages often have no exact update. In [Partial pooling with Turing](turing.md), we let each group's experience inform the other's estimate and sample from the posterior. See also the [Bayesian Mortality Modeling](https://modernfinancialmodeling.com/bayesian-mortality) chapter of *Modern Financial Modeling*.
