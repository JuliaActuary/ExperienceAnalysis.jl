# Exposure conventions

A `Study` splits each policy into exposure rows. This page explains which dates start a new row, which days are observed, and how days become years.

## Choose the boundaries

Each schedule specifies dates on which a new interval starts. `Split` uses the union of those dates. It gives the coarsest schedule that respects every input boundary. Reordering, regrouping or repeating inputs produces the same intervals.

| Schedule | Boundaries |
|:---|:---|
| `Anniversary(Year(1))` | Policy anniversaries |
| `Calendar(Quarter(1))` | Calendar quarters |
| `Cutpoints(dates)` | Specific dates, such as a change in rates |
| `Split(Anniversary(Year(1)), Calendar(Year(1)))` | Policy anniversaries and January 1 |

Periods must be positive. Monthly anniversaries from January 31 return to March 31 after February. February 29 maps to February 28 in common years and returns to February 29 in leap years. With `Cutpoints` alone, a target event on or after the last cut needs a finite `study_end` under a probability model.

```@example intervals
using Dates, DataFrames, ExperienceAnalysis

annual = Anniversary(Year(1))
calendar = Calendar(Year(1))
change = Cutpoints([Date(2024, 2, 1)])
schedule = Split(annual, calendar, change)
nothing # hide
```

This policy was issued on July 1, 2023 and ended in death on February 10, 2024:

```@example intervals
issue = Date(2023, 7, 1)
death = Date(2024, 2, 10)

study = Study(schedule, EventIntensity())
rows = exposure(study, issue, death; event = true)

@assert getproperty.(rows, :from) == [issue, Date(2024), Date(2024, 2, 1)] # hide
@assert rows[end].until == Date(2024, 2, 11) # hide
select(DataFrame(rows), :from, :until, :policy_year, :exposure, :actual)
```

Census and study dates are inclusive. Output intervals are half-open. The date test is `r.from <= date < r.until`, so February 1 belongs to exactly one row. The field `policy_year` always describes the beginning of a row. Include annual anniversaries in the schedule when policy year must be constant throughout a row.

### Calendar boundaries

`Calendar(period)` uses fixed calendar dates. The dates do not depend on the policy.

| Schedule | New interval starts on |
|:---|:---|
| `Calendar(Year(1))` | January 1 |
| `Calendar(Quarter(1))` | January 1, April 1, July 1 and October 1 |
| `Calendar(Month(1))` | The first day of each month |
| `Calendar(Week(1))` | Each Monday |

A policy's first row starts on its issue date, or on the study start if that is later. The next rows start on the calendar dates.

With `Calendar` alone, a row can cross a policy anniversary. The policy below was issued on July 1, 2023. Its second row runs through 2024 and crosses the anniversary on July 1, 2024, but its `policy_year` is 1 because that is the policy year on January 1.

```@example intervals
calendar_study = Study(calendar, EventIntensity())
crossing = exposure(calendar_study, issue, Date(2024, 12, 31))

@assert getproperty.(crossing, :policy_year) == [1, 1] # hide
select(DataFrame(crossing), :from, :until, :policy_year)
```

Combine it with `Anniversary(Year(1))` in a `Split` so that each row has one policy year:

```@example intervals
both_study = Study(Split(annual, calendar), EventIntensity())
split_rows = exposure(both_study, issue, Date(2024, 12, 31))

@assert getproperty.(split_rows, :policy_year) == [1, 1, 2] # hide
select(DataFrame(split_rows), :from, :until, :policy_year)
```

## Study dates

`study_start` and `study_end` are the first and last observed days. Both days are included.

- A policy issued before `study_start` enters the study on that date. Its `policy_year` still counts from issue.
- A policy that ended before `study_start` has no rows.
- Exposure stops at the end of `study_end`. An event after `study_end` is not counted.
- A policy that is still in force has `missing` as its end date. It needs a finite `study_end`.

Do not count time before the study start. An in-force extract holds only policies that survived to that date. The deaths before it are missing, so the extra time would lower A/E.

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

`EventIntensity()` counts time through the exit day. `AnnualProbability()` and `IntervalProbability()` credit the target event through the end of its interval. All stop at study end. SOA and ILEC studies instead continue a death to the next anniversary; see [Events in a partial policy year](statistics.md#Events-in-a-partial-policy-year). Only an event observed within the study contributes to `actual`. Competing exits stop on the recorded day.

Here the policy from the first example is in a study that ends on March 31, 2024. The death on February 10 receives exposure to the end of the study:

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

- `left_partials = false` drops an interval truncated by study start. A period starting on a boundary or at issue stays.
- `right_partials = false` drops an interval whose natural end lies after study end for deaths, lapses and survivors alike.
- No overlap, or exclusion of every interval, returns an empty collection.

## From a census to rows

`exposure_table(study, census; issue, termination, event, expected)` calls `exposure` for each census row and returns all the rows together.

- The census can be any Tables.jl table, such as a DataFrame or a vector of named tuples.
- `issue` and `termination` name the date columns. The defaults are `:issue_date` and `:end_date`.
- `event` marks the target event. It is a column of `true` and `false`, or a function of a census row. The default is the column `:event`. Use `nothing` if no exit counts as an event.
- `expected` gives the rate for each row. Use an annual probability, a probability for the row or an annual intensity, to match the model. It is a number, a column name or a function of an output row. The output column `expected` holds the expected number of events.
- Each output row keeps the census columns. The census cannot have columns named `from`, `until`, `policy_year`, `exposure`, `actual`, `expected` or `model`.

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

The `daycount` of the `Study` turns the days of a row into years. The default, `ActualActualPolicy()`, divides the days by the length of the policy year, 365 or 366. If a row crosses an anniversary, each part uses its own policy year. To calculate it yourself, use `yearfrac(from, until, ActualActualPolicy(issue))`. Pass another convention with the `daycount` keyword of `Study`. ExperienceAnalysis defines `ActualActualPolicy`. The other conventions come from [DayCounts.jl](https://juliafinance.github.io/DayCounts.jl/dev/), and ExperienceAnalysis exports them.

| Convention | Length of a year |
|:---|:---|
| `ActualActualPolicy()` | Days in the policy year, 365 or 366 (the default) |
| `ActualActualISDA()` | Days in the calendar year, 365 or 366 |
| `Actual365Fixed()` | 365 days |
| `Actual360()` | 360 days |
| `Thirty360()`, `ThirtyE360()` | 360 days, counting every month as 30 days |

The policy below was issued on July 1, 2023. Its first policy year contains February 29, 2024.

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

The 30/360 conventions count every month as 30 days. This has two effects on short rows.

- **Some days have no exposure.** A row from January 30 to January 31 has zero days under `Thirty360()` and `ThirtyE360()`. For example, a policy issued on January 30, 2023 that ends on January 30, 2024 has such a last row. A row with no exposure can't hold an event, so building the exposure table raises a `DomainError`.
- **Splitting a row can change its exposure.** `Thirty360()` counts January 2025 as 30 days. Split at January 31, the same month counts as 31 days:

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

When splits must keep total exposure the same, or rows can be a few days long, use the default or another convention that counts actual days. 30/360 works well for rows made of whole months.

### Define a convention

For a convention that DayCounts.jl does not have, define a subtype of `DayCount` and a `yearfrac` method for it. This one uses a 365.25-day year:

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

For unchanged time at risk, an additive year fraction and a constant intensity, splitting preserves total exposure, expected events and the likelihood. The policy from the first example gives the same totals from one row and from three.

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

Excluding partial intervals can change which days enter the study. Always compare the windows first.

For a fixed window, conditional survival probabilities multiply. With a 10% conditional probability of death in each half, the full-year probability is `1 - 0.9 * 0.9 = 0.19`. Only survivors enter the second half. The two row expectations sum to 0.20 for someone observed in both halves. A death in the first half earns exposure only through that half. Changing the observation intervals can therefore change A/E and the binary likelihood.

## Combine batches

Use `experience_totals` to combine batches of one study. Put each row in exactly one batch. Add the totals, then compute A/E, credibility or a posterior. Empty batches contribute zero. Addition checks model, weighting status and presence of expectations. Keep the units, study definitions and weight conventions consistent across batches.

```@example intervals
batch1 = experience_totals(rows[1:1])
batch2 = experience_totals(rows[2:end])

@assert only(experience_summary(batch1 + batch2)).rate ≈ only(experience_summary(rows)).rate # hide
DataFrame(experience_summary(batch1 + batch2))
```

See the Society of Actuaries' [Experience Study Calculations](https://www.soa.org/globalassets/assets/files/research/experience-study-calculations.pdf).
