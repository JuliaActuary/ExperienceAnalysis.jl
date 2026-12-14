# ExperienceAnalysis.jl

Start with one row per policy spell. Keep each interval for audit, then group the same rows by age, policy year or any combination of characteristics. All examples use named tuples. DataFrames and other Tables.jl sources work with the same functions.

## Study mortality

The first policy ends in death. The second lapses and the third remains in force. Only death is the target event. The rates here are illustrative.

```@example study
using Dates, ExperienceAnalysis

census = [
    (policy_id=1, issue_date=Date(2025), end_date=Date(2025, 3, 31),
     status=:death, issue_age=55, face=100_000, q=0.01),
    (policy_id=2, issue_date=Date(2025), end_date=Date(2025, 6, 30),
     status=:lapse, issue_age=55, face=150_000, q=0.01),
    (policy_id=3, issue_date=Date(2024), end_date=missing,
     status=:active, issue_age=60, face=200_000, q=0.02),
]
basis = Anniversary(Year(1))
window = (study_start=Date(2025), study_end=Date(2025, 12, 31))
study = Study(basis, AnnualProbability(); window...)
rows = exposure_table(study, census; event=r -> r.status == :death, expected=:q)
[(id=r.policy_id, years=r.exposure, actual=r.actual, expected=r.expected) for r in rows]
```

The death receives a full year. The lapse contributes 181 days. The active policy enters this study in its second policy year. The source end date stays on the row even when the credited exposure ends later. Use `issue=:issued` and `termination=:exit` to map differently named census columns. Supply a study end for open policies.

```@example study
@assert rows[1].actual == 1 && rows[1].exposure == 1
@assert rows[2].exposure ≈ 181 / 365
@assert rows[3].policy_year == 2
counts = only(experience_summary(rows))
amounts = only(experience_summary(rows; weight=:face))
@assert amounts.actual == 100_000
(counts=counts, amounts=amounts)
```

The portfolio A/E divides total actual by total expected. With face weights, both use benefit amounts. The unweighted event count stays available in `events`. A missing A/E means the denominator was zero or no expected basis was supplied.

## Group and reconcile

```@example study
groups = experience_summary(rows; by=(:issue_age, :policy_year))
@assert sum(g -> g.expected, groups) ≈ counts.expected
@assert sum(g -> g.events, groups) == counts.events
experience_summary(rows; by=r -> (attained_age=r.issue_age + r.policy_year - 1,))
```

The age calculation above assumes annual anniversaries and the issue-age convention in the census. A rate function can look up a select row by issue age and duration. Return an annual input on the chosen basis. For example, this small assumption table distinguishes the first and second year.

```@example study
rates = Dict((55, 1) => 0.012, (60, 2) => 0.018)
revised = exposure_table(study, census; event=r -> r.status == :death,
                         expected=r -> rates[(r.issue_age, r.policy_year)])
only(experience_summary(revised; confidence=0.95, credibility=LimitedFluctuation()))
```

See [statistical assumptions](statistics.md) before interpreting rates, confidence intervals or credibility weights.
For posterior estimates and partial pooling across groups, see [Bayesian studies](bayesian.md).

## Study withdrawals

For recurring transactions, keep the actual time at risk. Use `EventIntensity()` with `event=nothing` when no exit counts as an event. Each dated transaction must match exactly one interval for its policy. Grouping includes periods with no activity.

```@example study
at_risk = exposure_table(Study(basis, EventIntensity(); window...), census; event=nothing)
withdrawals = [
    (policy_id=2, date=Date(2025, 1, 2), amount=200.0),
    (policy_id=2, date=Date(2025, 6, 30), amount=300.0),
]
activity = only(transaction_summary(at_risk, withdrawals))
@assert activity.amount == 500 && activity.utilization == 1/3
activity
```

Frequency is transactions per exposure year. Utilization is the share of intervals with at least one transaction. It depends on the interval length. Overlapping intervals for one policy are rejected. To discard transactions outside the exposure rows explicitly, use `unmatched=:ignore`.
