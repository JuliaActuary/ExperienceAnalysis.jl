# API reference

Start with the [basic tutorial](basic.md) for a complete study. The functions below follow the order in which you would use them.

## Study design

Choose the observation model before building exposure. See [statistical assumptions](statistics.md) for the units expected by each model.

```@docs
Study
AnnualProbability
IntervalProbability
EventIntensity
```

## Schedules and time

See [exposure conventions](intervals.md) for combined schedules, leap years and partial intervals.

```@docs
Anniversary
Calendar
Cutpoints
Split
policy_step
ActualActualPolicy
```

ExperienceAnalysis also exports `yearfrac`, `DayCount` and the day count conventions of [DayCounts.jl](https://juliafinance.github.io/DayCounts.jl/dev/): `Actual365Fixed`, `Actual360`, `ActualActualISDA`, `ActualActualICMA`, `Thirty360`, `ThirtyE360` and `ThirtyE360ISDA`.

## Policy and census exposure

```@docs
exposure
exposure_table
```

## Aggregation and credibility

```@docs
experience_totals
experience_summary
LimitedFluctuation
BuhlmannStraub
credibility
```

## Bayesian inference

Use the [Bayesian tutorial](bayesian.md) for exact updates and [Partial pooling with Turing](turing.md) for custom models.

```@docs
gamma_posterior
study_loglikelihood
```

## Transactions

```@docs
transaction_summary
```
