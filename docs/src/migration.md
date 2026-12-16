# Migrating from 2.x

Version 3 requires Julia 1.10 or later. Define one `Study` with an explicit observation model for individual policies or a census. Input dates remain inclusive.

| In 2.x | In 3.x |
|:---|:---|
| `AnniversaryCalendar(p, c)` | `Split(Anniversary(p), Calendar(c))` |
| `AnniversaryCalendar(p, nothing)` or `AnniversaryCalendar(nothing, c)` | `Anniversary(p)` or `Calendar(c)` |
| Study window and partial flags on `exposure` | Pass them to `Study(schedule, model; ...)` |
| `exposure(basis, issue, stop, continued_exposure)` | `exposure(study, issue, stop; event = is_target)` |
| Inclusive `r.to` | `r.until - Day(1)` |
| `Dates.value(r.to - r.from) + 1` | `Dates.value(r.until - r.from)` |
| `r.policy_timestep` | `r.policy_year` for years, or `policy_step(period, issue, r.from)` for other policy periods |

## Which exits count?

In `exposure`, set `event = true` for the target decrement. The default, `event = false`, gives `actual = 0` and stops exposure at exit.

- `AnnualProbability()` and `IntervalProbability()` continue exposure through the interval. Supply an annual probability or the row's probability, respectively.
- `EventIntensity()` counts through the exit day.

## Changes to exposure totals

In 2.0.2, continued exposure could run past study end. A policy's first interval also counted in full, even if the policy lapsed or the study ended partway through it. Version 3 applies the exit rule from the start and caps exposure at `study_end`.

### Excluding the last partial interval

Both partial flags still default to `true`. If you set `right_partials = false` in 2.x, check your results, because it now treats every policy alike. It drops any interval scheduled to end after `study_end`.

In 2.0.2 it dropped that interval only when the policy ended during the study and its exposure was continued, as you would do for a death. Suppose three policies were issued January 1, 2024 and the study ends June 30, 2025. Here is the 2025 exposure each one contributes with `right_partials = false`.

| Policy | 2.0.2 | 3.0 |
|:---|:---|:---|
| Death on March 31, 2025, with continued exposure | None | None |
| Lapse on March 31, 2025 | January 1 to March 31 | None |
| Still in force | January 1 to June 30 | None |

In 2.0.2 the death dropped out while the other two policies kept their exposure, so A/E was too low. If the interval was the policy's first, 2.0.2 raised a `BoundsError`. Version 3 returns no rows for that policy.

### A death in 3.0

For a death, this replaces `exposure(ExperienceAnalysis.Anniversary(Year(1)), issue, stop, true; study_end = cutoff)`.

```@example migration
using Dates, DataFrames, ExperienceAnalysis

study = Study(
    Anniversary(Year(1)),
    AnnualProbability();
    study_end = Date(2025, 6, 30),
)
r = only(exposure(study, Date(2025, 1, 1), Date(2025, 3, 31); event = true))
@assert r.actual == 1 && r.until == Date(2025, 7, 1) # hide

# The 2.x fields, from a 3.x row
(from = r.from, to = r.until - Day(1), policy_timestep = r.policy_year)
```

Put a vector of flags in the census column `event`. Output rows retain census columns, so rename any called `from`, `until`, `policy_year`, `exposure`, `actual`, `model` or `expected`.

```@example migration
census = DataFrame(
    issue_date = [Date(2025, 1, 1), Date(2025, 1, 1)],
    end_date = [Date(2025, 3, 31), Date(2025, 3, 31)],
    event = [true, false],
)
rows = exposure_table(study, census)

@assert rows[1].until == r.until && rows[2].until == Date(2025, 4, 1) # hide
select(DataFrame(rows), :end_date, :event, :from, :until, :actual)
```
