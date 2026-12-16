# ExperienceAnalysis.jl

[![CI](https://github.com/JuliaActuary/ExperienceAnalysis.jl/actions/workflows/ci.yml/badge.svg)](https://github.com/JuliaActuary/ExperienceAnalysis.jl/actions/workflows/ci.yml)
[![Coverage](https://codecov.io/gh/JuliaActuary/ExperienceAnalysis.jl/branch/master/graph/badge.svg)](https://codecov.io/gh/JuliaActuary/ExperienceAnalysis.jl)
[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://docs.juliaactuary.org/ExperienceAnalysis/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://docs.juliaactuary.org/ExperienceAnalysis/dev/)

Turn policy records into dated exposure intervals, compare actual events with expected events, and summarize recurring transactions. Inputs can be vectors of named tuples, DataFrames or other Tables.jl sources.

## Tutorials

Start with the [Julia setup guide](docs/src/index.md). The tutorials use small datasets and include checks you can run as you go.

1. [Basic mortality study](docs/src/basic.md) walks through a death, a lapse and an open policy. Reconcile A/E by count and amount, group by duration and match withdrawals.
2. [Bayesian mortality study](docs/src/bayesian.md) estimates an intensity, predicts a one-year probability and fits a multiplier on expected claims without a sampler.
3. [Choose how deaths fall within a year](docs/src/within_year.md) uses a mortality table and compares uniform deaths, a constant force and Balducci.
4. [Partial pooling with Turing](docs/src/turing.md) compares a sampled estimate with the exact posterior and estimates annual probabilities for two groups.
5. [Model each policy from issue](docs/src/inception.md) fits mortality and lapse hazards by attained age and policy year in one Bayesian model, then projects a new policy with credible intervals.

## A mortality study

```julia
using Dates, ExperienceAnalysis

census = [
    (policy_id=1, issue_date=Date(2025), end_date=Date(2025, 3, 31),
     status=:death, face=100_000, q=0.01),
    (policy_id=2, issue_date=Date(2025), end_date=missing,
     status=:active, face=200_000, q=0.02),
]

basis = Anniversary(Year(1))
study = Study(basis, AnnualProbability(); study_end=Date(2025, 12, 31))
rows = exposure_table(study, census; event=r -> r.status == :death, expected=:q)

counts = only(experience_summary(rows))
amounts = only(experience_summary(rows; weight=:face))
@assert counts.events == 1 && counts.expected ≈ 0.03
@assert amounts.actual == 100_000 && amounts.expected ≈ 5_000
```

The target death receives the full policy year here. For time through the death date, use `EventIntensity()` and supply an annual intensity. To choose how deaths fall within a year, supply each row's probability with `IntervalProbability()`. Every model stops at study end. For a single policy, use `exposure(study, issue, end_date; event=true)`.

Version 3 requires Julia 1.10 or later. See the [migration guide](docs/src/migration.md) for the new study argument and exclusive interval endpoints.

| Task | Call |
|---|---|
| Group by policy year | `experience_summary(rows; by=:policy_year)` |
| Add Poisson intervals and credibility | `experience_summary(rows; confidence=0.95, credibility=LimitedFluctuation())` |
| Estimate a Bayesian intensity | `gamma_posterior(intensity_rows; shape=2, rate=50)` |
| Use uniform deaths within a year | `Study(basis, IntervalProbability())` with [MortalityTables.jl](docs/src/within_year.md) |
| Fit a custom model | `study_loglikelihood(r -> q[r.group], rows)` |
| Split on anniversaries and January 1 | `Split(basis, Calendar(Year(1)))` |
| Pool batches | `experience_totals(batch1) + experience_totals(batch2)` |
| Count exposure in 365-day years | `Study(basis, model; daycount=Actual365Fixed())` |
| Analyze withdrawals | `transaction_summary(at_risk_rows, withdrawals)` |

See [exposure conventions](docs/src/intervals.md) and [statistical assumptions](docs/src/statistics.md) for details. The [simulation test](test/experience_machine.jl) compares observed and expected events over a leap cycle. The optional [Turing example](examples/turing/study.jl) has its own environment.
