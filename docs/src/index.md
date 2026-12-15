# ExperienceAnalysis.jl

ExperienceAnalysis.jl turns policy records into exposure intervals. Use the intervals to compare actual and expected events (A/E), estimate rates, measure uncertainty or analyze recurring transactions such as withdrawals.

## Start here

| If you want to… | Follow this guide |
|---|---|
| Calculate a mortality A/E and check every row | [Basic tutorial](basic.md) |
| Estimate an intensity and an A/E multiplier with credible intervals | [Bayesian tutorial](bayesian.md) |
| Choose how deaths fall within a year and use a mortality table | [Choose how deaths fall within a year](within_year.md) |
| Share information across groups and summarize posterior draws | [Partial pooling with Turing](turing.md) |
| Fit mortality and lapse hazards from issue and project a new policy | [Model each policy from issue](inception.md) |
| Update code written for 2.x | [Migration guide](migration.md) |

## Set up Julia

The examples use ExperienceAnalysis 3 and Julia 1.10 or later. From a checkout of this version, start Julia in the repository root and run the following commands. A temporary environment keeps the tutorial separate from your other projects.

```julia
using Pkg
Pkg.activate(; temp=true)
Pkg.develop(path=pwd())
using Dates, ExperienceAnalysis
pkgversion(ExperienceAnalysis)
```

For a registered 3.x release, use `Pkg.add(name="ExperienceAnalysis", version="3")` in your project instead of developing the checkout. Check that `pkgversion(ExperienceAnalysis)` reports 3.x. The basic and Bayesian tutorials require only the package and Julia's standard library. The optional [Turing tutorial](turing.md) and [model from issue](inception.md) share their own project.

## How a study works

A study has three steps:

1. Define the study with `Study`. It sets where intervals split, what you observe and which dates you observe.
2. Split each policy into exposure rows. `exposure` takes one policy. `exposure_table` takes a census table.
3. Add up the rows with `experience_summary`, or use them in a likelihood.

```@example overview
using Dates, ExperienceAnalysis
census = [(issue_date=Date(2022, 7, 1), end_date=Date(2024, 3, 15), status=:death),
          (issue_date=Date(2023, 1, 1), end_date=missing, status=:active)]
study = Study(Anniversary(Year(1)), AnnualProbability();
              study_start=Date(2023, 1, 1), study_end=Date(2024, 12, 31))
rows = exposure_table(study, census; event=r -> r.status == :death)
@assert getproperty.(rows, :from) == [Date(2023), Date(2023, 7, 1), Date(2023), Date(2024)] # hide
@assert getproperty.(rows, :until) == [Date(2023, 7, 1), Date(2024, 7, 1), Date(2024), Date(2025)] # hide
@assert getproperty.(rows, :policy_year) == [1, 2, 1, 2] # hide
@assert getproperty.(rows, :actual) == [0, 1, 0, 0] # hide
experience_summary(rows)
```

The study produces four rows:

| Policy | `from` | `until` | `policy_year` | `exposure` | `actual` |
|---|---|---|---|---:|---:|
| 1 | 2023-01-01 | 2023-07-01 | 1 | 0.496 | 0 |
| 1 | 2023-07-01 | 2024-07-01 | 2 | 1.0 | 1 |
| 2 | 2023-01-01 | 2024-01-01 | 1 | 1.0 | 0 |
| 2 | 2024-01-01 | 2025-01-01 | 2 | 1.0 | 0 |

Policy 1 was issued before the study, so its first row starts on the study start date. It died on March 15, 2024. Under `AnnualProbability()`, the death year counts as a full year of exposure. Policy 2 is still in force, so its last row ends at the study end.

### Study

`Study(schedule, model; ...)` holds every choice that defines the study.

| Argument | Meaning | Default |
|---|---|---|
| `schedule` | Dates where a new interval starts. See [Schedules](#Schedules). | Required |
| `model` | `AnnualProbability()`, `IntervalProbability()` or `EventIntensity()`. See [Choose what you observe](#Choose-what-you-observe). | Required |
| `study_start`, `study_end` | First and last observed day. Both days are included. | No limit |
| `left_partials`, `right_partials` | Keep intervals that the study start or end cuts short | `true` |
| `daycount` | How to count the days in a row as years. See [Count days as years](intervals.md#Count-days-as-years). | `ActualActualPolicy()`: actual days in each policy year |

A policy issued before `study_start` enters the study on that date. Its `policy_year` still counts from issue. Time before the study start is not exposure, because only policies that survived to that date are in the data. Policies that are still in force need a finite `study_end`.

### Schedules

A schedule gives the dates where a new interval starts.

| Schedule | New interval starts on | Use it when |
|---|---|---|
| `Anniversary(Year(1))` | Each policy anniversary | Rates depend on policy year |
| `Calendar(Year(1))` | Each January 1 | Rates or reports depend on calendar year |
| `Cutpoints(dates)` | The dates you give | A rate or rule changes on a known date |
| `Split(a, b, ...)` | Every date from each schedule given | More than one of these applies |

Other periods also work, such as `Anniversary(Month(1))` or `Calendar(Quarter(1))`. This policy was issued on July 1, 2023 and ended on September 30, 2024. Each schedule gives different start dates:

```@example overview
issue, stop = Date(2023, 7, 1), Date(2024, 9, 30)
starts(schedule) = getproperty.(exposure(Study(schedule, EventIntensity()), issue, stop), :from)
@assert starts(Split(Anniversary(Year(1)), Calendar(Year(1)))) == [issue, Date(2024), Date(2024, 7, 1)] # hide
(anniversary=starts(Anniversary(Year(1))),
 calendar=starts(Calendar(Year(1))),
 both=starts(Split(Anniversary(Year(1)), Calendar(Year(1)))))
```

[Exposure conventions](intervals.md) gives the details for each schedule, the study dates and intervals cut short.

### Exposure rows

Each row is one interval of one policy. `exposure` returns these fields:

| Field | Meaning |
|---|---|
| `from`, `until` | Start and end of the interval. `from` is in the interval and `until` is not. |
| `policy_year` | Policy year on the `from` date, counted from 1 |
| `exposure` | Time at risk, in years |
| `actual` | 1 if the target event happened in the interval, otherwise 0 |
| `model` | The observation model |

`exposure_table` also keeps every census column on each row. With `expected`, it adds the expected number of events for the row.

### Choose what you observe

Suppose a policy starts on January 1 and the insured dies on March 31. You can record the death as a binary outcome in a policy year or use the time until death. That choice affects the denominator and the likelihood.

```@example overview
using Dates, ExperienceAnalysis
schedule = Anniversary(Year(1))
issue, death = Date(2025), Date(2025, 3, 31)
function observed(model)
    study = Study(schedule, model; study_end=Date(2025, 12, 31))
    only(exposure(study, issue, death; event=true))
end
binary = observed(AnnualProbability())
timed = observed(EventIntensity())
@assert binary.actual == timed.actual == 1 # hide
@assert binary.exposure == 1 && timed.exposure ≈ 90/365 # hide
(binary_years=binary.exposure, days_at_risk=Dates.value(timed.until - timed.from))
```

| Question | Model | Input for `expected` | Exposure for this death |
|---|---|---|---|
| Did death occur during the interval? | `AnnualProbability()` | Annual probability `q` | One year |
| The same, with your own assumption about when deaths occur in the year | `IntervalProbability()` | Probability `p` for the row | One year |
| How long was the policy at risk? | `EventIntensity()` | Intensity `m` per year | 90 days |

All three stop at study end. A competing exit, such as a lapse in a mortality study, stops on its recorded day. Use `EventIntensity()` for transactions so that withdrawals after an exit cannot match continued exposure.

## Find details

- [Exposure conventions](intervals.md) covers calendar and anniversary schedules, custom cut dates, partial intervals and combining batches.
- [Statistical assumptions](statistics.md) covers the expected-event formulas, count intervals and credibility.
- The [API reference](api.md) lists signatures, keywords and return values.
