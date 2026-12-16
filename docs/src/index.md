# ExperienceAnalysis.jl

Suppose you're studying mortality by policy year. A policy was issued on July 1, 2022, and the insured died on March 15, 2024. If your study starts in 2023, how much exposure goes into each policy year?

ExperienceAnalysis.jl splits the policy record into periods and calculates the exposure for each one. You can compare actual and expected deaths, estimate rates or use the experience to fit a model. The same approach works for lapses and other decrements.

## Set up Julia

The examples use ExperienceAnalysis 3 with Julia 1.10 or later. To try them in a temporary environment, run the following at the Julia prompt. This keeps the packages you add here separate from your other projects.

```julia
using Pkg
Pkg.activate(; temp = true)
Pkg.add(["DataFrames", "ExperienceAnalysis"])
```

Look for version 3 of ExperienceAnalysis in the installation output. If you're updating an existing study, see [Migrating from 2.x](migration.md).

We use DataFrames.jl to display the results. Your census can be a DataFrame, a vector of named tuples or any other Tables.jl source.

## How a study works

We'll follow that policy and one other through 2023 and 2024. Our census gives the annual probability of death, `q`, for each policy.

```@example overview
using Dates, DataFrames, ExperienceAnalysis

census = DataFrame(
    policy_id = [1, 2],
    issue_date = [Date(2022, 7, 1), Date(2023, 1, 1)],
    end_date = [Date(2024, 3, 15), missing],
    status = [:death, :active],
    q = [0.02, 0.01],  # annual probability of death you expect
)
```

We start counting exposure on January 1, 2023, but we still need the original issue date of policy 1 to tell us when its second policy year begins. Policy 2 stays in force throughout the study, so its end date is `missing`.

In `Study`, we use `Anniversary(Year(1))` to start a new period on each policy anniversary. With `AnnualProbability()` we can supply an annual probability even when we observe only part of a year.

```@example overview
study = Study(
    Anniversary(Year(1)),
    AnnualProbability();
    study_start = Date(2023, 1, 1),
    study_end = Date(2024, 12, 31),
)
nothing # hide
```

Both `study_start` and `study_end` count as days in the study. If a policy has a `missing` end date, you need to specify `study_end`.

`exposure_table` takes each policy in the census and returns one row per exposure period. We tell it how to recognize a death with the function `is_death`. In `expected = :q`, the colon tells Julia we're naming the `q` column.

```@example overview
is_death(policy) = policy.status == :death
rows = exposure_table(study, census; event = is_death, expected = :q)

@assert getproperty.(rows, :from) == [Date(2023), Date(2023, 7, 1), Date(2023), Date(2024)] # hide
@assert getproperty.(rows, :until) == [Date(2023, 7, 1), Date(2024, 7, 1), Date(2024), Date(2025)] # hide
@assert getproperty.(rows, :policy_year) == [1, 2, 1, 2] # hide
@assert getproperty.(rows, :actual) == [0, 1, 0, 0] # hide
select(
    DataFrame(rows),
    :policy_id, :from, :until, :policy_year,
    :exposure, :actual, :expected,
)
```

The first two rows belong to policy 1. We get just under half a year of exposure in policy year 1, from January through June of 2023. Policy year 2 begins on July 1 and includes the death, so only the second row has `actual = 1`.

Why does `until` say July 1 when the insured died on March 15? We're measuring whether the insured died during the policy year, so we count the full year through June 30, 2024. Each row includes `from` and ends the day before `until`. For policy 2, we count two full years through December 31, 2024.

We can now compare the one death with the sum of the expected deaths for all four periods.

```@example overview
DataFrame(experience_summary(rows))
```

The last two columns differ only in the denominator. For the observed `rate` we divide the number of deaths by years of exposure. For the actual-to-expected ratio (A/E, shown as `ae`) we divide by expected deaths. The [basic mortality study](basic.md) works through the arithmetic by count and by amount.

## Schedules

Now suppose we want to see whether lapses increased after a premium change on April 1, 2024. For a policy issued July 1, 2023, the first policy year includes time both before and after the increase.

We can separate the two periods with `Cutpoints`. If we also report lapses by calendar year, we need a break on January 1. `Split` combines those dates with the anniversaries.

```@example overview
issue = Date(2023, 7, 1)

anniversaries = Anniversary(Year(1))
calendar_years = Calendar(Year(1))
premium_increase = Cutpoints([Date(2024, 4, 1)])
all_three = Split(anniversaries, calendar_years, premium_increase)
nothing # hide
```

To see what each schedule does, we'll use `exposure` for just this policy. We can pass the dates directly, using `missing` for the end date because the policy is still in force on December 31, 2024.

```@example overview
function policy_rows(schedule)
    study = Study(schedule, EventIntensity(); study_end = Date(2024, 12, 31))
    return exposure(study, issue, missing)
end
nothing # hide
```

```@setup overview
include(pkgdir(ExperienceAnalysis, "docs", "figures.jl"))
```

```@example overview
schedule_figure( # hide
    ["anniversaries" => (policy_rows(anniversaries), ["policy year 1", "policy year 2"]), # hide
     "calendar_years" => (policy_rows(calendar_years), ["2023", "2024"]), # hide
     "premium_increase" => (policy_rows(premium_increase), ["before increase", "after increase"]), # hide
     "all_three" => (policy_rows(all_three), ["row 1", "row 2", "row 3", "row 4"])], # hide
    [issue => "issue", Date(2024) => "January 1", Date(2024, 4, 1) => "increase", # hide
     Date(2024, 7, 1) => "anniversary", Date(2025) => "study end"]) # hide
```

In this example the first row always starts at issue. On the last line of the figure, January 1 starts a new calendar year, April 1 brings the premium increase and July 1 starts the second policy year. Each row now has a single calendar year, policy year and premium level.

```@example overview
@assert getproperty.(policy_rows(anniversaries), :from) == [issue, Date(2024, 7, 1)] # hide
@assert getproperty.(policy_rows(calendar_years), :from) == [issue, Date(2024)] # hide
@assert getproperty.(policy_rows(premium_increase), :from) == [issue, Date(2024, 4, 1)] # hide
@assert getproperty.(policy_rows(all_three), :from) == [issue, Date(2024), Date(2024, 4, 1), Date(2024, 7, 1)] # hide
select(DataFrame(policy_rows(all_three)), :from, :until, :policy_year)
```

A row's `policy_year` is its policy year on the `from` date. A calendar year can span an anniversary, so include `Anniversary(Year(1))` if you need to distinguish policy years. As a rule, start a new row wherever the rate you supply can change. For example, you might use `Anniversary(Month(1))` to study lapses month by month around the end of a level premium term, or `Calendar(Quarter(1))` for quarterly reports.

By default we keep the part of each interval inside the [study dates](intervals.md#Study-dates). `left_partials = false` drops an interval cut short by `study_start`. `right_partials = false` drops intervals scheduled to end after `study_end`, even for earlier deaths and lapses. The default [day count](intervals.md#Count-days-as-years), `ActualActualPolicy()`, measures each part as a fraction of its policy year.

## Choose what you observe

Consider a policy issued January 1, 2025, with a death on March 31. If we're counting deaths during the first policy year, we have an answer for the whole year. If we're measuring time at risk, we have 90 days.

```@example overview
function death_row(model)
    study = Study(Anniversary(Year(1)), model; study_end = Date(2025, 12, 31))
    issue, death = Date(2025, 1, 1), Date(2025, 3, 31)
    return only(exposure(study, issue, death; event = true))
end

binary = death_row(AnnualProbability())
timed = death_row(EventIntensity())

@assert binary.actual == timed.actual == 1 # hide
@assert binary.exposure == 1 && timed.exposure ≈ 90/365 # hide
select(DataFrame([binary, timed]), :model, :from, :until, :exposure, :actual)
```

!!! warning "How to count a death"
    For one policy, `exposure` assumes `event = false`. If you leave out `event = true` for this death, you'll get zero deaths and exposure will stop on March 31, even with `AnnualProbability()`.

    For a census, `exposure_table` looks for a column named `event` by default. If your census records the reason for termination in `status`, pass a function such as `is_death` above. Use `event = nothing` only when you intend to count no terminating events.

The model determines what to supply for `expected`. Both probability models count through the end of the interval containing the death. In a mortality study all three stop exposure on the day of lapse and never count past study end.

| Model | What you supply | Exposure for the March 31 death |
|:---|:---|:---|
| `AnnualProbability()` | Annual probability `q`. The package assumes a constant force of mortality within each row. | One year |
| `IntervalProbability()` | Probability `p` of death during the row, given survival to its start. You choose [how deaths fall within a year](within_year.md). | One year |
| `EventIntensity()` | Annual intensity `m`, also called the force of mortality or hazard. | 90 days |

For a constant force and an annual probability `q` below 1, the corresponding intensity is `-log1p(-q)`. See [Statistical assumptions](statistics.md) for the expected deaths under each model, confidence limits and credibility.

For recurring transactions such as [withdrawals](basic.md#Withdrawals), `transaction_summary` requires `EventIntensity()` rows. That way a withdrawal on the day of death can still match the policy, while one the following day will fall outside the exposure period.

## Further examples

The [Bayesian mortality study](bayesian.md) starts with four deaths and estimates a mortality intensity and a multiplier on expected deaths. [Partial pooling with Turing](turing.md) uses the same lives to estimate how much two groups can learn from one another. In [Model each policy from issue](inception.md), we fit mortality and lapse rates together and project a new policy. The two Turing examples share a separate project that uses Julia 1.11 or later.

[Exposure conventions](intervals.md) has examples for leap years, month ends and combining batches. The [API reference](api.md) lists the arguments and results for each function. [Design and internals](design.md) explains the implementation and how to extend it.
