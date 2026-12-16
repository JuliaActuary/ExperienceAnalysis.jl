# API reference

For a complete example, see the [basic mortality study](basic.md).

## Study design

The model determines [how much exposure to count and what rate to supply](statistics.md#Expected-events).

```@docs
Study
AnnualProbability
IntervalProbability
EventIntensity
```

## Schedules and time

See [exposure conventions](intervals.md) for partial periods, leap years and combined schedules.

```@docs
Anniversary
Calendar
Cutpoints
Split
policy_step
ActualActualPolicy
```

ExperienceAnalysis re-exports `yearfrac` and `DayCount` from [DayCounts.jl](https://juliafinance.github.io/DayCounts.jl/dev/), along with `Actual365Fixed`, `Actual360`, `ActualActualISDA`, `ActualActualICMA`, `Thirty360`, `ThirtyE360` and `ThirtyE360ISDA`.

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

The [Bayesian tutorial](bayesian.md) shows an exact Gamma update. [Partial pooling with Turing](turing.md) uses the likelihood in a custom model.

```@docs
gamma_posterior
study_loglikelihood
```

## Transactions

```@docs
transaction_summary
```
