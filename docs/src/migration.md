# Migrating from 2.x

Version 3 requires Julia 1.10 or later. Choose an observation model explicitly, then reuse the same study for individual policies and census tables. Dates in the census and study window remain inclusive.

| In 2.x | In 3.x |
|:---|:---|
| `AnniversaryCalendar(p, c)` | `Split(Anniversary(p), Calendar(c))` |
| `AnniversaryCalendar(p, nothing)` or `AnniversaryCalendar(nothing, c)` | `Anniversary(p)` or `Calendar(c)` |
| Study window and partial flags on `exposure` | Pass them to `Study(schedule, model; ...)` |
| `exposure(basis, issue, stop, continued_exposure)` | `exposure(study, issue, stop; event=is_target)` |
| Inclusive `r.to` | `r.until - Day(1)` |
| `Dates.value(r.to - r.from) + 1` | `Dates.value(r.until - r.from)` |
| `r.policy_timestep` | `r.policy_year` for years, or `policy_step(period, issue, r.from)` for other policy periods |

Choose `AnnualProbability()` to continue target events through the current interval. `IntervalProbability()` does the same, but takes the probability for each row in place of an annual probability. Choose `EventIntensity()` to stop at the recorded exit date. Identify the target event in each model so that `actual` counts it. The other exits always stop on their recorded date. Study end caps every interval, including continued events. Disabling right partials excludes an incomplete period for every outcome.

For example, suppose you used `exposure(ExperienceAnalysis.Anniversary(Year(1)), issue, stop, true; study_end=cutoff)` for a death.

```@example migration
using Dates, ExperienceAnalysis
issue, stop, cutoff = Date(2025), Date(2025, 3, 31), Date(2025, 6, 30)
study = Study(Anniversary(Year(1)), AnnualProbability(); study_end=cutoff)
r = only(exposure(study, issue, stop; event=true))
@assert r.actual == 1 && r.until == Date(2025, 7, 1)
(from=r.from, to=r.until - Day(1), policy_timestep=r.policy_year)
```

For a vector of event flags, use a census column. The original columns stay on each row. Rename any that conflict with `from`, `until`, `policy_year`, `exposure`, `actual`, `model` or `expected`.

```@example migration
census = (issue_date=[issue, issue], end_date=[stop, stop], event=[true, false])
rows = exposure_table(study, census)
@assert rows[1].until == r.until && rows[2].until == stop + Day(1)
rows
```
