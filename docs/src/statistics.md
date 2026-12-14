# Statistical assumptions

## Expected events

Choose the annual input and event convention together. For a row with exposure in years equal to `t`, the two methods are:

| `rate_basis` | Annual input | Expected events | Target event exposure |
|---|---|---|---|
| `:probability` (default) | Probability `q` between 0 and 1 | `1 - (1 - q)^t` | Continue through the earlier of interval end and study end |
| `:intensity` | Nonnegative intensity `m` | `m * t` | Through the event day |

The probability conversion uses a constant force within each row. Under either method, split wherever the assumption changes. Competing exits stop on their recorded dates. The observed `rate` is events divided by exposure years. With partial intervals it need not equal a fitted annual probability.

```@example rates
using Dates, ExperienceAnalysis
census = [(issue_date=Date(2025), end_date=Date(2025, 3, 31), event=true)]
b = ExperienceAnalysis.Anniversary(Year(1))
central = exposure_table(b, census; rate_basis=:intensity, expected=0.04)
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
