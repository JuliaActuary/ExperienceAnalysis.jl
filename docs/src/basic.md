# A mortality study by count and by amount

Of the three policies in our 2024 mortality study, only the smallest had a death claim. We'd expect the actual-to-expected ratio (A/E) to be lower by amount than by count. Let's work out how much lower.

To follow along, [set up Julia](index.md#Set-up-Julia) and run the examples in order.

## The census

Two of the policies were issued at age 55 on January 1, 2024. They have the same annual probability of death, `q`, but different face amounts. The third policy was issued a year earlier at age 60 and is still in force.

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

Use one census row per continuous period of coverage. The issue date and the last observed day are Julia `Date` values. For a policy still in force at the end of the study, enter `missing` for the end date.

If your date columns are called `issued` and `exit`, pass `issue = :issued` and `termination = :exit` to `exposure_table`.

## Exposure in the year of death or lapse

All three policies have January 1 anniversaries, so each contributes just one row to our study of 2024. We'll use `AnnualProbability()` to calculate expected deaths from the annual probabilities in our census.

```@example basic
study = Study(
    Anniversary(Year(1)),
    AnnualProbability();
    study_start = Date(2024, 1, 1),
    study_end = Date(2024, 12, 31),
)
nothing # hide
```

Both a death and a lapse end coverage, so the end date alone can't tell us whether to count a claim. We give `exposure_table` a function, `is_death`, that checks each policy's `status` and returns `true` only for a death. The `:q` in `expected = :q` names the column that holds our assumptions.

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

Look at the two dates for policy 1. The `end_date` is March 31, the date of death. Since we're counting deaths during 2024, this death gets 1 year of exposure and 0.0396 expected deaths. That puts `until` at January 1, 2025, the first day *after* the exposure period.

For policy 2 we can follow the insured only through July 1, the day of lapse. That's day 183 of 366, so the exposure is 0.5.

Why does half a year give us 0.0200 expected deaths? `AnnualProbability()` assumes a constant force of mortality within each row, so the probability of surviving `t` years is `(1 - q)^t`. For half a year we get `sqrt(1 - 0.0396) = 0.98`, leaving a probability of death of 0.02. The `expected` column already reflects the length of the period. **Don't multiply it by exposure again.**

Policy 3 contributes 1 full year of exposure and 0.0400 expected deaths. Its issue date puts it in policy year 2.

!!! warning "Counting deaths"
    `exposure_table` copies the census columns to every exposure row for a policy. If a policy spans several years, `status` can say `:death` on every row. Sum `actual` to count the death once.

    If you omit `event`, `exposure_table` looks for a Boolean column named `event`. When you use `exposure` for a single policy, the default is `event = false`. Without `event = true`, a death in this study would be treated like a lapse.

## A/E by count and by amount

Adding the three entries in `expected` gives 0.0996. Dividing one death by 0.0996 gives an A/E of 10.04, or about 1,004% of expected. Here's the same calculation with `experience_summary`.

```@example basic
counts = only(experience_summary(rows)) # hide
@assert counts.events == 1 && counts.exposure == 2.5 # hide
@assert counts.expected ≈ 0.0996 && counts.ae ≈ 1 / 0.0996 # hide
DataFrame(experience_summary(rows))
```

The `ae` column gives our A/E. For the observed `rate`, we divide one death by 2.5 years of exposure. You can still calculate `rate` if you omit `expected` or if expected deaths sum to zero. In either case, `ae` will be `missing`.

To calculate expected benefits, multiply each policy's expected deaths by its face amount and add the results.

`100_000 * 0.0396 + 150_000 * 0.02 + 200_000 * 0.04 = 14_960`

`weight = :face` applies the face amount to `actual`, `expected` and `exposure` on each row before adding them up.

```@example basic
amounts = only(experience_summary(rows; weight=:face)) # hide
@assert amounts.events == 1 && amounts.actual == 100_000 # hide
@assert amounts.expected ≈ 14_960 && amounts.ae ≈ 100_000 / 14_960 # hide
DataFrame(experience_summary(rows; weight = :face))
```

The claim was for 100,000 against 14,960 expected, giving an A/E of 6.68 by amount. The larger policies carry more weight in the denominator, while the claim in the numerator is for the smallest face amount. That explains the drop from 10.04 by count.

Even with weights, `events` still counts claims. With just one claim, neither ratio tells us much about long-term mortality. The package accepts Poisson confidence limits only for unweighted counts.

## A/E by issue age and policy year

With `by = (:issue_age, :policy_year)` we get two groups. The policies issued at age 55 are in policy year 1, and the policy issued at age 60 is in policy year 2.

```@example basic
groups = DataFrame(experience_summary(rows; by = (:issue_age, :policy_year)))
@assert sum(groups.actual) == counts.actual && sum(groups.expected) ≈ counts.expected # hide
groups # hide
```

The second group had no deaths, but it accounts for 0.0400 of our 0.0996 expected deaths. Averaging the two A/E ratios would give each group equal weight. To recover the portfolio A/E of 10.04, add the actual deaths and the expected deaths separately before dividing.

```@example basic
sum(groups.actual) / sum(groups.expected)
```

For the same check by amount, keep the grouping and add `weight = :face`. The two groups should account for 100,000 in claims and 14,960 in expected benefits.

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

## Looking up rates by duration

So far we've kept `q` on the census. That works here because we see each policy in only one policy year. In a longer study, a policy can have a different mortality assumption each year.

The Julia dictionary `rates` below holds the same annual probabilities as the census. We give `expected` a function that looks up the rate for each exposure row. That row has both the issue age from the census and the policy year that `exposure_table` calculated.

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

We can look up rates by issue age and duration and still report by attained age. Here we assume that age increases on each policy anniversary, so attained age in policy year 1 equals issue age.

```@example basic
by_attained_age(r) = (attained_age = r.issue_age + r.policy_year - 1,)

DataFrame(experience_summary(revised; by = by_attained_age))
```

The comma after the age calculation makes the result a named tuple with one field, `attained_age`. That's the name of the new column in the summary.

## Withdrawals

The mortality study gave policy 1 exposure through December even though the insured died in March. Those dates would allow a withdrawal after death, so `transaction_summary` rejects rows made with a probability model.

We'll use the same census with `EventIntensity()` to count only the time through death or lapse. We set `event = nothing` because we're counting withdrawals, which can happen more than once and come from a separate table.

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

Policy 2 had two withdrawals, one on January 2 and another on July 1, the day it lapsed. `transaction_summary` matches each withdrawal to an exposure period by policy ID and date.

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

July 1 still counts as a day of coverage, so both withdrawals match. A withdrawal on July 2 would raise an error. Use `unmatched = :ignore` only if you intend to discard unmatched transactions. The function also rejects overlapping periods for the same policy ID.

The two withdrawals total 500. For `frequency` we divide the number of withdrawals by the total years at risk across all three policies. `utilization` is the share of periods with any withdrawals. Both withdrawals fell in the same period, so utilization is one third.

## Checking your own data

If a policy contributes no rows, compare its coverage dates with the [study dates](intervals.md#Study-dates) and check whether you've excluded [partial periods](intervals.md#Continuation-and-partials). A policy with a `missing` end date needs a finite `study_end`. If you flag a death, you also need to supply its date.

For more on the assumptions behind A/E, see [Statistical assumptions](statistics.md). The [Bayesian mortality study](bayesian.md) shows how to combine experience with a prior when you have few deaths.
