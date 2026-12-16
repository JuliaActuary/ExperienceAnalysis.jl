# ExperienceAnalysis.jl

ExperienceAnalysis.jl splits each policy record into dated exposure rows. The exposure of a row is the number of years that count under the study rules. Divide actual events by expected events to get the actual-to-expected ratio (A/E). You can also estimate rates, measure uncertainty or analyze recurring transactions such as withdrawals.

## Start here

| If you want to… | Follow this guide |
|:---|:---|
| Calculate a mortality A/E and check every row | [Basic tutorial](basic.md) |
| Estimate an intensity and an A/E multiplier with credible intervals | [Bayesian tutorial](bayesian.md) |
| Choose how deaths fall within a year and use a mortality table | [Choose how deaths fall within a year](within_year.md) |
| Share information across groups and summarize posterior draws | [Partial pooling with Turing](turing.md) |
| Fit mortality and lapse hazards from issue and project a new policy | [Model each policy from issue](inception.md) |
| Update code written for 2.x | [Migration guide](migration.md) |

## Set up Julia

The examples use ExperienceAnalysis 3 and Julia 1.10 or later. A temporary environment keeps the tutorial separate from your other projects.

```julia
using Pkg
Pkg.activate(; temp = true)
Pkg.add(["DataFrames", "ExperienceAnalysis"])
```

The tutorials use DataFrames.jl for the census and to show results as tables. The package itself accepts any Tables.jl source. [Choose how deaths fall within a year](within_year.md) also uses MortalityTables.jl. The optional [Turing tutorial](turing.md) and [model from issue](inception.md) share their own project, which needs Julia 1.11 or later.

## How a study works

A study has three steps:

1. Define the study with `Study`. It sets where a new row starts, what you observe and which dates you observe.
2. Split each policy into exposure rows. `exposure_table` takes a census, a table of policies. `exposure` takes one policy.
3. Add up the rows with `experience_summary`, or use them in a likelihood.

Start with a census, with one row per policy:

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

Define the study:

```@example overview
study = Study(
    Anniversary(Year(1)),
    AnnualProbability();
    study_start = Date(2023, 1, 1),
    study_end = Date(2024, 12, 31),
)
nothing # hide
```

Split the policies into exposure rows. `event` says which policies ended in the event you count. `expected` names the column of annual probabilities:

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

Policy 1 was issued before the study, so its first row starts on the study start date. The insured died on March 15, 2024. `AnnualProbability()` counts exposure through the end of that policy year, June 30, 2024. Policy 2 is still in force, so its last row ends at the study end.

Add up the rows to compare actual with expected deaths. `ae` is the ratio:

```@example overview
DataFrame(experience_summary(rows))
```

### Exposure rows

Each row is one interval of one policy. `exposure` returns these fields:

| Field | Meaning |
|:---|:---|
| `from`, `until` | Start and end of the interval. `from` is in the interval and `until` is not. |
| `policy_year` | Policy year on the `from` date, counted from 1 |
| `exposure` | Years of exposure. Under a probability model, a death counts through the end of its row, so this can be more than the time at risk. |
| `actual` | 1 if the target event happened in the interval, otherwise 0 |
| `model` | The observation model |

`exposure_table` also keeps every census column on each row. With `expected`, it adds the expected number of events for the row.

`exposure_table` reads the target event from the column `event`, unless you name another column or pass a function. With `exposure`, pass `event = true` if the policy ended in the target event. Without it, the exit counts as any other exit, such as a lapse.

### Study

`Study(schedule, model; ...)` holds every choice that defines the study.

| Argument | Meaning | Default |
|:---|:---|:---|
| `schedule` | Dates where a new row starts. See [Schedules](#Schedules). | Required |
| `model` | `AnnualProbability()`, `IntervalProbability()` or `EventIntensity()`. See [Choose what you observe](#Choose-what-you-observe). | Required |
| `study_start`, `study_end` | First and last observed day. Both days are included. | No limit |
| `left_partials`, `right_partials` | Keep intervals that the study start or end cuts short | `true` |
| `daycount` | How to count the days in a row as years. See [Count days as years](intervals.md#Count-days-as-years). | `ActualActualPolicy()`: actual days in each policy year |

A policy issued before `study_start` enters the study on that date. Its `policy_year` still counts from issue. Time before the study start is not exposure. See [Study dates](intervals.md#Study-dates). Policies that are still in force need a finite `study_end`.

### Schedules

A schedule sets the dates where a new row starts. Each row gets one rate, so start a new row wherever the rate can change.

| Schedule | A new row starts on | Use it when the rate depends on |
|:---|:---|:---|
| `Anniversary(Year(1))` | Each policy anniversary | Policy year |
| `Calendar(Year(1))` | Each January 1 | Calendar year |
| `Cutpoints(dates)` | Each date in `dates` | A change on a known date |
| `Split(a, b, ...)` | Every date from `a`, `b` and the rest | More than one of these |

Here is one policy under each schedule. It was issued on July 1, 2023 and is still in force when the study ends on December 31, 2024. The insurer raised premiums on April 1, 2024, which may change the lapse rate.

```@example overview
issue = Date(2023, 7, 1)

anniversaries = Anniversary(Year(1))
calendar_years = Calendar(Year(1))
premium_increase = Cutpoints([Date(2024, 4, 1)])
all_three = Split(anniversaries, calendar_years, premium_increase)
nothing # hide
```

The policy has not ended, so its end date is `missing`:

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

With `all_three`, every row has one policy year, one calendar year and one premium level:

```@example overview
@assert getproperty.(policy_rows(anniversaries), :from) == [issue, Date(2024, 7, 1)] # hide
@assert getproperty.(policy_rows(calendar_years), :from) == [issue, Date(2024)] # hide
@assert getproperty.(policy_rows(premium_increase), :from) == [issue, Date(2024, 4, 1)] # hide
@assert getproperty.(policy_rows(all_three), :from) == [issue, Date(2024), Date(2024, 4, 1), Date(2024, 7, 1)] # hide
select(DataFrame(policy_rows(all_three)), :from, :until, :policy_year)
```

The first row starts on the issue date, or on the study start if that is later. It does not wait for the first date in the schedule.

Use other periods for shorter or longer rows. These are common choices:

| To study | Use |
|:---|:---|
| Mortality by policy year | `Anniversary(Year(1))` |
| Mortality by policy year, with rates that improve each January 1 | `Split(Anniversary(Year(1)), Calendar(Year(1)))` |
| Lapses month by month around the end of a level premium term | `Anniversary(Month(1))` |
| Events in each calendar quarter for a report | `Calendar(Quarter(1))` |
| Lapses by policy year, before and after the premium increase | `Split(Anniversary(Year(1)), Cutpoints([Date(2024, 4, 1)]))` |

[Exposure conventions](intervals.md) gives the details: leap years, month ends, rows that cross an anniversary and rows cut short by the study dates.

### Choose what you observe

Suppose a policy starts on January 1 and the insured dies on March 31. A probability model records whether the death occurred in the policy year. An intensity model also uses the time until death. The choice changes the exposure and the likelihood.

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

| Question | Model | Input for `expected` | Exposure for this death |
|:---|:---|:---|:---|
| Did death occur during the interval? | `AnnualProbability()` | Annual probability `q` | One year |
| The same, with your own assumption about when deaths occur in the year | `IntervalProbability()` | Probability `p` for the row | One year |
| How long was the policy at risk? | `EventIntensity()` | Intensity `m` per year | 90 days |

An intensity is a rate per year of exposure. It is also called the force of mortality, or the hazard. If you have an annual probability `q` below 1, the intensity for a constant force is `-log1p(-q)`.

All three stop at study end. A competing exit, such as a lapse in a mortality study, stops on its recorded day. `transaction_summary` requires `EventIntensity()` rows, so that withdrawals after an exit cannot match continued exposure.

## Find details

- [Exposure conventions](intervals.md) covers calendar and anniversary schedules, custom cut dates, partial intervals and combining batches.
- [Statistical assumptions](statistics.md) covers the expected-event formulas, count intervals and credibility.
- The [API reference](api.md) lists signatures, keywords and return values.
- [Design and internals](design.md) explains why the package is built this way and how to extend it. Read it before you change the code.
