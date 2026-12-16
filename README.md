# ExperienceAnalysis.jl

[![CI](https://github.com/JuliaActuary/ExperienceAnalysis.jl/actions/workflows/ci.yml/badge.svg)](https://github.com/JuliaActuary/ExperienceAnalysis.jl/actions/workflows/ci.yml)
[![Coverage](https://codecov.io/gh/JuliaActuary/ExperienceAnalysis.jl/branch/master/graph/badge.svg)](https://codecov.io/gh/JuliaActuary/ExperienceAnalysis.jl)
[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://docs.juliaactuary.org/ExperienceAnalysis/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://docs.juliaactuary.org/ExperienceAnalysis/dev/)

Turn policy records into exposure rows, then compare the events that happened with the events you expected (A/E). The same rows work for credibility, Bayesian models and recurring transactions such as withdrawals. The input can be a vector of named tuples, a DataFrame or any other Tables.jl source.

## Quickstart

Install the package. Version 3 needs Julia 1.10 or later.

```julia
using Pkg
Pkg.add(["DataFrames", "ExperienceAnalysis"])
```

This study counts deaths in 2025 for three policies on older lives. Start with one row per policy:

```julia
using Dates, DataFrames, ExperienceAnalysis

census = DataFrame(
    policy_id = [1, 2, 3],
    issue_date = [Date(2024, 1, 1), Date(2025, 1, 1), Date(2023, 7, 1)],
    end_date = [Date(2025, 3, 31), Date(2025, 9, 30), missing],
    status = [:death, :lapse, :active],
    face = [100_000, 250_000, 200_000],
    q = [0.10, 0.12, 0.20],  # annual probability of death you expect
)
```

Define the study. It starts a new row on each policy anniversary and observes calendar year 2025:

```julia
study = Study(
    Anniversary(Year(1)),
    AnnualProbability();
    study_start = Date(2025, 1, 1),
    study_end = Date(2025, 12, 31),
)
```

Split each policy into exposure rows, then compare actual with expected deaths:

```julia
is_death(policy) = policy.status == :death
rows = exposure_table(study, census; event = is_death, expected = :q)

DataFrame(experience_summary(rows))
```

| `events` | `exposure` | `actual` | `expected` | `rate` | `ae` |
|---:|---:|---:|---:|---:|---:|
| 1 | 2.748 | 1.0 | 0.402 | 0.364 | 2.486 |

One death against 0.402 expected gives an A/E of 2.49. `DataFrame(rows)` shows the rows behind it. There are four rows, because policy 3 has an anniversary during the study:

| Policy | `from` | `until` | `policy_year` | `exposure` | `actual` | `expected` |
|---|---|---|---:|---:|---:|---:|
| 1 | 2025-01-01 | 2026-01-01 | 2 | 1.000 | 1 | 0.100 |
| 2 | 2025-01-01 | 2025-10-01 | 1 | 0.748 | 0 | 0.091 |
| 3 | 2025-01-01 | 2025-07-01 | 2 | 0.496 | 0 | 0.105 |
| 3 | 2025-07-01 | 2026-01-01 | 3 | 0.504 | 0 | 0.106 |

Each row starts on `from` and ends the day before `until`. The death counts as a full year of exposure, because `AnnualProbability()` asks whether a death happened in the row. To count time only up to the death, use `EventIntensity()` with an annual intensity. [Choose what you observe](docs/src/index.md#choose-what-you-observe) explains the choice.

## Common tasks

`rows` and `study` are from the quickstart. `batch1`, `batch2`, `at_risk_rows` and `withdrawals` stand for your own data.

| Task | Call |
|---|---|
| Measure A/E by amount | `experience_summary(rows; weight = :face)` |
| Group by policy year | `experience_summary(rows; by = :policy_year)` |
| Add confidence limits and credibility | `experience_summary(rows; confidence = 0.95, credibility = LimitedFluctuation())` |
| Split on policy anniversaries and January 1 | `Split(Anniversary(Year(1)), Calendar(Year(1)))` as the schedule |
| Count time up to the death | `EventIntensity()` as the model, with annual intensities in `expected` |
| Choose how deaths fall within a year | `IntervalProbability()` as the model, [with MortalityTables.jl](docs/src/within_year.md) |
| Count exposure in 365-day years | `Study(schedule, model; daycount = Actual365Fixed())` |
| Build the rows for one policy | `exposure(study, Date(2024, 1, 1), Date(2025, 3, 31); event = true)` |
| Evaluate a likelihood for your own model | `study_loglikelihood(r -> 1.2 * r.q, rows)` |
| Update a Gamma prior | `gamma_posterior(rows; shape = 2, rate = 50)`, with rows from `EventIntensity()` |
| Combine batches | `experience_totals(batch1) + experience_totals(batch2)` |
| Analyze withdrawals | `transaction_summary(at_risk_rows, withdrawals)` |

## Tutorials

The tutorials use small datasets that you can check by hand. The [overview](docs/src/index.md) explains the parts of a study.

1. [Basic mortality study](docs/src/basic.md) walks through a death, a lapse and an open policy. Reconcile A/E by count and amount, group by duration and match withdrawals.
2. [Bayesian mortality study](docs/src/bayesian.md) estimates an intensity, predicts a one-year probability and fits a multiplier on expected claims without a sampler.
3. [Choose how deaths fall within a year](docs/src/within_year.md) uses a mortality table and compares uniform deaths, a constant force and Balducci.
4. [Partial pooling with Turing](docs/src/turing.md) compares a sampled estimate with the exact posterior and estimates annual probabilities for two groups.
5. [Model each policy from issue](docs/src/inception.md) fits mortality and lapse hazards by attained age and policy year in one Bayesian model, then projects a new policy with credible intervals.

## More details

- [Exposure conventions](docs/src/intervals.md): schedules, study dates, partial years and day counts.
- [Statistical assumptions](docs/src/statistics.md): expected events, confidence limits and credibility.
- [Migration guide](docs/src/migration.md): how to update code written for 2.x.
- [Design and internals](docs/src/design.md): why the package is built this way and how to extend it.
- [Simulation test](test/experience_machine.jl): compares actual with expected events over a leap cycle.
