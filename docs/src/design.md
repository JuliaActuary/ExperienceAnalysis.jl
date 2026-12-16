# Design and internals

An insured dies on March 1 in a study covering the calendar year. Should exposure stop on March 1 or December 31? Either answer can give the right A/E. It depends on whether we're measuring time at risk or asking who died during the year.

**Mathematics** requires the event count, expected deaths and likelihood to describe the same observation. **Actuarial conventions** determine, for example, how much of a year the days from January 1 through March 1 represent. **Engineering choices** determine how often we calculate that fraction and what we store. A maintainer can change the last of these without changing the study results.

## Purpose and scope

ExperienceAnalysis turns periods at risk into observations that an actuary can summarize or use to fit a model. A census row describes one continuous period. For mortality, it might run from issue to death or lapse. For disability recovery it might start at disability and end at recovery or exhaustion of benefits. The analyst identifies the target exit. The same code can then split either period into rows.

A withdrawal has a different role. A policy can have several withdrawals and remain in force. Matching transactions to time at risk lets us measure their frequency without treating each withdrawal as the end of coverage.

For expected events we need one rate per row. A function can look up a rate in MortalityTables or a company table, or calculate it from a formula. LifeContingencies can value benefits on the same assumptions. Discounting cash flows belongs in FinanceCore. None of those packages needs to be a dependency here.

## Architecture and data flow

```@setup design
using ExperienceAnalysis
include(pkgdir(ExperienceAnalysis, "docs", "figures.jl"))
```

```@example design
architecture_figure() # hide
```

The observation row is where the date calculations end and the statistics begin. A `Study` holds the rules and no census data. For each coverage period, [`exposure`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/exposure.jl) finds the scheduled interval, applies the study dates and partial interval rules, then measures exposure under the chosen model and day count. [`exposure_table`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/studies.jl) adds the census columns and, if requested, calculates expected events.

Three pieces of information are worth carrying even when the first calculation is only an A/E.

- **Dates** let us match transactions and look up a rate that changes on January 1. Two rows with the same exposure can need different rates.
- **Census columns** let an analyst regroup the results or fit a model with new risk factors without splitting the policies again. The cost is a wider table.
- **The model** tells the likelihood how to interpret `actual`. The March death gives `actual = 1` either way. The model tells us whether to use a probability or an intensity. It has no fields, so a row of known type needs no extra storage for it.

[Summaries](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/summaries.jl) and [credibility](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/credibility.jl) use totals. [Likelihoods and the Gamma update](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/bayesian.jl) can also use totals when those totals retain all the information about the parameter. [Transaction matching](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/transactions.jl) needs individual dates. A new schedule works with all these calculations because none needs to know how the rows were built.

## Mathematical invariants

A useful way to test a change is to run the same policies twice, once with an extra boundary. Which results should agree? The answer depends on whether we observed the same days and learned anything new about the event.

| Property | Assumptions or limits | Test |
|:---|:---|:---|
| `Split` ignores order, grouping and repeated boundaries | Fixed schedules for one policy | [Split schedules](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl) |
| Consecutive rows meet without overlap | One coverage period, including entry partway through an interval | [Split schedules](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl), [Late entry agrees with clipping the original schedule](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/boundaries.jl) |
| Exposure adds across a split | Same days and an additive day count | [Split schedules](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl), [Limits of 30/360 day counts](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/studies.jl) |
| A policy year still counts as one year across January 1 | `ActualActualPolicy()` | [Year fractions are independent of the schedule](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl) |
| Conditional survival probabilities multiply to the original survival probability | One survival curve over a fixed period | [Conditional survival composes over a fixed window](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl), [Split rows recover the annual rate](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/interval_probability.jl) |
| The intensity likelihood stays the same | Same intensity, event and total time at risk | [Split schedules](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl) |
| The binary likelihood agrees for a survivor but can change for a death | One survival curve over the same period. A split can narrow the time of death. | [Conditional survival composes over a fixed window](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl), [Splitting a row changes a binary observation, not an intensity](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl) |
| Batches can be added in any order | Disjoint data, consistent models, expectations, weights and units, up to rounding | [Pool observations before inference](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl) |
| Totals give the same likelihood as rows | Unweighted `EventIntensity()` rows with one common intensity | [Pool observations before inference](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl) |
| Excluding the last partial interval treats all outcomes alike | Eligibility uses the scheduled end | [Study-end eligibility is independent of outcome](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/experience_machine.jl) |

### Boundaries and days at risk

For a given policy, let ``B`` be the schedule's set of boundary dates. For date ``d``, `_bounds` finds the most recent boundary on or before that date and the next one.

```math
\mathrm{left}(d) = \max\{b \in B : b \le d\}, \qquad \mathrm{right}(d) = \min\{b \in B : b > d\}
```

For the union of several schedules, the latest left boundary and the earliest right boundary enclose the date. This is why `Split` can combine schedules in any order. Repeating a boundary or adding an empty `Cutpoints` contributes no new date. `Split(a, a)` and `a` are different Julia objects that produce identical rows. For `Cutpoints` alone, the first interval can start at issue and the last has no scheduled end.

```@example design
using Dates, DataFrames, ExperienceAnalysis

anniversaries = Anniversary(Year(1))
quarters = Calendar(Quarter(1))
change = Cutpoints([Date(2024, 3, 7)])

function row_starts(schedule)
    study = Study(schedule, EventIntensity(); study_end = Date(2024, 12, 31))
    return [r.from for r in exposure(study, Date(2023, 7, 1), missing)]
end

separate = union(
    row_starts(anniversaries),
    row_starts(quarters),
    row_starts(change),
)
row_starts(Split(anniversaries, quarters, change)) == sort(separate)
```

A row includes `from` and excludes `until`. Starting the next row at `until` counts each day once. A transaction on that date belongs to the later row, and a terminating event can contribute at most one to `actual` across the rows. Dropping a partial interval removes a whole row. Separate census records can still overlap. [Transaction matching](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/studies.jl) checks for overlap within a policy ID because two matches would make the assignment ambiguous.

The days determine the exposure only after we choose a day count ``Y``. A split preserves exposure if we count the same days and the day count is additive.

```math
Y(a, c) = Y(a, b) + Y(b, c) \qquad \text{for } a \le b \le c.
```

The default counts each day as one divided by the length of its policy year. Summing those fractions in either order gives the same result up to rounding. `Thirty360()` can count January as 30 days in one row and 31 when split at January 31. Even an additive convention gives different totals if a split shortens the exposure credited to a death. See [What survives a split?](intervals.md#What-survives-a-split?).

### Survival and expected events

Let ``p_i`` be the probability of the event in row ``i`` given survival to its start. By conditioning successively, survival through the last row has probability

```math
\prod_i (1 - p_i).
```

For `AnnualProbability()` with a common ``q`` and additive exposure, ``(1-q)^{t_1} (1-q)^{t_2} = (1-q)^{t_1 + t_2}``. For `IntervalProbability()` the caller must supply conditional probabilities consistent with the same survival curve. No check on an individual row can establish that.

With 10% mortality in each half year the two probabilities sum to 0.20, but annual mortality is 0.19. Of 100 lives, we expect 10 deaths and 90 survivors at midyear. Only survivors enter the second half, so we expect `100 * 0.1 + 90 * 0.1 = 19` deaths altogether. Summing expected events works because the rows themselves tell us who was still at risk.

### Time at risk and the likelihood

For intensity ``m(s)`` and time at risk ``t``, let ``y = 1`` for an event at the end of observation and 0 otherwise. The log likelihood is

```math
y \log m(t) - \int_0^t m(s)\, ds.
```

Splitting the integral gives the same total, and only the final row can contribute the event term. `EventIntensity()` uses a constant intensity within a row, giving ``y \log m - m t``. A new boundary preserves that likelihood if the intensity and total time at risk stay the same. To represent a change in intensity, split at the change or integrate the hazard as in [Model each policy from issue](inception.md).

### What to keep when pooling batches

`_contribution` converts each row to counts, sums and flags. Adding the totals and combining the flags gives the same result whether we process a census together or in disjoint batches. An empty batch adds zero. Floating-point sums can differ in the last digits, hence `≈` in the tests.

```@example design
census = DataFrame(
    issue_date = [Date(2021, 3, 1), Date(2022, 7, 1), Date(2023, 1, 1)],
    end_date = [missing, Date(2024, 3, 15), missing],
    event = [false, true, false],
)
study = Study(anniversaries, EventIntensity(); study_end = Date(2024, 12, 31))

batch_totals(batch) = experience_totals(exposure_table(study, batch))
by_batch = sum(batch_totals, Iterators.partition(eachrow(census), 2))

@assert by_batch.events == batch_totals(census).events == 1 # hide
by_batch.exposure ≈ batch_totals(census).exposure
```

Calculate rates, A/E, confidence intervals and credibility after pooling. Adding two `ExperienceTotals` rejects different models, a mixture of counts and amounts, or expectations in only one nonempty batch. The caller must still ensure consistent units and weighting. One flag records an event with zero expected events. Even if other rows bring the total above zero, no finite multiplier on that baseline could explain the event.

For a common intensity ``m`` the log likelihood simplifies to

```math
\sum_i (y_i \log m - m t_i) = D \log m - m E,
```

where ``D`` counts events and ``E`` measures exposure in years. For a common multiplier ``k`` on known intensities, replace ``m`` with ``k`` and ``E`` with total expected events. The omitted term is independent of ``k``. This gives the two offsets in `gamma_posterior`. For rates that vary with covariates, keep the rows. The totals have lost the association between each event and its risk factors.

### Splitting changes a binary observation

A death under `AnnualProbability()` contributes ``\log(1 - (1 - q)^{t_i})``. Knowing the sum of the lengths does not generally tell us the length of the row containing the death. This is why `study_loglikelihood` rejects totals from probability models.

Take two policies issued January 1, 2024. One insured dies on March 1 and the other survives the year. July 2 divides this leap year into equal halves.

```@example design
lives = DataFrame(
    issue_date = [Date(2024, 1, 1), Date(2024, 1, 1)],
    end_date = [Date(2024, 3, 1), Date(2024, 12, 31)],
    event = [true, false],
)
half_years = Split(anniversaries, Cutpoints([Date(2024, 7, 2)]))

function observe(name, schedule, model)
    rows = exposure_table(Study(schedule, model), lives)
    return (
        schedule = name,
        model = model,
        exposure = experience_totals(rows).exposure,
        loglikelihood = study_loglikelihood(0.19, rows),
    )
end

DataFrame([
    observe("One year", anniversaries, EventIntensity()),
    observe("Half years", half_years, EventIntensity()),
    observe("One year", anniversaries, AnnualProbability()),
    observe("Half years", half_years, AnnualProbability()),
])
```

Under the intensity model both schedules record the same time at risk. Under the annual probability model the survivor contributes the same probability, 0.81, either way. The death contributes 0.19 for the whole year or 0.10 for the first half. The split tells us when the death occurred more precisely. Compare fitted models on the same observations.

## Actuarial and statistical decisions

### One type sets the event rule, the expected events and the likelihood

The [2.x continuation flag](migration.md) let users choose exposure independently of the rate calculation. A mismatch can bias A/E without producing an obvious error. In 3.0 the observation model selects `_until`, `_expected` and `_logterm` together. The two probability models share `_until` because they observe the same event over the same interval.

Consider a full year with annual mortality ``q``, a constant force and no other exits. The probability model credits the full year to everyone, so average actual and expected deaths both equal ``q`` per life. Suppose we stopped at the exact time of death but still used ``1 - (1 - q)^t``. Among those who die, the cumulative probability at death is uniform from 0 to ``q``. They would contribute only ``q/2`` on average. Across all lives, expected deaths would fall to ``q(1 - q/2)`` per life and A/E would approach

```math
\frac{q}{q\,(1 - q/2)} = \frac{1}{1 - q/2},
```

or 1.18 at ``q = 0.3``. For an intensity the argument runs the other way. Average events equal ``E\left[\int_0^{T} m\, ds\right]`` for time at risk ``T``. Continuing exposure after death would inflate the integral and depress A/E.

Both probability models cap exposure at study end or an earlier scheduled boundary. With competing lapses, the interval credited after death could include time after a potential lapse, so the probability calculation is [approximate](statistics.md#Points-to-check). The SOA and ILEC convention continues a death to the next anniversary and uses `q * exposure`. It gives the right expected deaths under Balducci but can credit time beyond observation. The [published comparison](statistics.md#Events-in-a-partial-policy-year) explains why our rows differ.

### Decide eligibility before counting events

Consider 100 policies observed for 18 months with annual mortality 0.19 under a constant force. We expect 19 deaths in year one and 10% of the remaining 81, or 8.1, in the next half year. If we kept the partial rows for deaths alone, we would count 27.1 deaths against 19 plus `8.1 * 0.1 = 0.81` expected. A/E would be 1.37.

With `right_partials = false`, `exposure` compares the scheduled boundary with the study horizon before calling `_until`. All second-year rows drop out, even for earlier deaths and lapses. That leaves 19 deaths on average against 19 expected. [The million-policy simulation](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/experience_machine.jl) separately checks that overall A/E stays close to 1 across a leap cycle under three schedules.

### Dates and the length of a year

Administration records include the last day of coverage. `_after` converts that day and the inclusive study end to exclusive bounds once. Keep that conversion there to avoid shifting an event by a day.

Anniversaries must retain the original day of issue. Starting January 31, adding a month to the February anniversary would give March 29 in 2024. Counting months from issue gives March 31.

```@example design
issue = Date(2024, 1, 31)

from_issue = [issue + Month(n) for n in 1:4]
step_by_step = accumulate((date, _) -> date + Month(1), 1:4; init = issue)

@assert from_issue[2] == Date(2024, 3, 31) && step_by_step[2] == Date(2024, 3, 29) # hide
DataFrame(; month = 1:4, from_issue, step_by_step)
```

The schedule chooses dates. The day count assigns years to those dates. Keeping them separate lets us report by calendar year while giving a full policy year exposure 1, whether it has 365 or 366 days. Then `1 - (1 - q)^1 = q` even in a leap year. A fixed denominator of 365.25 would lose that property.

### Why a constant force

Given the annual rate, `AnnualProbability()` needs only the length of the row. If survival depends on length alone and survival probabilities multiply over adjacent intervals, then

```math
S(s + t) = S(s)\, S(t).
```

For a positive survival function with ``S(0)=1`` this gives ``S(t) = e^{-mt}``. A constant force follows from those requirements. Whether it fits actual mortality is a [separate question](statistics.md#Why-a-constant-force).

Version 3.0 also supports `IntervalProbability()`. The caller uses dates to compute the probability between fractions ``s`` and ``t`` of a policy year, conditional on survival to ``s``.

| Assumption | Probability of death from time ``s`` to ``t`` of the policy year |
|:---|:---|
| Constant force | ``1 - (1 - q)^{t - s}`` |
| Uniform deaths | ``\dfrac{(t - s)\,q}{1 - s\,q}`` |
| Balducci | ``\dfrac{(t - s)\,q}{1 - (1 - t)\,q}`` |

MortalityTables and LifeContingencies already share the within-year assumptions. Passing one probability avoids maintaining a second implementation and works just as well for lapses. See the [worked comparison](within_year.md) and [tests of all three formulas](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/interval_probability.jl).

### Which inferences survive aggregation?

The summary calls `actual / exposure` a `rate`. For unweighted events under one common intensity, `events / exposure` estimates ``m``, which can exceed 1. With partial years it generally takes a separate fit to estimate annual probability ``q``. Under a constant force `1 - exp(-m)` converts the intensity to that probability. A/E uses `actual / expected` instead.

For independent policies with amounts ``w_i`` and event indicators ``A_i``, the variance of total claims is

```math
\sum_i w_i^2 \operatorname{Var}(A_i).
```

Summing ``w_i A_i`` discards the squared weights needed for this variance. Treating dollars as Poisson counts would give different confidence limits on A/E if we switched to thousands of dollars. Weighted totals therefore rule out Poisson intervals, limited fluctuation credibility, the likelihood and the Gamma update. Bühlmann–Straub still works with `k` in the same units as weighted exposure.

The [Gamma update](bayesian.md) adds events to the prior shape and the chosen offset to the prior rate. The code checks for unweighted intensity observations. The analyst must justify independent lives, noninformative censoring and one common intensity or baseline multiplier per group. For partial pooling, use the row likelihood in a [custom model](turing.md).

## Julia implementation

### Where the time goes

The measurements below separate building the table from using it. A sampler can evaluate the same observations thousands of times. Building the table once took 248 ms. Each evaluation of the likelihood took 1.0 ms from rows or 6 ns from totals, with no allocations in either benchmark.

`Study` carries the schedule, model and day count as type parameters, so Julia can specialize `exposure` for their combination. For late entry, `_step` finds the anniversary interval directly. A 1950 issue entering in 2025 skips 900 monthly steps. Its 2025 rows cost the same to build in this benchmark as those for a 2024 issue.

`exposure_table` first converts the census to columns. That gives [rows with and without end dates](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/studies.jl) a common type. Erasing the concrete type made `experience_totals` about 35 times slower. A vector of named tuples also satisfies [Tables.jl](https://tables.juliadata.org/stable/), so users who load DataFrames can call `DataFrame(rows)` without adding a dependency to ExperienceAnalysis.

Functions supplied as `event`, `expected`, `by`, `weight` or a rate often pass through several methods. Julia can skip specialization when a method only forwards a function. An explicit type parameter such as `rate::F` with `where {F}` requests specialization. Benchmark the whole loop before removing one.

### Numbers in the likelihood

Expected events in the table are data stored as `Float64`. Parameters passed to `_logterm` keep their number type so automatic differentiation can carry derivatives through the calculation. Turing stays in a separate example project. [Its checks](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/examples/turing/checks.jl) compare likelihoods and gradients with known answers.

Out-of-range proposals give `-Inf` so a sampler can reject them. For very small `q`, direct evaluation of `log(1 - (1 - q)^t)` can lose the probability entirely. `log1p` and `log1mexp` preserve it even in the [test with `q = 1e-20`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/bayesian.jl).

### Measurements

These are median times on an Apple M4 with Julia 1.13.4. The study has 100,000 policies and 1,084,231 rows.

| Operation | Time | Memory |
|:---|---:|---:|
| `exposure_table` | 248 ms | 588 MiB |
| `study_loglikelihood` from rows | 1.0 ms | 0 |
| `study_loglikelihood` from totals | 6 ns | 0 |
| `experience_totals`, one concrete row type | 1.0 ms | 0 |
| `experience_totals`, unknown row type | 35 ms | 66 MiB |
| `exposure`, monthly rows in 2025, issued 2024 | 1.7 μs | 2 KiB |
| `exposure`, monthly rows in 2025, issued 1950 | 1.7 μs | 2 KiB |
| `exposure`, monthly rows since 1950 | 126 μs | 96 KiB |

To repeat the measurements, run the following with BenchmarkTools.

```julia
using BenchmarkTools, Dates, ExperienceAnalysis, Random

rng = Xoshiro(1)
function random_policy(i)
    issue = Date(2010) + Day(rand(rng, 0:5000))
    last_day = issue + Day(rand(rng, 0:6000))
    return (
        policy_id = i,
        issue_date = issue,
        end_date = last_day,
        event = isodd(i),
    )
end
policies = [random_policy(i) for i in 1:100_000]

study = Study(
    Split(Anniversary(Year(1)), Calendar(Year(1))),
    EventIntensity();
    study_start = Date(2015, 1, 1),
    study_end = Date(2025, 12, 31),
)
rows = exposure_table(study, policies; expected = 0.01)
totals = experience_totals(rows)
untyped = Vector{NamedTuple}(rows)

@benchmark exposure_table($study, $policies; expected = 0.01)
@benchmark study_loglikelihood(0.01, $rows)
@benchmark study_loglikelihood($(Ref(0.01))[], $totals)
@benchmark experience_totals($rows)
@benchmark experience_totals($untyped)

function monthly(start)
    return Study(
        Anniversary(Month(1)),
        EventIntensity();
        study_start = start,
        study_end = Date(2025, 12, 31),
    )
end
late_entry, full_history = monthly(Date(2025, 1, 1)), monthly(typemin(Date))

@benchmark exposure($late_entry, $(Date(2024, 1, 1)), missing)
@benchmark exposure($late_entry, $(Date(1950, 1, 1)), missing)
@benchmark exposure($full_history, $(Date(1950, 1, 1)), missing)
```

## How to extend the package

### Public interfaces

Start with the exported names in the [API reference](api.md). Most new statistics can read the rows directly. For a day count, [define a convention](intervals.md#Define-a-convention) with `DayCount` and `yearfrac`. Test a full year, a leap year and a split period. Document any failure of additivity. A nonpositive or nonfinite exposure raises a `DomainError`.

Breaking changes to the public API require a major release. The abstract types `Schedule` and `ObservationModel`, names beginning with `_` and the fields of `ExperienceTotals` are internal. These details can change in any release.

### A schedule

To add a fiscal year, define a subtype of `Schedule` and one method. Given a date, `_bounds` returns the start of its fiscal year and the start of the next one. The existing code handles policy anniversaries, study dates and partial intervals.

```@example design
struct FiscalYear <: ExperienceAnalysis.Schedule
    first_month::Int
end

function ExperienceAnalysis._bounds(s::FiscalYear, issue, date)
    started = month(date) >= s.first_month
    left = Date(started ? year(date) : year(date) - 1, s.first_month)
    return left, left + Year(1)
end

fiscal = Split(anniversaries, FiscalYear(4))
fiscal_study = Study(fiscal, EventIntensity(); study_end = Date(2024, 12, 31))
fiscal_rows = exposure(fiscal_study, Date(2023, 7, 1), missing)

@assert [r.from for r in fiscal_rows] == [Date(2023, 7, 1), Date(2024, 4, 1), Date(2024, 7, 1)] # hide
select(DataFrame(fiscal_rows), :from, :until, :policy_year, :exposure)
```

Check `left <= date < right` for every date on or after issue. All dates in an interval must give the same bounds regardless of outcome or study dates. Find them directly and use `typemax(Date)` for an open right end. Add cases to "Split schedules" and "Late entry agrees with clipping the original schedule".

### An observation model

Specify the rate units, valid range, event rule and likelihood together. Work out what a split reveals and whether totals suffice before writing methods.

1. In `src/exposure.jl` define a subtype of `ObservationModel` and its `_until` method. Include it in `_BinaryModel` only for a binary outcome with exposure through the interval end.
2. Implement `_expected` and range checks in `src/studies.jl`. In `src/bayesian.jl` implement `_logterm` for generic numeric types and review `_require_intensity`.
3. In `src/summaries.jl` update the `model` field of `ExperienceTotals` and check the limit on `actual` in `_contribution`. Decide which totals and count intervals are valid.
4. Review transaction matching in `src/transactions.jl`. Rows carrying a model currently require `EventIntensity()`. Export the new type in [`src/ExperienceAnalysis.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/ExperienceAnalysis.jl).

Use [the interval probability tests](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/interval_probability.jl) as a pattern for agreement with an existing model, split rows, endpoints, known answers and invalid uses.

### Summaries and credibility

For grouped statistics, `_aggregate` keeps one running total per group in order of first appearance. Accumulate quantities that can be added across batches and form ratios at the end.

A new credibility method needs a type and `credibility(method, volume)` returning a weight from 0 to 1. Extend the keyword type in `experience_summary`. In `_summary` choose the volume and decide whether amounts qualify. Limited fluctuation uses counts and Bühlmann–Straub uses exposure. [Published examples](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/published.jl) from the SOA, IAI and Gerber provide independent checks.

## Alternatives considered

A tuple of schedules in `Study` would require separate handling wherever a single schedule works. Making `Split` a schedule lets us nest it. We chose the name over `refine`, which suggests improvement, and `union`, which can suggest merging intervals. Similarly, using DayCounts.jl in place of a `(from, until) -> years` callback gives users named, tested conventions.

We also considered approximating binary likelihoods from totals. Two studies can have the same number of deaths and exposure years but different lengths of the intervals containing the deaths. A shortcut using totals for both would silently assign them the same binary likelihood.

### Possible future work

These are open questions with no planned interface.

- **SOA and ILEC exposure.** Matching published cells would require a different continuation rule. Balducci probabilities alone still leave deaths capped at study end. What likelihood would accompany the rule?
- **Varying intensity.** Could other studies reuse the integrated hazard calculation in the [inception example](inception.md)?
- **Uncertainty by amount.** What additional sums, including squared amounts, would support an approximate variance for A/E?

## Checklist for a change

- Is the change a mathematical requirement, an actuarial convention or an implementation choice? Does a mortality-specific assumption belong in the rate function?
- Does eligibility still ignore the outcome? Does `_after` handle the last day exactly once?
- When the assumed rate is right, do actual and expected events agree on average? Check a known answer or a published example.
- Which [invariants](#Mathematical-invariants) apply to a split or late entry? Would the named tests catch a regression?
- Can we pool disjoint batches? Do we reject insufficient totals and distinguish amounts from counts?
- Do rows retain a concrete type and parameters retain their derivatives? Check `examples/turing/checks.jl` and measure performance before and after any optimization.
