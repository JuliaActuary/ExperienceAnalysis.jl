# Statistical assumptions

## Expected events

Choose the annual input and event convention together. Let `t` be the exposure in years for one row.

| Observation model | Annual input | Expected events | Target event exposure |
|---|---|---|---|
| `AnnualProbability()` | Probability `q` between 0 and 1 | `1 - (1 - q)^t` | Continue through the earlier of interval end and study end. See [Events in a partial policy year](#Events-in-a-partial-policy-year). |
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

## Events in a partial policy year

`AnnualProbability()` ends a target event's exposure at the end of its row and never later than the study end. Industry studies use a different rule. The SOA's [Experience Study Calculations](https://www.soa.org/globalassets/assets/files/research/experience-study-calculations.pdf) (sections 4.3 and 17.6.4) and the SOA's [ILEC 2009–13 data description](https://www.soa.org/globalassets/assets/files/research/exp-study/2009-13-indiv-life-ins-mort-exp-data-description.pdf) (section 4.1, "Balducci Method") continue a death's exposure to the next policy anniversary, even past December 31 or the study end. Expected deaths are then `q * exposure`.

Exposure differs only for an event in a row that ends before the next anniversary. Expected events differ on every row shorter than a year, because the SOA and ILEC rule multiplies `q` by the exposure. In the SOA's section 4.3.1 example, life E turned 65 on October 30, 2009 and died on December 27, 2013, four days before the study ended. The SOA gives its last year of age 365 days of exposure. This package stops at the study end and gives 63 days:

```@example rates
study = Study(Anniversary(Year(1)), AnnualProbability(); study_start=Date(2010),
              study_end=Date(2013, 12, 31))
life_e = exposure(study, Date(2009, 10, 30), Date(2013, 12, 27); event=true)
@assert Dates.value(last(life_e).until - last(life_e).from) == 63 # hide
last(life_e)
```

Each rule gives the right expected events under its own assumption about when events happen within a policy year. This package's rule is exact when the force of decrement is constant within the year. The SOA and ILEC rule is exact under the Balducci assumption, a force that falls during the year. The code below computes A/E exactly for one life, for an annual rate `q` and a policy year cut at its midpoint, under four assumptions about the timing.

```@example rates
# Survival to fraction t of a policy year with annual rate q.
timing = (constant = (q, t) -> (1 - q)^t,
          balducci = (q, t) -> (1 - q) / (1 - (1 - t) * q),
          uniform = (q, t) -> 1 - t * q,
          clustered = (q, t) -> 1 - q * t^(1 / 4))  # over half of a year's events in its first month

# Actual over expected for one life, with the year cut at fraction c. Each pair
# is (this package, SOA and ILEC).
function ae(S, q, c)
    start = 1 - S(q, 1) / S(q, c)            # alive at c, observed to the anniversary
    stop = 1 - S(q, c)                       # alive at the anniversary, observed to c
    both_parts = 1 - (1 - q)^c + S(q, c) * (1 - (1 - q)^(1 - c))
    return (cut_by_study_start=(start / (1 - (1 - q)^(1 - c)), start / (q * (1 - c))),
            cut_by_study_end=(stop / (1 - (1 - q)^c), stop / (q * (c * S(q, c) + 1 - S(q, c)))),
            whole_year_in_two_rows=(q / both_parts, 1.0))
end
@assert all(r -> all(x -> abs(x - 1) < 0.0051, Iterators.flatten(r)), (ae(timing[k], 0.01, 0.5) for k in (:constant, :balducci, :uniform))) # hide
@assert round.(ae(timing.constant, 0.3, 0.5).cut_by_study_start; digits=3) == (1.0, 1.089) # hide
@assert round.(ae(timing.constant, 0.3, 0.5).cut_by_study_end; digits=3) == (1.0, 0.936) # hide
@assert round.(ae(timing.balducci, 0.3, 0.5).cut_by_study_start; digits=3) == (0.918, 1.0) # hide
@assert round.(ae(timing.balducci, 0.3, 0.5).cut_by_study_end; digits=3) == (1.08, 1.0) # hide
@assert round.(ae(timing.uniform, 0.3, 0.5).cut_by_study_start; digits=3) == (1.08, 1.176) # hide
@assert round.(ae(timing.uniform, 0.3, 0.5).cut_by_study_end; digits=3) == (0.918, 0.87) # hide
@assert round.(ae(timing.clustered, 0.3, 0.5).cut_by_study_start; digits=3) == (0.391, 0.426) # hide
@assert round.(ae(timing.clustered, 0.3, 0.5).cut_by_study_end; digits=3) == (1.544, 1.343) # hide
@assert round.(map(S -> first(ae(S, 0.3, 0.5).whole_year_in_two_rows), values(timing)); digits=3) == (1.0, 1.007, 0.993, 1.051) # hide
@assert round.(ae(timing.clustered, 0.01, 0.5).cut_by_study_start; digits=2) == (0.32, 0.32) # hide
ae(timing.uniform, 0.3, 0.5)
```

The table shows A/E at `q = 0.3`, as this package / SOA and ILEC.

| Timing of events within the year | Year cut by the study start | Year cut by the study end | Whole year split into two rows |
|---|---|---|---|
| Constant force | 1.000 / 1.089 | 1.000 / 0.936 | 1.000 / 1.000 |
| Balducci: force falls during the year | 0.918 / 1.000 | 1.080 / 1.000 | 1.007 / 1.000 |
| Uniform deaths: force rises during the year | 1.080 / 1.176 | 0.918 / 0.870 | 0.993 / 1.000 |
| Clustered after the anniversary | 0.391 / 0.426 | 1.544 / 1.343 | 1.051 / 1.000 |

- **Low rates.** At `q = 0.01`, the first three timings give A/E within 0.5% of 1 under both rules. For mortality the choice of rule matters little.
- **Policy-year A/E.** Split only at anniversaries with `Anniversary(Year(1))`. A whole policy year inside the study then has the same expected events under both rules, whatever the timing.
- **Calendar splits.** `Calendar(Year(1))` cuts every policy year at January 1. The SOA and ILEC rule still gives the whole policy year the right expected events. This package's rule does so only when the force is constant.
- **Clustered events.** Lapses at the end of a level premium term are an example. Neither rule is reliable for a partial year, at any rate: with `q = 0.01` the A/E is about 0.32 in a year cut by the study start under both rules. Use `EventIntensity()` with a finer schedule, such as `Anniversary(Month(1))`, and a rate for each part of the year.

This package keeps its rule because it gives an exact likelihood for each row under a constant force. [`study_loglikelihood`](@ref) and the Bayesian tutorials rely on it. It does not reproduce SOA or ILEC exposure for an event in a row that ends before the next anniversary.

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
