# Statistical assumptions

## Expected events

Choose the annual input and event convention together. Let `t` be the exposure in years for one row.

| Observation model | Annual input | Expected events | Target event exposure |
|---|---|---|---|
| `AnnualProbability()` | Probability `q` between 0 and 1 | `1 - (1 - q)^t` | Continue through the earlier of interval end and study end |
| `EventIntensity()` | Nonnegative intensity `m` | `m * t` | Through the event day |

The probability conversion uses a constant force within each row. Under either method, split wherever the assumption changes. Competing exits stop on their recorded dates. The observed `rate` is events divided by exposure years. With partial intervals it need not equal a fitted annual probability.

When lapses compete with deaths, `AnnualProbability()` gives an approximate expected count and binary likelihood. A death receives the rest of the observation window even if the policy might otherwise have lapsed before the window closed. When exit dates are available, use `EventIntensity()` to model the death intensity over actual time at risk. If lapse and mortality depend on shared risk factors, account for them in the model.

```@example rates
using Dates, ExperienceAnalysis
census = [(issue_date=Date(2025), end_date=Date(2025, 3, 31), event=true)]
b = Anniversary(Year(1))
central = exposure_table(Study(b, EventIntensity()), census; expected=0.04)
@assert only(central).expected ≈ 0.04 * 90 / 365
only(experience_summary(central))
```

## Confidence intervals

For an unweighted count study, `confidence=0.95` uses equal-tailed [Garwood limits](https://www.math.mcmaster.ca/peter/s743/poissonalpha.html) on a Poisson mean. The count bounds are divided by exposure and expected events to obtain rate and A/E bounds. Zero events give a lower limit of zero and a positive upper limit. This treats denominators as fixed and omits uncertainty in the expected basis. Check the Poisson assumption, particularly for frequent events or correlated lives. Amount-weighted studies cannot use count intervals.

## Credibility

The adjusted rate is `Z * observed_rate + (1 - Z) * expected_rate`, with expected rate equal to total expected divided by exposure. Without expected events the weight is available and the adjusted rate is missing.

- `LimitedFluctuation()` uses the square root of observed count divided by the full-credibility threshold, capped at one. A two-sided 90% normal level and 5% relative tolerance imply a threshold of about 1,082 events. Use this approximation only for unweighted Poisson counts. See the SOA's [Credibility Methods Applied to Life, Health, and Pensions](https://www.soa.org/globalassets/assets/files/resources/tables-calcs-tools/credibility-methods-life-health-pensions.pdf).
- `BuhlmannStraub(k)` uses `Z = w / (w + k)` with exposure `w`. Supply the ratio of expected process variance to variance of hypothetical means in the same units as exposure. Estimate it separately for the relevant population and weighting convention. See the [actuar credibility models](https://mirror.uned.ac.cr/cran/web/packages/actuar/refman/actuar.html).

```@example rates
rows = [(exposure=100.0, actual=3, expected=5.0)]
result = only(experience_summary(rows; confidence=0.95, credibility=BuhlmannStraub(100)))
@assert result.credibility == 0.5 && result.adjusted_rate ≈ 0.04
result
```

Here the observed rate is 0.03 and the baseline rate is 0.05. At 50% credibility the adjusted rate is 0.04. For a different approach to blending data with prior information, see the [Bayesian tutorial](bayesian.md).

## Confidence or credible intervals?

The Poisson confidence interval above describes a procedure with a specified long-run coverage under repeated samples. A Bayesian credible interval assigns posterior probability to a range of parameter values conditional on the data, prior and model. For uncertainty about a future count, simulate new outcomes as in the [Turing tutorial](turing.md).
