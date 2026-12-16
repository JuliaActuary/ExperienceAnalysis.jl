# Migrating from 2.x

Version 3 requires Julia 1.10 or later. Choose an observation model explicitly, then reuse the same study for individual policies and census tables. Dates in the census and study window remain inclusive.

| In 2.x | In 3.x |
|:---|:---|
| `AnniversaryCalendar(p, c)` | `Split(Anniversary(p), Calendar(c))` |
| `AnniversaryCalendar(p, nothing)` or `AnniversaryCalendar(nothing, c)` | `Anniversary(p)` or `Calendar(c)` |
| Study window and partial flags on `exposure` | Pass them to `Study(schedule, model; ...)` |
| `exposure(basis, issue, stop, continued_exposure)` | `exposure(study, issue, stop; event = is_target)` |
| Inclusive `r.to` | `r.until - Day(1)` |
| `Dates.value(r.to - r.from) + 1` | `Dates.value(r.until - r.from)` |
| `r.policy_timestep` | `r.policy_year` for years, or `policy_step(period, issue, r.from)` for other policy periods |

Choose `AnnualProbability()` to continue target events through the current interval. `IntervalProbability()` does the same, but takes the probability for each row in place of an annual probability. Choose `EventIntensity()` to stop at the recorded exit date. Identify the target event in each model so that `actual` counts it. The other exits always stop on their recorded date. Study end caps every interval, including continued events. Disabling right partials excludes an incomplete period for every outcome.

Totals can change when you move from 2.x. In 2.0.2, continued exposure could run past the study end. A policy that ended in its first interval got the whole interval, even without continued exposure. Version 3 stops in both cases.

For example, suppose you used `exposure(ExperienceAnalysis.Anniversary(Year(1)), issue, stop, true; study_end = cutoff)` for a death.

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

For a vector of event flags, use a census column. The original columns stay on each row. Rename any that conflict with `from`, `until`, `policy_year`, `exposure`, `actual`, `model` or `expected`.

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
