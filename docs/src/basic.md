# Basic tutorial — a mortality study

**How many deaths did we observe compared with the number our assumptions predicted?** Work through a three-policy census for 2024. Calculate A/E by count and by benefit amount, then reconcile the results by policy year. The last section shows how to reuse the census for withdrawals.

After [setting up Julia](index.md), run the blocks in order. The numbers are deliberately small so you can check the calculations by hand.

## 1. Describe the policies

Use one row per continuous period of coverage. The first policy ends in death, the second lapses and the third is still active. `face` is the benefit amount and `q` is an annual death probability expressed as a decimal.

```@example basic
using Dates, ExperienceAnalysis

census = [
    (policy_id=1, issue_date=Date(2024), end_date=Date(2024, 3, 31),
     status=:death, issue_age=55, face=100_000, q=0.0396),
    (policy_id=2, issue_date=Date(2024), end_date=Date(2024, 7, 1),
     status=:lapse, issue_age=55, face=150_000, q=0.0396),
    (policy_id=3, issue_date=Date(2023), end_date=missing,
     status=:active, issue_age=60, face=200_000, q=0.04),
]
nothing # hide
```

Use `Date` values for issue and the **last observed day**. Use `missing` for a spell still open at the end of the study. You can supply a DataFrame or another Tables.jl source directly. If your dates are named `issued` and `exit`, use `issue=:issued, termination=:exit` in the next call.

## 2. Define the study and inspect the rows

We have annual probabilities, so use `AnnualProbability()`. Split at policy anniversaries and restrict observation to calendar year 2024. The predicate identifies death as the target event. A lapse ends coverage without counting as a death.

```@example basic
schedule = Anniversary(Year(1))
window = (study_start=Date(2024), study_end=Date(2024, 12, 31))
study = Study(schedule, AnnualProbability(); window...)
is_death(r) = r.status == :death
rows = exposure_table(study, census; event=is_death, expected=:q)

[(id=r.policy_id, year=r.policy_year, until=r.until, years=r.exposure,
  deaths=r.actual, expected=round(r.expected; digits=4)) for r in rows]
```

Each output row retains the source columns. Check `end_date` against `until`. The first is the recorded exit date. The second is the first day **outside** the credited interval.

| Policy | Why the row ends where it does | Exposure | Expected deaths |
|:---|:---|---:|---:|
| 1 | Death receives the rest of the observed policy year | 1 | 0.0396 |
| 2 | Lapse stops exposure after July 1, day 183 of 366 | 0.5 | 0.0200 |
| 3 | Study end cuts off the active policy in its second policy year | 1 | 0.0400 |

The half-year probability follows from constant force. Survival over half a year is `sqrt(1 - 0.0396) = 0.98`. The probability of death is therefore 0.02. The `expected` column already contains the adjustment for time. Multiplying it by exposure again would understate the expectation.

```@example basic
@assert rows[1].end_date == Date(2024, 3, 31) && rows[1].until == Date(2025)
@assert rows[2].exposure == 0.5 && rows[2].expected ≈ 0.02
@assert rows[3].policy_year == 2 && rows[3].actual == 0
nothing # hide
```

## 3. Calculate A/E by count and by amount

`experience_summary` returns one row per group. Without grouping there is a single portfolio row, which `only` extracts.

```@example basic
counts = only(experience_summary(rows))
amounts = only(experience_summary(rows; weight=:face))
@assert counts.events == 1 && counts.exposure == 2.5 # hide
@assert counts.expected ≈ 0.0996 && counts.ae ≈ 1 / 0.0996 # hide
@assert amounts.events == 1 && amounts.actual == 100_000 # hide
@assert amounts.expected ≈ 14_960 && amounts.ae ≈ 100_000 / 14_960 # hide
(count_ae=round(counts.ae; digits=2), amount_ae=round(amounts.ae; digits=2))
```

- **By count**, one death divided by 0.0996 expected deaths gives A/E of 10.04, or about 1,004% of expected. The observed `rate` is a different quantity, one death divided by 2.5 exposure years.
- **By amount**, expected benefits are `100_000 * 0.0396 + 150_000 * 0.02 + 200_000 * 0.04 = 14_960`. The actual benefit of 100,000 gives A/E of 6.68. The death occurred on the smallest policy, which explains the lower amount ratio.

One event drives both ratios. This tiny example gives little evidence about a long-run assumption. `events` always counts unweighted events. A/E is `missing` when expectations are absent or sum to zero.

## 4. Reconcile groups to the portfolio

Group by issue age and policy year. Add the numerators and denominators separately to recover portfolio A/E. A simple average of group ratios gives equal influence to groups with different expected counts.

```@example basic
groups = experience_summary(rows; by=(:issue_age, :policy_year))
actual = sum(g.actual for g in groups)
expected = sum(g.expected for g in groups)
@assert actual == counts.actual && expected ≈ counts.expected
@assert actual / expected ≈ counts.ae
[(year=g.policy_year, deaths=g.events, expected=round(g.expected; digits=4)) for g in groups]
```

Use the same grouping keys and weights when reconciling benefit amounts.

```@example basic
benefits = experience_summary(rows; by=(:issue_age, :policy_year), weight=:face)
@assert sum(g.actual for g in benefits) == amounts.actual
@assert sum(g.expected for g in benefits) ≈ amounts.expected
[(year=g.policy_year, actual=g.actual, expected=round(g.expected; digits=2)) for g in benefits]
```

A function can supply a rate for each expanded interval. For example, look up the annual probability by issue age and duration, then report results by attained age. This age convention assumes ages advance on policy anniversaries.

```@example basic
rates = Dict((55, 1) => 0.0396, (60, 2) => 0.04)
lookup(r) = rates[(r.issue_age, r.policy_year)]
revised = exposure_table(study, census; event=is_death, expected=lookup)
@assert isequal(revised, rows) # hide
experience_summary(revised; by=r -> (attained_age=r.issue_age + r.policy_year - 1,))
```

## 5. Study withdrawals (optional)

Use the same census with actual time at risk. `event=nothing` means no terminating event is counted. One withdrawal occurs on the day of lapse.

```@example basic
risk_study = Study(schedule, EventIntensity(); window...)
at_risk = exposure_table(risk_study, census; event=nothing)
withdrawals = [
    (policy_id=2, date=Date(2024, 1, 2), amount=200.0),
    (policy_id=2, date=Date(2024, 7, 1), amount=300.0),
]
activity = only(transaction_summary(at_risk, withdrawals))
@assert activity.amount == 500 && activity.utilization == 1/3 # hide
@assert activity.transactions == 2 && activity.average_amount == 250 # hide
(transactions=activity.transactions, total=activity.amount,
 utilization=activity.utilization, frequency=activity.frequency)
```

Two transactions total 500. Only one of three intervals has activity, so utilization is one third. Frequency divides the two transactions by the total time at risk. The July 1 withdrawal matches because coverage includes that day. A July 2 withdrawal would fail to match. Use `unmatched=:ignore` only if you intend to discard unmatched transactions. Overlapping intervals for the same policy are rejected.

## Checks for your own census

| Symptom | What to check |
|:---|:---|
| An open policy raises an error | Provide a finite `study_end`. A target event also needs an observed end date. |
| One death appears on multiple rows | Sum `actual`. The original `status` column repeats on all intervals for the policy. |
| A policy contributes no rows | Check whether it overlaps the study and whether partial intervals were excluded. |
| A/E is missing | Supply annual rates through `expected` and check that the group has positive expected events. |
| A count interval fails with `weight=:face` | Request count inference on the unweighted study. Face amounts are measured in currency. |

## Next steps

Try the [Bayesian tutorial](bayesian.md) to quantify uncertainty with a prior. For other study designs, see [exposure conventions](intervals.md) and [statistical assumptions](statistics.md).
