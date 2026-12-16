# ExperienceAnalysis.jl

[![CI](https://github.com/JuliaActuary/ExperienceAnalysis.jl/actions/workflows/ci.yml/badge.svg)](https://github.com/JuliaActuary/ExperienceAnalysis.jl/actions/workflows/ci.yml)
[![Coverage](https://codecov.io/gh/JuliaActuary/ExperienceAnalysis.jl/branch/master/graph/badge.svg)](https://codecov.io/gh/JuliaActuary/ExperienceAnalysis.jl)
[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://docs.juliaactuary.org/ExperienceAnalysis/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://docs.juliaactuary.org/ExperienceAnalysis/dev/)

ExperienceAnalysis.jl calculates exposure from policy records. You can use it to compare actual and expected deaths or lapses by count or by amount, estimate rates and study recurring transactions such as withdrawals.

## Quickstart

To follow along, use Julia 1.10 or later and install DataFrames and ExperienceAnalysis at the Julia prompt.

```julia
using Pkg
Pkg.add(["DataFrames", "ExperienceAnalysis"])
```

Check the installation output for version 3 of ExperienceAnalysis. If you're updating a study written for 2.x, see the [migration guide](docs/src/migration.md).

We'll compare actual and expected deaths in 2025 for three policies on older lives. Each policy has a face amount (`face`) and an assumed annual probability of death (`q`). Policy 3 is still in force, so its end date is `missing`.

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

Our study covers a calendar year, but we want to report the results by policy year. So we'll split the experience at each anniversary. With `AnnualProbability()`, the package converts each annual `q` to a probability for the part of the policy year we observe.

```julia
study = Study(
    Anniversary(Year(1)),
    AnnualProbability();
    study_start = Date(2025, 1, 1),
    study_end = Date(2025, 12, 31),
)
```

Only the first policy ended in death. The function `is_death` tells `exposure_table` which exit to count, and `expected = :q` tells it where to find the assumptions.

```julia
is_death(policy) = policy.status == :death
rows = exposure_table(study, census; event = is_death, expected = :q)

DataFrame(experience_summary(rows))
```

| `events` | `exposure` | `actual` | `expected` | `rate` | `ae` |
|---:|---:|---:|---:|---:|---:|
| 1 | 2.748 | 1.0 | 0.402 | 0.364 | 2.486 |

We had one death and expected 0.402, for an actual-to-expected ratio (A/E) of 2.49. To check the calculation, enter `DataFrame(rows)` at the Julia prompt. Here are the relevant columns, rounded for display.

| Policy | `from` | `until` | `policy_year` | `exposure` | `actual` | `expected` |
|---|---|---|---:|---:|---:|---:|
| 1 | 2025-01-01 | 2026-01-01 | 2 | 1.000 | 1 | 0.100 |
| 2 | 2025-01-01 | 2025-10-01 | 1 | 0.748 | 0 | 0.091 |
| 3 | 2025-01-01 | 2025-07-01 | 2 | 0.496 | 0 | 0.105 |
| 3 | 2025-07-01 | 2026-01-01 | 3 | 0.504 | 0 | 0.106 |

We get four rows for three policies because policy 3 has an anniversary on July 1. That day belongs to policy year 3. Each row includes `from` and ends the day before `until`.

Why do the last two entries in `expected` add up to more than the annual `q` of 0.20? The 0.106 is the probability of death in the second period *given survival to July 1*. We include it because the policy was still in force on that date. See [What survives a split?](docs/src/intervals.md#what-survives-a-split) for the arithmetic.

Policy 1 gets a full year of exposure because we're counting deaths during 2025. For policy 2, observation ended at the September lapse after 0.748 years. To count time through the day of death, use `EventIntensity()` with annual intensities. The [overview](docs/src/index.md#choose-what-you-observe) compares the two calculations.

## Working with the results

These calls use the `rows` we just calculated.

| Calculation | Julia |
|:---|:---|
| A/E by face amount | `experience_summary(rows; weight = :face)` |
| A/E for each policy year | `experience_summary(rows; by = :policy_year)` |
| Confidence limits and limited fluctuation credibility by count | `experience_summary(rows; confidence = 0.95, credibility = LimitedFluctuation())` |
| Log likelihood if each annual probability were 1.2 times as high | `study_loglikelihood(r -> 1.2 * r.q, rows)` |

The [basic mortality study](docs/src/basic.md) works through the arithmetic and shows how to match withdrawals to the time each policy was in force. You can use a DataFrame, a vector of named tuples or any other Tables.jl source for your census.

## Documentation

- See the [overview](docs/src/index.md) for help choosing a schedule and an observation model, and [exposure conventions](docs/src/intervals.md) for partial years, day counts and combining batches.
- [Choose how deaths fall within a year](docs/src/within_year.md) compares uniform deaths, constant force and Balducci using MortalityTables.jl. See [statistical assumptions](docs/src/statistics.md) for the formulas behind expected deaths, confidence limits and credibility.
- The [Bayesian mortality study](docs/src/bayesian.md) estimates an intensity and an A/E multiplier. [Partial pooling with Turing](docs/src/turing.md) extends the example to two groups. [Model each policy from issue](docs/src/inception.md) fits mortality and lapse rates together and projects a new policy.

See the [API reference](docs/src/api.md) for individual functions. [Design and internals](docs/src/design.md) explains how the package works, and the [simulation test](test/experience_machine.jl) compares actual and expected events over a leap cycle.
