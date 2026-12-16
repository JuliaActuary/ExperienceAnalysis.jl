# Design and internals

This page explains why ExperienceAnalysis is built the way it is. It is for a person who will change the package. You need to know actuarial science, but you do not need to know this code. To learn how to use the package, start with the [overview](index.md). For each function, see the [API reference](api.md).

Every decision on this page is one of three kinds:

- A **requirement** follows from the mathematics. If you break it, results are wrong.
- A **convention** is an actuarial choice. Another choice can also be valid, but it changes results.
- An **engineering choice** affects speed, memory or the shape of the code. You can change it if the results stay the same.

| Decision | Kind |
|:---|:---|
| Each exposed day belongs to exactly one row | Requirement |
| Whether a row is in the study does not depend on the outcome | Requirement |
| The event rule, the expected events and the likelihood of a model agree | Requirement |
| Totals reject mixed models, and counts mixed with amounts | Requirement |
| Census dates include the last day | Convention |
| Anniversaries are counted from the issue date | Convention |
| A complete policy year has an exposure of 1 | Convention |
| The force is constant within a row, unless you choose otherwise | Convention |
| No exposure counts after the study end, for deaths too | Convention |
| Rows are named tuples of one concrete type | Engineering choice |
| The interval that contains a date is calculated directly | Engineering choice |
| Turing and MortalityTables are not dependencies | Engineering choice |

## Purpose and scope

### Five separate questions

An experience study answers five questions. Each one has its own place in the code:

| Question | Answered by |
|:---|:---|
| Where does each observation start and end? | A schedule and the study dates |
| How is an event observed? | An observation model |
| How much exposure counts, and how many events are expected? | A day count, `exposure` and `exposure_table` |
| What do the rows add up to? | `experience_totals` and `experience_summary` |
| What do the data say about the rate? | `study_loglikelihood`, `gamma_posterior` and the credibility methods |

The questions are separate because users change the answers separately. A study of lapses by month and a study of deaths by calendar year have different schedules, but the same arithmetic. The order matters too. Each step uses only the results of the steps before it.

### Not only mortality

The core code never mentions death. A policy has a start, an end and a target event that either happened or did not. The same record describes many studies:

| Study | Start of the record | Target event | Other exits |
|:---|:---|:---|:---|
| Mortality | Issue | Death | Lapse, maturity |
| Lapse | Issue | Lapse | Death, maturity |
| Disability incidence | Issue | Disability | Death, lapse |
| Disability recovery | Date of disability | Recovery | Death, end of benefits |

In each case, a life is observed until the event or until something else stops the observation. The mathematics is the same. An assumption that is true only for mortality does not belong in the core.

Events that can repeat, such as withdrawals, do not end a record. `transaction_summary` counts them against the same rows.

### Neighboring packages

| Package | Owns | How a study uses it |
|:---|:---|:---|
| MortalityTables | Rates by age and duration, and the assumptions for part of a year | Your function looks up a rate for each row |
| LifeContingencies | Values of life insurance and annuities | It uses the same assumptions, so results can be compared |
| FinanceCore | Cash flows, interest rates and present values | Not used: a study does not discount |

ExperienceAnalysis depends on none of them. It needs one number for each row, and that number can come from a published table, a company table or a formula. A function that returns a number is a smaller agreement between packages than a shared type. It works for lapse and disability rates too. Only the documentation uses MortalityTables and LifeContingencies.

## Architecture and data flow

```@setup design
using ExperienceAnalysis
include(pkgdir(ExperienceAnalysis, "docs", "figures.jl"))
```

```@example design
architecture_figure() # hide
```

The rows are the center of the design. The code above them knows about dates and policies. The code below them knows only about rows. You can add a schedule without changing any statistics, and you can add a statistic without reading any date code.

| Layer | What it owns | What it keeps for later steps |
|:---|:---|:---|
| Schedule | The dates where rows start | Nothing. It answers one question about one date. |
| Observation model | Where exposure stops after an event, the expected events and the likelihood | Its own type, stored in each row |
| Day count | The change from days to years | Nothing |
| `Study` | One choice of each, plus the study dates and the rules for partial intervals | All of it. A `Study` holds no data. |
| `exposure` | The rows of one policy | Dates, policy year, exposure, `actual` and `model` |
| `exposure_table` | Census columns and expected events | Every census column |
| `experience_totals` | Sums | The model, whether amounts were used and whether an event had zero expected events |

Three of these deserve an explanation:

- **Each row keeps its model.** The correct likelihood depends on how the row was made. The row carries that fact, so no later function can apply the wrong formula. The model has no fields, so it uses no memory in the row.
- **Each row keeps its dates.** Exposure alone is enough for A/E. The dates are needed to match transactions, to group by date and to look up rates that depend on the calendar.
- **Each row keeps every census column.** Analysts choose their groups and risk factors after they see the first results. They should not need to build the rows again.

### Source files

| File | Contents | Main tests |
|:---|:---|:---|
| [`src/exposure.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/exposure.jl) | Schedules, the policy-year day count, models, `Study`, `exposure` | `test/anniversary.jl`, `test/calendar.jl`, `test/boundaries.jl`, `test/composition.jl` |
| [`src/studies.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/studies.jl) | `exposure_table`, expected events | `test/studies.jl`, `test/interval_probability.jl` |
| [`src/summaries.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/summaries.jl) | Totals, groups, A/E, confidence intervals | `test/composition.jl`, `test/studies.jl` |
| [`src/credibility.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/credibility.jl) | Credibility methods | `test/studies.jl`, `test/published.jl` |
| [`src/bayesian.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/bayesian.jl) | Likelihoods, the Gamma posterior | `test/bayesian.jl`, `examples/turing/checks.jl` |
| [`src/transactions.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/src/transactions.jl) | Events that can repeat | `test/studies.jl` |

[`test/published.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/published.jl) compares the package with worked examples from the SOA, the IAI and Gerber. [`test/experience_machine.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/experience_machine.jl) simulates a million policies and checks that A/E is 1.

## Mathematical invariants

An invariant is a property that must stay true when the code changes. Some of these hold always. Others need an assumption, and the assumption is the part that people forget.

| Property | Holds when | Tested by |
|:---|:---|:---|
| `Split` ignores order, grouping and repeats | Always | "Split schedules" |
| Rows of one policy do not overlap | Always | "Split schedules", "Late entry agrees with clipping the original schedule" |
| Splitting keeps total exposure | The day count is additive and the days at risk stay the same | "Split schedules", "Limits of 30/360 day counts" |
| Survival multiplies across rows | The rows use one survival curve | "Conditional survival composes over a fixed window", "Split rows recover the annual rate" |
| Splitting keeps the intensity likelihood | The intensity is the same in both parts | "Split schedules" |
| Totals can be added in any order | The batches have the same model, weights and units | "Pool observations before inference" |
| Totals give the same likelihood as rows | `EventIntensity()` with one common intensity | "Pool observations before inference" |
| Splitting keeps a binary likelihood | Only for a policy without the event | "Splitting a row changes a binary observation, not an intensity" |

Most of these tests are in [`test/composition.jl`](https://github.com/JuliaActuary/ExperienceAnalysis.jl/blob/master/test/composition.jl). Sums of decimal numbers can differ in the last digits, so the tests compare them with `≈`.

### A schedule is a set of dates

For one policy, a schedule is a set ``B`` of dates on which a row starts. The code asks one question: which interval contains the date ``d``?

```math
\mathrm{left}(d) = \max\{b \in B : b \le d\}, \qquad \mathrm{right}(d) = \min\{b \in B : b > d\}
```

`Split` uses the union of the sets. The interval of a union starts at the latest left date and ends at the earliest right date. The code for `Split` does exactly this and nothing more.

A union does not depend on order, on grouping or on repeats, so `Split` does not either. An empty `Cutpoints` adds no dates and changes nothing:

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

This works only if the dates of a schedule depend on nothing but the issue date. A schedule that used the exit date or the study dates would break the rule.

The law is about rows, not about Julia objects. `Split(a, a)` gives the same rows as `a`, but the two objects are not equal.

### Each day belongs to one row

A row covers every day ``d`` with `from <= d < until`. The `until` of a row is the `from` of the next row. So the rows have no gaps and no overlaps, and the number of days is `until - from` with no correction of one day.

Two results follow. A transaction on a boundary date matches only the later row. The event of a policy is in only one row, so `actual` adds up to the number of events.

With `left_partials = false` or `right_partials = false`, the package removes whole rows. The rows that stay still do not overlap.

The package handles one census row at a time, so it cannot see that two census rows describe the same policy. `transaction_summary` does know the policy number. It raises an error when rows of one policy overlap.

### Exposure adds up

A day count is additive when

```math
Y(a, c) = Y(a, b) + Y(b, c) \qquad \text{for } a \le b \le c.
```

Then the total exposure does not depend on where the rows split. The default day count is additive because it is a sum over days. Each day counts for one divided by the length of its policy year.

This can fail in two ways:

- **The day count is not additive.** 30/360 gives January 30 days. It gives 31 days when the month splits at January 31.
- **The days at risk change.** Under a probability model, a death counts to the end of its row. A shorter row stops sooner. See [Splitting changes a binary observation](#Splitting-changes-a-binary-observation).

### Survival multiplies, expected events do not

Let ``p_i`` be the probability of the event in row ``i``, given survival to its start. The probability of survival through all rows is

```math
\prod_i (1 - p_i).
```

Under `AnnualProbability()`, this product is ``(1-q)^{t_1} (1-q)^{t_2} = (1-q)^{t_1 + t_2}``. It needs the same ``q`` in both rows and an additive day count. Under `IntervalProbability()`, you supply each ``p_i``. The product is right only if all of them come from one survival curve. The package cannot check this.

The sum of the ``p_i`` is larger than the probability of the event. With 10% in each half year, the sum is 0.20 and the probability is 0.19. Both are correct. Take 100 lives. Ten die in the first half. Ninety enter the second half, and nine of them die. The expected events are `100 * 0.1 + 90 * 0.1 = 19`, because only the survivors have a second row.

### The integral of an intensity adds up

Let ``m(s)`` be the intensity at time ``s``, and let ``y`` be 1 if the event happens at the end of the exposure and 0 if not. The log likelihood is

```math
y \log m(t) - \int_0^t m(s)\, ds.
```

An integral over a period is the sum of the integrals over its parts. Only the last row can have ``y = 1``. So a split does not change the likelihood. `EventIntensity()` uses one intensity ``m`` for each row, and the term for a row is ``y \log m - m t``.

This needs the intensity to be constant within each row. If it changes during a row, there are two solutions: split where it changes, or integrate it yourself. [Model each policy from issue](inception.md) does the second.

### Totals can be added

`experience_totals` keeps counts, sums and flags. You can add two totals in any order and in any grouping. The total of an empty batch changes nothing. So batches can come from different files or different threads.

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

Ratios do not add. A/E, rates, confidence intervals and credibility are calculated from the totals, at the end.

Addition raises an error when the sum would have no meaning: two different models, counts with amounts, or only one batch with expected events. Totals also remember whether an event happened in a row with zero expected events. Under that baseline the event is impossible. After the rows are added, the sum of expected events would hide it.

### When totals are enough

With one common intensity ``m``, the log likelihood of all rows is

```math
\sum_i (y_i \log m - m t_i) = D \log m - m E,
```

with ``D`` events and ``E`` years of exposure. The two totals contain everything the data say about ``m``. This is why `study_loglikelihood` accepts totals, and why `gamma_posterior` has an exact answer. The same holds for one multiplier ``k`` on known intensities. Then ``E`` is the total of the expected events.

A binary model has no such shortcut. A death in a row of length ``t_i`` adds ``\log(1 - (1 - q)^{t_i})``, which depends on each length. The total of the lengths is not enough. The package raises an error if you pass these totals to the likelihood. It does not return an approximation.

When rates differ by row, use the rows for both kinds of model.

### Splitting changes a binary observation

Take two policies issued on January 1, 2024. One ends in death on March 1. The other survives the year. Compare one row for the year with two rows of half a year:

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

The intensity results stay the same. The probability results change, because the question changes. One row asks: did the life die in this year? The answer has probability 0.19. Two rows ask: did the life die in this half year? The answer has probability 0.10. The second question contains more information about the same death.

Both likelihoods are correct for their own rows. But you can compare two likelihoods only when they use the same rows. Do not "fix" this difference.

## Actuarial and statistical decisions

[Statistical assumptions](statistics.md) describes the conventions and quotes the literature. This section explains how they shaped the code.

### One type sets the event rule, the expected events and the likelihood

These three look like separate options. They are not. If a study has the right rate, actual and expected events must have the same average. That is true only when the parts fit together.

**Probability models.** The length ``t`` of a row is fixed before anyone knows the outcome. The average number of events is ``1 - (1 - q)^t``. This is also the expected number, if every life keeps the full length, including a life that dies. When lapses also end rows, the match is only approximate. See [Points to check](statistics.md#Points-to-check).

Now suppose that exposure stopped at death, with the same formula. Each death would have a shorter row and fewer expected events. Over one full year, the average of the expected events falls from ``q`` to ``q(1 - q/2)``. The A/E becomes

```math
\frac{q}{q\,(1 - q/2)} = \frac{1}{1 - q/2},
```

which is 1.18 at ``q = 0.3``, although the rate is right.

**Intensity model.** Here the average number of events in a year is ``E\left[\int_0^{T} m\, ds\right]``, where ``T`` is the time at risk. The integral must stop at death, because a life is not at risk after death. Continuing to the end of the row would give an A/E below 1.

So the rule that is right for one model is wrong for the other. In 2.x, continued exposure was a separate Boolean argument, and a wrong combination gave a wrong A/E with no error. In 3.0, the user chooses a model and gets all three parts.

### The study end limits every row

Nothing is observed after the study end. Under a probability model, a death counts to the end of its row or to the study end, if that comes first. The length of the row then does not depend on whether the life dies, and the likelihood is exact for a constant force. The same limit applies to calendar splits.

SOA and ILEC studies continue a death to the next policy anniversary and use `q * exposure`. That rule is exact under the Balducci assumption. It is a different convention, and it does not give a likelihood for each row. [Events in a partial policy year](statistics.md#Events-in-a-partial-policy-year) compares the two.

### Eligibility does not depend on the outcome

With `right_partials = false`, the package removes every row whose natural end is after the study end. It decides this before it looks at the event.

Here is what goes wrong otherwise. Take 100 policies with an annual rate of 0.19 and a study of 18 months. In the first year, 19 die. In the next half year, 10% of the other 81 die, which is 8.1 deaths. Suppose the study removed the half-year rows of the survivors and kept those of the deaths. Then it would have 27.1 deaths. The expected events would be 19 for the first year and only `8.1 * 0.1 = 0.81` for the second. The A/E would be 1.37, although the rate is right. With the package rule, no half-year row counts. The study has 19 deaths and 19 expected.

This is a requirement. The test is "Study-end eligibility is independent of outcome" in `test/experience_machine.jl`.

### Dates

**Census dates include the last day. Output dates do not.** Administration systems record the last day of coverage, so the input uses it. Calculations need half-open intervals, so the output uses them. The package converts the dates in one place, the function `_after`. If you convert dates anywhere else, you risk an error of one day.

**Anniversaries are counted from the issue date.** Adding one month again and again loses the original day. Adding `n` months to the issue date does not:

```@example design
issue = Date(2024, 1, 31)

from_issue = [issue + Month(n) for n in 1:4]
step_by_step = accumulate((date, _) -> date + Month(1), 1:4; init = issue)

@assert from_issue[2] == Date(2024, 3, 31) && step_by_step[2] == Date(2024, 3, 29) # hide
DataFrame(; month = 1:4, from_issue, step_by_step)
```

**A schedule does not set the exposure.** The schedule says where rows start. The day count says how long they are. If the schedule also set the length of a year, adding a split at January 1 would change the exposure of every policy. The test is "Year fractions are independent of the schedule".

**A complete policy year has an exposure of 1.** The default day count divides by the actual length of the policy year, 365 or 366. Then `1 - (1 - q)^1 = q`, and a full year gives back the annual rate in the table, also in a leap year. A fixed year of 365.25 days would not.

### Why a constant force

Suppose that the probability of survival depends only on the length of a row, and that survival multiplies across rows. Then the survival function ``S`` must satisfy

```math
S(s + t) = S(s)\, S(t).
```

The only survival functions that do this have the form ``S(t) = e^{-mt}``. That is a constant force.

So the choice follows from the design. `AnnualProbability()` calculates expected events from `exposure` and nothing else. A constant force is the only assumption that allows this. Uniform deaths and Balducci also need to know where the row starts in the policy year. They use `IntervalProbability()`, where your function can read the dates of the row.

This does not claim that mortality is constant during a year. At the rates of most mortality studies, the difference is small. [Why a constant force](statistics.md#Why-a-constant-force) gives the numbers.

### Four quantities that look alike

| Quantity | Calculated as | Meaning |
|:---|:---|:---|
| Observed rate | `actual / exposure` | Events per year of exposure |
| Intensity `m` | `events / exposure` for `EventIntensity()` rows with one common rate | The force of mortality. It can be more than 1. |
| Annual probability `q` | `1 - exp(-m)` for a constant force | The chance of the event in one year. It cannot be more than 1. |
| A/E | `actual / expected` | The experience compared with an assumption |

The summary column is named `rate`, not `q`, because it is not always an annual probability. With partial rows, deaths divided by exposure is only close to ``q``.

### Amounts are not counts

For independent policies with amounts ``w_i``, the variance of the actual claims is

```math
\sum_i w_i^2 \operatorname{Var}(A_i).
```

Weighted totals keep the sum of ``w_i A_i``. They do not keep what the variance needs. A Poisson interval on an amount would depend on the currency unit: dollars and thousands of dollars would give different answers. So confidence intervals, limited fluctuation credibility and the likelihood raise an error for weighted totals. Bühlmann–Straub credibility accepts them, because you supply `k` in the same units as the exposure.

### When the Gamma posterior is exact

`gamma_posterior` adds the events to the prior shape, and the exposure to the prior rate. This is exact under five conditions:

1. The rows use `EventIntensity()`.
2. The rows are not weighted.
3. Each group has one common intensity, or one multiplier on known intensities.
4. The lives are independent.
5. The end of observation says nothing about the risk of a life.

The package checks the first two. The others are about the data, so no code can check them. If condition 3 fails, use `study_loglikelihood` in your own model.

## Julia implementation

### Types choose the formulas

Each model is a type with no fields. Julia chooses the method of three small functions from the model: `_until` for the event rule, `_expected` for the expected events and `_logterm` for the likelihood. The two probability models share one `_until` method, because they have the same event rule. A few other places check the model type, to reject a use that is not valid.

`Study` has type parameters for the schedule, the model and the day count. Julia then compiles `exposure` for that exact combination. A `Study` cannot change after you make it, so you can use one study in many threads.

### All rows have one type

`exposure_table` returns a vector of named tuples, and all rows have the same concrete type. A census with some missing end dates does not break this, because the census is converted to columns first. In `experience_totals`, the same rows take about 35 times longer when Julia does not know their type.

A vector of named tuples is also a valid table in [Tables.jl](https://tables.juliadata.org/stable/). `DataFrame(rows)` works, and the package does not need to depend on DataFrames.

### Functions as arguments

`event`, `expected`, `by`, `weight` and the rate in `study_loglikelihood` can all be functions. Julia does not always compile a special version of a method for a function that it only passes on. The code asks for one with a type parameter, for example `rate::F` with `where {F}`. These parameters look unnecessary. Do not remove them.

### Boundaries are calculated, not found by stepping

A policy issued in 1950 can enter a study in 2025. `_step` calculates the number of the interval from the two dates. It does not visit the 900 months before the study. The cost depends on the number of rows in the study, not on the age of the policy.

### Build the rows once, evaluate them many times

A sampler calls the likelihood thousands of times with the same data. `exposure_table` does all the work with dates once. `study_loglikelihood` then only reads rows, and it allocates no memory.

The two functions also treat numbers differently. Expected events in a table are data, so they are stored as `Float64`. Model parameters in the likelihood keep their own type. Automatic differentiation needs this, because it passes special number types through the code. A conversion to `Float64` in `_logterm` would break gradients.

`_logterm` returns `-Inf` for a parameter outside its range, so a sampler can reject the value and continue. It uses `log1p` and `log1mexp` because `log(1 - (1 - q)^t)` loses precision when `q` is very small. A test uses `q = 1e-20`.

### Turing is optional

Turing has many dependencies, and most users do not need it. The package supplies a likelihood that any Julia sampler can call. The two examples in `examples/turing` have their own project, and a separate CI job checks their likelihoods and gradients.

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

Run this code with BenchmarkTools in your environment to repeat them:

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

**Public** means that a name is exported and has an entry in the [API reference](api.md). A change to it needs a new major version. Everything else is **internal** and can change in any release. This includes every name that starts with `_`, the abstract types `Schedule` and `ObservationModel`, and the fields of the totals.

| To add | Public? | What you write |
|:---|:---|:---|
| A day count | Yes | A subtype of `DayCount` and a `yearfrac` method |
| A statistic in your own code | Yes | A function that reads the rows |
| A schedule | No | A subtype of `Schedule` and a `_bounds` method |
| A credibility method | No | A type, a `credibility` method and changes in `experience_summary` |
| An observation model | No | Several methods and checks, listed below |

### A day count

[Define a convention](intervals.md#Define-a-convention) has a complete example. Two things need attention:

- Every row must have positive exposure. If not, `exposure` raises a `DomainError`.
- If the convention is not additive, splitting a schedule changes the total exposure. Document this.

Test it with one full year, a leap year, and a period split into two parts.

### A schedule

Write one method: `_bounds(schedule, issue, date)`. It returns the start of the interval that contains `date` and the start of the next interval. This example starts a row at the beginning of each fiscal year:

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

It works with `Split`, the study dates and partial intervals, with no other change.

Check these points:

- `left <= date < right` for every date on or after the issue date.
- Every date in an interval gives the same two bounds.
- The result does not depend on the outcome or on the study dates.
- The method calculates the bounds directly. It does not step from the issue date.
- If there is no next interval, `right` is `typemax(Date)`.

Add the schedule to "Split schedules" and to "Late entry agrees with clipping the original schedule".

### An observation model

A new model is more than a formula for expected events. Answer these questions first:

1. **Where does exposure stop after the event?** Check that actual and expected events have the same average, as in [One type sets the event rule, the expected events and the likelihood](#One-type-sets-the-event-rule,-the-expected-events-and-the-likelihood).
2. **What does the user supply?** State the units and the valid range.
3. **What is the log likelihood of one row?** It must use the same rule for exposure.
4. **What happens when a row splits?** State what stays the same and what changes.
5. **Are totals enough for the likelihood?** If not, totals must raise an error.
6. **Which inference is valid?** Poisson intervals, the Gamma posterior and transaction matching each need their own answer.

Then change the code:

| Where | What |
|:---|:---|
| `src/exposure.jl` | The type and `_until`. Add it to `_BinaryModel` if each row has at most one event and exposure continues to the end of the row. |
| `src/studies.jl` | `_expected`, with a check of the range |
| `src/bayesian.jl` | `_logterm`, for any number type. Check `_require_intensity`. |
| `src/summaries.jl` | The `model` field of `ExperienceTotals`, and any limit on `actual` |
| `src/transactions.jl` | Transactions accept only `EventIntensity()`. Decide if this is still right. |
| `src/ExperienceAnalysis.jl` | The export |

`test/interval_probability.jl` is a good pattern for the tests. It compares the rows with another model, checks a case with a known answer, checks split rows, checks both ends of the range and lists the uses that must fail.

### A credibility method

Add a type and a method `credibility(method, volume)` that returns a weight from 0 to 1. Decide what the volume is. Limited fluctuation uses the number of events. Bühlmann–Straub uses exposure.

`experience_summary` accepts only the two methods it knows. It must choose the right volume and reject amounts where the method needs counts. For a new method, change the type of the keyword and both decisions in `_summary`. Test it against a published example, as `test/published.jl` does.

### A summary or an inference method

Start outside the package. The rows have every column, so most statistics need only a short function and no internal code.

If it belongs in the package, use `_aggregate`. It groups the rows, keeps one running total for each group and returns the groups in the order of first appearance. Keep only values that you can add across batches. Calculate ratios at the end. If the method needs counts, raise an error for weighted rows.

## Alternatives considered

| Alternative | Why the package does not use it |
|:---|:---|
| A Boolean for continued exposure, as in 2.x | It can disagree with the expected events and the likelihood. |
| `Study((a, b), model)` with a tuple of schedules | A schedule made of schedules works everywhere a schedule works. |
| `refine(a, b)` or `union(a, b)` to combine schedules | "Refine" reads as "improve". A union of two date intervals usually means one longer interval. `Split` says what happens. |
| A function such as `(from, until) -> years` as the day count | DayCounts.jl already has the standard conventions, with names and tests. |
| The SOA and ILEC rule as the default | It has no exact likelihood for each row, and it counts exposure that the study did not observe. |
| Uniform deaths as the default | It needs the position of a row in the policy year. It also has no form for a rate that changes during the year. |
| Returning a `DataFrame` | Every user would need DataFrames. Rows of one type are also faster in loops. |
| Approximate totals for probability models | The result would be wrong by an unknown amount, with no warning. |

### Why the assumptions for part of a year stay in MortalityTables

Uniform deaths, constant force and Balducci describe a *table*. They say how to read an annual rate at a fraction of a year. MortalityTables already has them, and LifeContingencies uses the same types. A second copy here could drift away from the first. These names also mean little for a lapse study.

`IntervalProbability()` connects the two packages with a number. Your function calculates the probability of the event between two ages, given survival to the first. The model uses this probability as the expected events and in the likelihood:

| Assumption | Probability of death from time ``s`` to ``t`` of the policy year |
|:---|:---|
| Constant force | ``1 - (1 - q)^{t - s}`` |
| Uniform deaths | ``\dfrac{(t - s)\,q}{1 - s\,q}`` |
| Balducci | ``\dfrac{(t - s)\,q}{1 - (1 - t)\,q}`` |

Any other rule works too, if it gives a conditional probability for the row. [Choose how deaths fall within a year](within_year.md) shows the code. `test/interval_probability.jl` checks all three formulas.

### Possible future work

These are ideas, not promises. None of them has a planned interface.

- **SOA and ILEC exposure.** Users who must match published ILEC cells exactly would need a third rule for deaths. `IntervalProbability()` with Balducci does not give it, because exposure still stops at the study end. The open question is what likelihood it should have.
- **Intensities that change within a row.** The tutorial from issue integrates its own hazard. If more studies do this, a common way to supply an integrated hazard could help.
- **Amounts with uncertainty.** Totals could also keep the sum of squared amounts. That would allow an approximate variance for A/E by amount.

## Checklist for a change

**Correctness**

- Does it decide whether a row is in the study after it looks at the outcome? It must not.
- If the assumed rate is right, do actual and expected events still have the same average?
- What happens when a row splits in two? Is that the behavior in the table of invariants?
- Is every exposed day still in exactly one row?
- Does it convert a date anywhere except in `_after`?

**Aggregation and inference**

- Does the total keep everything that the likelihood needs? If not, does it raise an error?
- Can the calculation run on separate batches and then add the results?
- Is it valid for amounts, or only for counts?

**Scope**

- Is the assumption specific to mortality? If so, does it belong in MortalityTables or in the user's function?
- Is it a requirement, a convention or an engineering choice? Say so in the documentation.

**Code**

- Do the rows still have one concrete type?
- Do model parameters keep their number type, so that gradients work? Run `examples/turing/checks.jl`.
- If it is for speed, is there a measurement before and after?

**Tests**

- Which invariant in the table does it touch, and does a test fail if you break it?
- Is there a published example or an exact answer to compare with?
