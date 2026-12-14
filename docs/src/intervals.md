# Exposure conventions

## Choose the boundaries

| Basis | Boundaries | Timestep |
|---|---|---|
| `Anniversary(Year(1))` | Policy anniversaries | Policy year from issue |
| `Calendar(Month(3))` | Calendar quarters | `nothing` |
| `AnniversaryCalendar(Year(1), Year(1))` | Policy anniversaries and January 1 | Policy year from issue |

Qualify constructors with `ExperienceAnalysis.`. All dates are inclusive. Period lengths must be positive. The policy schedule stays anchored to issue. Monthly anniversaries from January 31 return to March 31 after February. February 29 maps to February 28 in common years and returns to February 29 in leap years.

```@example intervals
using Dates, ExperienceAnalysis
basis = ExperienceAnalysis.AnniversaryCalendar(Year(1), Year(1))
issue, stop = Date(2023, 7, 1), Date(2024, 2, 10)
exposure(basis, issue, stop)
```

## Continuation and partials

The fourth positional argument to `exposure` defaults to false and broadcasts alongside issue and termination dates. When true, an event observed within the study receives exposure to the next boundary, even if it falls beyond study end. A future event always stops contributing at study end. With a combined basis, continuation ends at the earlier of the calendar and policy boundaries.

```@example intervals
continued = exposure(basis, issue, stop, true; study_end=Date(2024, 3, 31))
@assert last(continued).to == Date(2024, 6, 30)
exposure.(basis, [issue, issue], [stop, stop], [true, false])
```

- `left_partials=false` drops a period truncated by study start. A period starting on a boundary stays.
- `right_partials=false` drops a period cut short by study end or extended beyond it by continuation. A noncontinued termination on or before study end stays.
- No overlap, or exclusion of every interval, returns an empty collection.

```@example intervals
cutoff = Date(2024, 1, 31)
@assert last(exposure(basis, issue, stop, true; study_end=cutoff)).to == cutoff
exposure(basis, issue, stop; study_end=cutoff, right_partials=false)
```

## Fractions and split intervals

The default fraction uses actual days in each policy year for anniversary and combined bases. A pure calendar basis uses actual days in each calendar year. Override with a row callback such as `fraction=r -> (Dates.value(r.to - r.from) + 1) / 365.25`.

A person must still be exposed when entering each interval. If a full interval has conditional event probabilities of 0.10 and 0.20 in successive pieces, the probability from the original start is `0.10 + 0.90 * 0.20 = 0.28`. A study of observed intervals instead uses only the actual survivors entering the second piece. Changing the basis can therefore change both event continuation and aggregate expected events.

## Changes from 2.0.2

First intervals now respect termination and study end. Excluding the only partial interval returns an empty vector. An event after the study no longer suppresses intervening anniversaries. Late entry skips elapsed periods while preserving the original policy timestep. Review previously calculated results for these cases and for month-end policies.

See the Society of Actuaries' [Experience Study Calculations](https://www.soa.org/globalassets/assets/files/research/experience-study-calculations.pdf).
