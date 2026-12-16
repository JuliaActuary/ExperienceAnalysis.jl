# Exposure conventions

A row includes `from` and ends the day before `until`. To find the row for a date, use `r.from <= date < r.until`. Census and study dates include the last day.

## Choose the boundaries

Start a new row whenever the rate or the group you report can change. Use `Split` to combine schedules. It starts a row on each distinct boundary in any of them. The order, grouping and repetition of schedules make no difference.

| Schedule | Boundaries |
|:---|:---|
| `Anniversary(Year(1))` | Policy anniversaries |
| `Calendar(Quarter(1))` | Calendar quarters |
| `Cutpoints(dates)` | Specific dates, such as a change in rates |
| `Split(Anniversary(Year(1)), Calendar(Year(1)))` | Policy anniversaries and January 1 |

`Anniversary` and `Calendar` take positive periods. Anniversaries always count from issue. Monthly anniversaries from January 31 return to March 31 after February. An annual anniversary on February 29 falls on February 28 in common years and returns to February 29 in leap years.

With `Cutpoints` alone, the last interval has no scheduled end. For a probability model, supply a finite `study_end` if the target event can occur on or after the last cut.

```@example intervals
using Dates, DataFrames, ExperienceAnalysis

annual = Anniversary(Year(1))
calendar = Calendar(Year(1))
change = Cutpoints([Date(2024, 2, 1)])
schedule = Split(annual, calendar, change)
nothing # hide
```

For a policy issued July 1, 2023, this schedule starts new rows on January 1 and February 1, 2024. The death on February 10 falls in the row starting February 1.

```@example intervals
issue = Date(2023, 7, 1)
death = Date(2024, 2, 10)

study = Study(schedule, EventIntensity())
rows = exposure(study, issue, death; event = true)

@assert getproperty.(rows, :from) == [issue, Date(2024), Date(2024, 2, 1)] # hide
@assert rows[end].until == Date(2024, 2, 11) # hide
select(DataFrame(rows), :from, :until, :policy_year, :exposure, :actual)
```

### Calendar boundaries

`Calendar(period)` starts new rows on the same dates for all policies. By default, the first row begins at issue or study start, whichever comes later.

| Schedule | New interval starts on |
|:---|:---|
| `Calendar(Year(1))` | January 1 |
| `Calendar(Quarter(1))` | January 1, April 1, July 1 and October 1 |
| `Calendar(Month(1))` | The first day of each month |
| `Calendar(Week(1))` | Each Monday |

A calendar row can cross an anniversary. `policy_year` gives the year at `from`. For the July 1, 2023 issue below, the row for 2024 shows policy year 1 because the second policy year begins on July 1, 2024.

```@example intervals
calendar_study = Study(calendar, EventIntensity())
crossing = exposure(calendar_study, issue, Date(2024, 12, 31))

@assert getproperty.(crossing, :policy_year) == [1, 1] # hide
select(DataFrame(crossing), :from, :until, :policy_year)
```

Include `Anniversary(Year(1))` in `Split` to keep each row within one policy year.

```@example intervals
both_study = Study(Split(annual, calendar), EventIntensity())
split_rows = exposure(both_study, issue, Date(2024, 12, 31))

@assert getproperty.(split_rows, :policy_year) == [1, 1, 2] # hide
select(DataFrame(split_rows), :from, :until, :policy_year)
```

## Study dates

Both `study_start` and `study_end` count. A policy already in force enters on `study_start`, with `policy_year` still measured from issue. A policy outside the study dates contributes no rows. An event after `study_end` leaves `actual` at zero.

Use `missing` for an open policy's end date and give the study a finite `study_end`.

If your census starts with the policies in force on `study_start`, exclude earlier exposure. The census omits lives that died before that date, so counting earlier years would lower A/E.

```@example intervals
window = Study(
    annual,
    EventIntensity();
    study_start = Date(2020, 1, 1),
    study_end = Date(2021, 12, 31),
)

# Issued on July 1, 2018 and still in force
entered = exposure(window, Date(2018, 7, 1), missing)

@assert getproperty.(entered, :from) == [Date(2020), Date(2020, 7, 1), Date(2021, 7, 1)] # hide
@assert getproperty.(entered, :policy_year) == [2, 3, 4] # hide
@assert last(entered).until == Date(2022) # hide
@assert isempty(exposure(window, Date(2018, 7, 1), Date(2019, 5, 1))) # hide
@assert only(exposure(window, Date(2021, 3, 1), Date(2022, 2, 1); event=true)).actual == 0 # hide
select(DataFrame(entered), :from, :until, :policy_year, :exposure)
```

## Continuation and partials

`EventIntensity()` counts through the exit day. With `AnnualProbability()` or `IntervalProbability()`, only the target event gets exposure through the rest of its interval, up to `study_end`. Other exits stop exposure on the recorded day.

For a single policy, **set `event = true` to count the target event**. Otherwise `exposure` records `actual = 0` and stops at exit even under a probability model.

Here the February 10 death gets exposure through March 31, 2024, when the study ends. The [SOA and ILEC rule](statistics.md#Events-in-a-partial-policy-year) continues exposure to the next anniversary.

```@example intervals
binary_study = Study(
    schedule,
    AnnualProbability();
    study_end = Date(2024, 3, 31),
)
continued = exposure(binary_study, issue, death; event = true)

@assert last(continued).until == Date(2024, 4, 1) # hide
@assert last(continued).actual == 1 # hide
select(DataFrame(continued), :from, :until, :exposure, :actual)
```

By default, `Study` keeps intervals cut short by the study dates. You can exclude them at either end.

- `left_partials = false` drops an interval cut short by `study_start`. An interval beginning at issue or on a scheduled boundary still qualifies.
- `right_partials = false` drops an interval scheduled to end after `study_end`, even if the insured died or the policy lapsed before then.

If the study dates or partial interval rules exclude every row, `exposure` returns an empty vector.

## From a census to rows

`exposure_table(study, census; issue, termination, event, expected)` applies `exposure` to each record in a Tables.jl source, such as a DataFrame or a vector of named tuples.

| Argument | What to supply |
|:---|:---|
| `issue`, `termination` | Date column names. The defaults are `:issue_date` and `:end_date`. |
| `event` | A Boolean column name (default `:event`) or a function of the census row. Use `nothing` to count no terminating events. |
| `expected` | A number, a column name or a function of the exposure row. Supply an [annual probability, interval probability or annual intensity](statistics.md#Expected-events) to match the model. |

Each exposure row retains the census columns. Rename any called `from`, `until`, `policy_year`, `exposure`, `actual`, `expected` or `model`. If you supply a rate, the output column `expected` holds the expected number of events for that row.

```@example intervals
census = DataFrame(
    issue_date = [Date(2023, 7, 1)],
    end_date = [Date(2024, 2, 10)],
    status = [:death],
    q = [0.02],
)
is_death(policy) = policy.status == :death

annual_study = Study(annual, AnnualProbability())
table_rows = exposure_table(
    annual_study,
    census;
    event = is_death,
    expected = :q,
)

@assert only(table_rows).expected == 0.02 # hide
select(
    DataFrame(table_rows),
    :issue_date, :end_date, :status, :from, :until,
    :exposure, :actual, :expected,
)
```

## Count days as years

The default, `ActualActualPolicy()`, divides the days observed in each policy year by the length of that year, 365 or 366 days. A row crossing an anniversary uses the appropriate denominator on each side.

To check the calculation, use `yearfrac(from, until, ActualActualPolicy(issue))`. To change it, pass `daycount` to `Study`. ExperienceAnalysis defines `ActualActualPolicy` and re-exports the other conventions from [DayCounts.jl](https://juliafinance.github.io/DayCounts.jl/dev/).

| Convention | Length of a year |
|:---|:---|
| `ActualActualPolicy()` | Days in the policy year, 365 or 366 (the default) |
| `ActualActualISDA()` | Days in the calendar year, 365 or 366 |
| `Actual365Fixed()` | 365 days |
| `Actual360()` | 360 days |
| `Thirty360()`, `ThirtyE360()` | 360 days, counting every month as 30 days |

The first policy year for a July 1, 2023 issue includes February 29, 2024. It counts as exactly one year under `ActualActualPolicy`.

```@example intervals
from = Date(2023, 7, 1)
until = Date(2024, 7, 1)

@assert yearfrac(from, until, ActualActualPolicy(from)) == 1 # hide
DataFrame(
    convention = ["ActualActualPolicy", "ActualActualISDA", "Actual365Fixed"],
    years = [
        yearfrac(from, until, ActualActualPolicy(from)),
        yearfrac(from, until, ActualActualISDA()),
        yearfrac(from, until, Actual365Fixed()),
    ],
)
```

### Limits of 30/360

Use a convention that counts actual days for short rows or when a split must preserve total exposure. The 30/360 conventions work best for whole months.

Under `Thirty360()` and `ThirtyE360()` a row from January 30 to January 31 has zero exposure. This can happen in the last row of a policy issued January 30, 2023 that ends January 30, 2024. Zero exposure raises a `DomainError` even without an event.

Splitting can also change the total. `Thirty360()` counts 30 days in January 2025 as one interval and 31 days if you split at January 31.

```@example intervals
function january_exposure(schedule, daycount)
    study = Study(schedule, EventIntensity(); daycount)
    rows = exposure(study, Date(2025, 1, 1), Date(2025, 1, 31))
    return sum(r.exposure for r in rows)
end

one_row = annual
two_rows = Split(annual, Cutpoints([Date(2025, 1, 31)]))

@assert january_exposure(one_row, Thirty360()) * 360 ≈ 30 # hide
@assert january_exposure(two_rows, Thirty360()) * 360 ≈ 31 # hide
@assert january_exposure(one_row, Actual365Fixed()) ≈ january_exposure(two_rows, Actual365Fixed()) ≈ 31 / 365 # hide
DataFrame(
    rows = ["One row", "Split at January 31"],
    thirty360_days = [
        360 * january_exposure(one_row, Thirty360()),
        360 * january_exposure(two_rows, Thirty360()),
    ],
    actual365_days = [
        365 * january_exposure(one_row, Actual365Fixed()),
        365 * january_exposure(two_rows, Actual365Fixed()),
    ],
)
```

### Define a convention

Define a subtype of `DayCount` and a `yearfrac` method. This example divides the number of days by 365.25.

```@example intervals
struct Actual36525 <: DayCount end

function ExperienceAnalysis.yearfrac(from::Date, until::Date, ::Actual36525)
    return Dates.value(until - from) / 365.25
end

custom_study = Study(annual, EventIntensity(); daycount = Actual36525())
row = only(exposure(custom_study, Date(2023, 7, 1), Date(2024, 6, 30)))
row.exposure
```

## What survives a split?

With `EventIntensity()` and a constant intensity, splitting preserves total exposure, expected events and the likelihood if the same days count and the year fractions add up. Check the dates first, since excluding partial intervals can change them. Here the first policy gives the same results in one row and in three.

```@example intervals
coarse_study = Study(annual, EventIntensity())
coarse = exposure(coarse_study, issue, death; event = true)

@assert experience_totals(rows).exposure ≈ experience_totals(coarse).exposure # hide
@assert study_loglikelihood(0.04, rows) ≈ study_loglikelihood(0.04, coarse) # hide
DataFrame(
    rows = [length(coarse), length(rows)],
    exposure = [sum(r.exposure for r in coarse), sum(r.exposure for r in rows)],
    loglikelihood = [
        study_loglikelihood(0.04, coarse),
        study_loglikelihood(0.04, rows),
    ],
)
```

With a probability model, splitting can change A/E and the likelihood. A death in the first half of a year gets exposure only through that half if the year is split there.

For a fixed period, multiply the conditional survival probabilities. With a 10% probability of death in each half given survival to its start, the annual probability is `1 - 0.9 * 0.9 = 0.19`. The two expected counts sum to 0.20 for a life observed in both halves. Only survivors contribute a second row.

## Combine batches

Add `experience_totals` across batches before computing A/E, credibility or a posterior. Include each row exactly once. An empty batch adds zero.

The package rejects different models, a mix of weighted and unweighted batches, or expectations on only some rows. Use the same study definition, units and weights throughout.

```@example intervals
batch1 = experience_totals(rows[1:1])
batch2 = experience_totals(rows[2:end])

@assert only(experience_summary(batch1 + batch2)).rate ≈ only(experience_summary(rows)).rate # hide
DataFrame(experience_summary(batch1 + batch2))
```

For the industry conventions, see the Society of Actuaries' [Experience Study Calculations](https://www.soa.org/globalassets/assets/files/research/experience-study-calculations.pdf).
