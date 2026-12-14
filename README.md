# ExperienceAnalysis.jl

[![CI](https://github.com/JuliaActuary/ExperienceAnalysis.jl/actions/workflows/ci.yml/badge.svg)](https://github.com/JuliaActuary/ExperienceAnalysis.jl/actions/workflows/CI.yml)
[![Coverage](https://codecov.io/gh/JuliaActuary/ExperienceAnalysis.jl/branch/master/graph/badge.svg)](https://codecov.io/gh/JuliaActuary/ExperienceAnalysis.jl)
[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://docs.juliaactuary.org/ExperienceAnalysis/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://docs.juliaactuary.org/ExperienceAnalysis/dev/)

Turn policy records into dated exposure intervals, compare actual events with expected events, and summarize recurring transactions. Inputs can be vectors of named tuples, DataFrames or other Tables.jl sources.

## A mortality study

```julia
using Dates, ExperienceAnalysis

census = [
    (policy_id=1, issue_date=Date(2025), end_date=Date(2025, 3, 31),
     status=:death, face=100_000, q=0.01),
    (policy_id=2, issue_date=Date(2025), end_date=missing,
     status=:active, face=200_000, q=0.02),
]

basis = ExperienceAnalysis.Anniversary(Year(1))
rows = exposure_table(basis, census; event=r -> r.status == :death,
                      expected=:q, study_end=Date(2025, 12, 31))

counts = only(experience_summary(rows))
amounts = only(experience_summary(rows; weight=:face))
@assert counts.events == 1 && counts.expected ≈ 0.03
@assert amounts.actual == 100_000 && amounts.expected ≈ 5_000
```

The target death receives the full policy year. To use time through the death date, choose `rate_basis=:intensity` and supply an annual intensity. For dates alone, the existing `exposure(basis, issue, termination, continued_exposure)` call still returns the same three fields.

| Task | Call |
|---|---|
| Group by policy year | `experience_summary(rows; by=:policy_timestep)` |
| Add Poisson intervals and credibility | `experience_summary(rows; confidence=0.95, credibility=LimitedFluctuation())` |
| Estimate a Bayesian intensity | `gamma_posterior(intensity_rows; shape=2, rate=50)` |
| Fit a custom model | `study_loglikelihood(r -> q[r.group], rows)` |
| Convert inclusive dates to years | `exposure_fraction(Date(2025), Date(2025, 3, 31))` |
| Analyze withdrawals | `transaction_summary(at_risk_rows, withdrawals)` |

See the [study guide](docs/src/index.md), [exposure conventions](docs/src/intervals.md) and [statistical assumptions](docs/src/statistics.md). The [simulation test](test/experience_machine.jl) compares observed and expected events over a leap cycle.

The [Bayesian guide](docs/src/bayesian.md) covers annual intensities, A/E multipliers, and partial pooling. The [Turing example](examples/turing/study.jl) has its own environment. Ordinary studies and conjugate updates do not load a sampler.
