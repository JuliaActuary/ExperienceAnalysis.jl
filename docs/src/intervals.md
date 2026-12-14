# Exposure conventions

## Choose the boundaries

Each schedule specifies dates on which a new interval starts. `refine` uses the union of those dates. It gives the coarsest schedule that respects every input boundary. Reordering, regrouping or repeating inputs produces the same intervals.

| Schedule | Boundaries |
|---|---|
| `Anniversary(Year(1))` | Policy anniversaries |
| `Calendar(Quarter(1))` | Calendar quarters |
| `Cutpoints(dates)` | Specific dates, such as a change in rates |
| `refine(Anniversary(Year(1)), Calendar(Year(1)))` | Policy anniversaries and January 1 |

Periods must be positive. Monthly anniversaries from January 31 return to March 31 after February. February 29 maps to February 28 in common years and returns to February 29 in leap years. For a standalone `Cutpoints` schedule, provide a study end to continue an event beyond the final cut.

```@example intervals
using Dates, ExperienceAnalysis
annual = Anniversary(Year(1))
calendar = Calendar(Year(1))
change = Cutpoints([Date(2024, 2, 1)])
schedule = refine(annual, calendar, change)
issue, stop = Date(2023, 7, 1), Date(2024, 2, 10)
study = Study(schedule, EventIntensity())
rows = exposure(study, issue, stop; event=true)
@assert getproperty.(rows, :from) == [issue, Date(2024), Date(2024, 2, 1)]
@assert rows[end].until == Date(2024, 2, 11)
rows
```

Census and study dates are inclusive. Output intervals are half-open. The date test is `r.from <= date < r.until`, so February 1 belongs to exactly one row. The field `policy_year` always describes the beginning of a row. Include annual anniversaries in the schedule when policy year must be constant throughout a row.

## Continuation and partials

`EventIntensity()` counts time through the exit day. `AnnualProbability()` credits the target event through the end of its interval. Both stop at study end. Only an event observed within the study contributes to `actual`. Competing exits stop on the recorded day.

```@example intervals
cutoff = Date(2024, 3, 31)
binary = Study(schedule, AnnualProbability(); study_end=cutoff)
continued = exposure(binary, issue, stop; event=true)
@assert last(continued).until == Date(2024, 4, 1)
@assert last(continued).actual == 1
continued
```

- `left_partials=false` drops an interval truncated by study start. A period starting on a boundary or at issue stays.
- `right_partials=false` drops an interval whose natural end lies after study end for deaths, lapses and survivors alike.
- No overlap, or exclusion of every interval, returns an empty collection.

## What survives a split?

The default counts actual days in each policy year, independent of the schedule. To count days in each calendar year, pass `fraction=exposure_fraction` to `Study`. For a fixed denominator, use `fraction=(a, b) -> Dates.value(b - a) / 365.25`.

For unchanged time at risk, an additive year fraction and a constant intensity, splitting preserves total exposure, expected events and the likelihood. Excluding partial intervals can change which days enter the study. Always compare the windows first.

```@example intervals
coarse = exposure(Study(annual, EventIntensity()), issue, stop; event=true)
@assert experience_totals(rows).exposure ≈ experience_totals(coarse).exposure
@assert study_loglikelihood(0.04, rows) ≈ study_loglikelihood(0.04, coarse)
experience_summary(rows)
```

For a fixed window, conditional survival probabilities multiply. With a 10% conditional probability of death in each half, the full-year probability is `1 - 0.9 * 0.9 = 0.19`. Only survivors enter the second half. The two row expectations sum to 0.20 for someone observed in both halves. A death in the first half earns exposure only through that half. Changing the observation intervals can therefore change A/E and the binary likelihood.

## Combine batches

Use `experience_totals` for disjoint batches of the **same observations**. Add the totals, then compute A/E, credibility or a posterior. Empty batches contribute zero. Addition checks model, weighting status and presence of expectations. Keep the units, study definitions and weight conventions consistent across batches.

```@example intervals
a = experience_totals(rows[1:1])
b = experience_totals(rows[2:end])
@assert only(experience_summary(a + b)).rate ≈ only(experience_summary(rows)).rate
gamma_posterior(a + b; shape=2, rate=50)
```

See the Society of Actuaries' [Experience Study Calculations](https://www.soa.org/globalassets/assets/files/research/experience-study-calculations.pdf).
