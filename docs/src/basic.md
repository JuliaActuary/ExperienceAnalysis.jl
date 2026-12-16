# Basic tutorial — a mortality study

**How many deaths did we observe compared with the number our assumptions predicted?** Work through a three-policy census for 2024. Calculate A/E by count and by benefit amount, then reconcile the results by policy year. The last section shows how to reuse the census for withdrawals.

After [setting up Julia](index.md), run the blocks in order. The numbers are deliberately small so you can check the calculations by hand.

## 1. Describe the policies

Use one row per continuous period of coverage. The first policy ends in death, the second lapses and the third is still active. `face` is the benefit amount and `q` is an annual death probability expressed as a decimal.

```@example basic
using Dates, DataFrames, ExperienceAnalysis

census = DataFrame(
    policy_id = [1, 2, 3],
    issue_date = [Date(2024, 1, 1), Date(2024, 1, 1), Date(2023, 1, 1)],
    end_date = [Date(2024, 3, 31), Date(2024, 7, 1), missing],
    status = [:death, :lapse, :active],
    issue_age = [55, 55, 60],
    face = [100_000, 150_000, 200_000],
    q = [0.0396, 0.0396, 0.04],
)
```

Use `Date` values for issue and the **last observed day**. Use `missing` for a policy still active at the end of the study. The census can be a DataFrame or any other Tables.jl source. If your date columns are named `issued` and `exit`, pass `issue = :issued` and `termination = :exit` to `exposure_table`.

## 2. Define the study and inspect the rows

We have annual probabilities, so use `AnnualProbability()`. Split at policy anniversaries and restrict observation to calendar year 2024.

```@example basic
study = Study(
    Anniversary(Year(1)),
    AnnualProbability();
    study_start = Date(2024, 1, 1),
    study_end = Date(2024, 12, 31),
)
nothing # hide
```

Split the census into rows. `event` identifies death as the target event, so a lapse ends coverage without counting as a death. `expected` names the column of annual probabilities.

```@example basic
is_death(policy) = policy.status == :death
rows = exposure_table(study, census; event = is_death, expected = :q)

@assert rows[1].end_date == Date(2024, 3, 31) && rows[1].until == Date(2025) # hide
@assert rows[2].exposure == 0.5 && rows[2].expected ≈ 0.02 # hide
@assert rows[3].policy_year == 2 && rows[3].actual == 0 # hide
select(
    DataFrame(rows),
    :policy_id, :policy_year, :end_date, :until,
    :exposure, :actual, :expected,
)
```

Each output row retains the source columns. Check `end_date` against `until`. The first is the recorded exit date. The second is the first day **after** the row.

| Policy | Why the row ends where it does | Exposure | Expected deaths |
|:---|:---|---:|---:|
| 1 | A death counts through the end of the observed policy year | 1 | 0.0396 |
| 2 | Lapse stops exposure after July 1, day 183 of 366 | 0.5 | 0.0200 |
| 3 | Study end cuts off the active policy in its second policy year | 1 | 0.0400 |

`AnnualProbability()` assumes a constant force of mortality within the row, so survival over `t` years is `(1 - q)^t`. For half a year that is `sqrt(1 - 0.0396) = 0.98`, and the probability of death is 0.02. The `expected` column already includes this adjustment. Do not multiply it by exposure again.

## 3. Calculate A/E by count and by amount

`experience_summary` returns one row per group. Without grouping there is one row for the whole portfolio.

By count:

```@example basic
counts = only(experience_summary(rows)) # hide
@assert counts.events == 1 && counts.exposure == 2.5 # hide
@assert counts.expected ≈ 0.0996 && counts.ae ≈ 1 / 0.0996 # hide
DataFrame(experience_summary(rows))
```

By amount, `weight = :face` multiplies `actual`, `expected` and `exposure` by the benefit amount. `events` still counts deaths:

```@example basic
amounts = only(experience_summary(rows; weight=:face)) # hide
@assert amounts.events == 1 && amounts.actual == 100_000 # hide
@assert amounts.expected ≈ 14_960 && amounts.ae ≈ 100_000 / 14_960 # hide
DataFrame(experience_summary(rows; weight = :face))
```

- **By count**, one death divided by 0.0996 expected deaths gives A/E of 10.04, or about 1,004% of expected. The observed `rate` is a different quantity, one death divided by 2.5 exposure years.
- **By amount**, expected benefits are `100_000 * 0.0396 + 150_000 * 0.02 + 200_000 * 0.04 = 14_960`. The actual benefit of 100,000 gives A/E of 6.68. The death occurred on the smallest policy, which explains the lower amount ratio.

One event drives both ratios. This tiny example gives little evidence about a long-run assumption. `events` always counts unweighted events. A/E is `missing` when expectations are absent or sum to zero.

## 4. Reconcile groups to the portfolio

Group by issue age and policy year. Add the numerators and denominators separately to recover portfolio A/E. A simple average of group ratios gives equal influence to groups with different expected counts.

```@example basic
groups = DataFrame(experience_summary(rows; by = (:issue_age, :policy_year)))
@assert sum(groups.actual) == counts.actual && sum(groups.expected) ≈ counts.expected # hide
groups # hide
```

The totals give the A/E from section 3:

```@example basic
sum(groups.actual) / sum(groups.expected)
```

Use the same grouping keys and weights when reconciling benefit amounts.

```@example basic
benefits = experience_summary(
    rows;
    by = (:issue_age, :policy_year),
    weight = :face,
)
@assert sum(g.actual for g in benefits) == amounts.actual # hide
@assert sum(g.expected for g in benefits) ≈ amounts.expected # hide
DataFrame(benefits)
```

A function can supply a rate for each output row. For example, look up the annual probability by issue age and duration, then report results by attained age. This age convention assumes ages advance on policy anniversaries.

```@example basic
# (issue age, policy year) => annual probability of death
rates = Dict(
    (55, 1) => 0.0396,
    (60, 2) => 0.04,
)
annual_q(r) = rates[(r.issue_age, r.policy_year)]

revised = exposure_table(study, census; event = is_death, expected = annual_q)
@assert isequal(revised, rows) # hide
nothing # hide
```

`by` also accepts a function. It returns a named tuple with the groups:

```@example basic
by_attained_age(r) = (attained_age = r.issue_age + r.policy_year - 1,)

DataFrame(experience_summary(revised; by = by_attained_age))
```

## 5. Study withdrawals (optional)

Use the same census with actual time at risk. `event = nothing` means no terminating event is counted. One withdrawal occurs on the day of lapse.

```@example basic
risk_study = Study(
    Anniversary(Year(1)),
    EventIntensity();
    study_start = Date(2024, 1, 1),
    study_end = Date(2024, 12, 31),
)
at_risk = exposure_table(risk_study, census; event = nothing)
nothing # hide
```

```@example basic
withdrawals = DataFrame(
    policy_id = [2, 2],
    date = [Date(2024, 1, 2), Date(2024, 7, 1)],
    amount = [200.0, 300.0],
)

activity = only(transaction_summary(at_risk, withdrawals)) # hide
@assert activity.amount == 500 && activity.utilization == 1/3 # hide
@assert activity.transactions == 2 && activity.average_amount == 250 # hide
select(
    DataFrame(transaction_summary(at_risk, withdrawals)),
    :intervals, :active_intervals, :transactions, :amount,
    :exposure, :frequency, :utilization,
)
```

Two transactions total 500. Only one of three intervals has activity, so utilization is one third. Frequency divides the two transactions by the total time at risk. The July 1 withdrawal matches because coverage includes that day. A July 2 withdrawal would fail to match. Use `unmatched = :ignore` only if you intend to discard unmatched transactions. Overlapping intervals for the same policy are rejected.

## Checks for your own census

| Symptom | What to check |
|:---|:---|
| An open policy raises an error | Provide a finite `study_end`. A target event also needs an observed end date. |
| One death appears on multiple rows | Sum `actual`. The original `status` column repeats on all intervals for the policy. |
| A policy contributes no rows | Check whether it overlaps the study and whether partial intervals were excluded. |
| A/E is missing | Pass `expected`, and check that the group has positive expected events. |
| A count interval fails with `weight = :face` | Request count inference on the unweighted study. Face amounts are measured in currency. |

## Next steps

Try the [Bayesian tutorial](bayesian.md) to quantify uncertainty with a prior. For other study designs, see [exposure conventions](intervals.md) and [statistical assumptions](statistics.md).
