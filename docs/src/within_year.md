# Choose how deaths fall within a year

A mortality table gives one probability for each year of age. An exposure row often covers only part of that year, so you need an assumption about when deaths occur. `AnnualProbability()` assumes a constant force. With `IntervalProbability()` you choose the assumption: you supply the probability for each row's own dates.

[MortalityTables.jl](https://github.com/JuliaActuary/MortalityTables.jl) has three assumptions. `UniformDeaths()` spreads deaths evenly over the year. `ConstantForce()` keeps the force of mortality constant. `Balducci()` makes the force fall during the year. This tutorial uses them with a select table and compares the expected deaths.

Use this method in either of these cases:

- Annual rates are high and the study cuts many policy years short. At `q = 0.01`, uniform deaths and Balducci are each within about 0.5% of a constant force. [Events in a partial policy year](statistics.md#Events-in-a-partial-policy-year) measures the difference at `q = 0.3`.
- Your expected deaths must match another model, such as a valuation that uses uniform deaths.

For other studies, `AnnualProbability()` is simpler and needs no table package.

## Set up the study

Add MortalityTables.jl to your environment. ExperienceAnalysis itself does not need it.

```julia
using Pkg
Pkg.add("MortalityTables")
```

The census has four policies on older lives. The study covers calendar year 2024 and splits at policy anniversaries and January 1.

```@example within
using Dates, DataFrames, ExperienceAnalysis, MortalityTables

table = MortalityTables.table(
    "2001 VBT Residual Standard Select and Ultimate - Male Nonsmoker, ANB"
)

census = DataFrame(
    policy_id = [1, 2, 3, 4],
    issue_age = [80, 82, 78, 85],
    issue_date = [
        Date(2015, 3, 1),
        Date(2017, 11, 15),
        Date(2012, 8, 20),
        Date(2020, 2, 1),
    ],
    end_date = [missing, Date(2024, 6, 10), Date(2024, 9, 30), missing],
    status = [:active, :death, :lapse, :active],
)
```

```@example within
study = Study(
    Split(Anniversary(Year(1)), Calendar(Year(1))),
    IntervalProbability();
    study_start = Date(2024, 1, 1),
    study_end = Date(2024, 12, 31),
)
nothing # hide
```

## Calculate the probability for each row

A row gives the dates `from` and `until`. Convert both to ages, then call `decrement` from MortalityTables. It returns the probability of death between two ages, given survival to the first.

```@example within
function age_at(r, date)
    daycount = ActualActualPolicy(r.issue_date)
    return r.issue_age + yearfrac(r.issue_date, date, daycount)
end

function death_probability(r, assumption)
    rates = table.select[r.issue_age]
    return decrement(rates, age_at(r, r.from), age_at(r, r.until), assumption)
end
nothing # hide
```

In `age_at`, `yearfrac` gives the years from issue to a date. `ActualActualPolicy` divides the days by the days in the policy year, 365 or 366, so the age increases by exactly 1 on each policy anniversary. It is also the default day count of a `Study`. See [Count days as years](intervals.md#Count-days-as-years).

In a select table, rates depend on issue age and time since issue. `table.select[r.issue_age]` gives the rates for one issue age, indexed by attained age. For a table without a select period, use `table.ultimate`. In the row function, use your own census column names in place of `issue_date` and `issue_age`.

Pass the function to `expected`:

```@example within
is_death(policy) = policy.status == :death
uniform(r) = death_probability(r, UniformDeaths())

rows = exposure_table(study, census; event = is_death, expected = uniform)
@assert length(rows) == 7 && sum(r -> r.actual, rows) == 1 # hide
select(
    DataFrame(rows),
    :policy_id, :from, :until, :exposure, :actual, :expected,
)
```

`IntervalProbability()` uses the probability as the expected deaths for the row. It does not convert it again for the length of the row. The `exposure` column is still in years, and a death still counts through the end of its row.

## Compare the assumptions

Write one function for each assumption, then evaluate all three on the same rows:

```@example within
constant(r) = death_probability(r, ConstantForce())
balducci(r) = death_probability(r, Balducci())

comparison = select(DataFrame(rows), :policy_id, :from, :until)
comparison.uniform = uniform.(rows)
comparison.constant = constant.(rows)
comparison.balducci = balducci.(rows)
@assert round.(Tuple(comparison[1, 4:6]); digits=4) == (0.0198, 0.0188, 0.018) # hide
@assert round.(Tuple(comparison[5, 4:6]); digits=4) == (0.019, 0.0206, 0.0223) # hide
comparison
```

Uniform deaths give a higher probability to a row at the end of the policy year, such as the first row, and a lower one to a row at the start, such as the fifth row. Balducci does the reverse.

A calendar year study has both kinds of row, so most of the difference cancels. The totals are within about 0.5% of each other:

```@example within
@assert round.([sum(comparison.uniform), sum(comparison.constant), sum(comparison.balducci)]; digits=4) == [0.4556, 0.4544, 0.4532] # hide
DataFrame(
    assumption = ["Uniform deaths", "Constant force", "Balducci"],
    expected = [
        sum(comparison.uniform),
        sum(comparison.constant),
        sum(comparison.balducci),
    ],
)
```

The difference does not cancel when most policies enter or leave the study at the same point in the policy year.

The constant force total is the same as the total from `AnnualProbability()` with the annual rate:

```@example within
annual_study = Study(
    Split(Anniversary(Year(1)), Calendar(Year(1))),
    AnnualProbability();
    study_start = Date(2024, 1, 1),
    study_end = Date(2024, 12, 31),
)

function annual_rate(r)
    attained_age = r.issue_age + r.policy_year - 1
    return table.select[r.issue_age][attained_age]
end

annual_rows = exposure_table(
    annual_study,
    census;
    event = is_death,
    expected = annual_rate,
)

@assert getproperty.(annual_rows, :expected) ≈ comparison.constant # hide
sum(r.expected for r in annual_rows)
```

## Why the row needs the policy's dates

Take two open policies, issued on January 1 and July 1, 2025, and a study of the last six months of 2025. Both have one row with the same dates and the same exposure. The first is in the second half of its policy year, and the second is in the first half.

```@example within
two_policies = DataFrame(
    issue_age = [0, 0],
    issue_date = [Date(2025, 1, 1), Date(2025, 7, 1)],
    end_date = [missing, missing],
)
half_year = Study(
    Anniversary(Year(1)),
    IntervalProbability();
    study_start = Date(2025, 7, 1),
    study_end = Date(2025, 12, 31),
)
half_rows = exposure_table(half_year, two_policies; event = nothing)
select(DataFrame(half_rows), :issue_date, :from, :until, :exposure)
```

Use an annual rate of 0.3 for both, and compare the probabilities:

```@example within
high_rate = UltimateMortality([0.3]; start_age = 0)

function half_probability(r, assumption)
    from_age, to_age = age_at(r, r.from), age_at(r, r.until)
    return decrement(high_rate, from_age, to_age, assumption)
end

halves = select(DataFrame(half_rows), :issue_date)
halves.uniform = [half_probability(r, UniformDeaths()) for r in half_rows]
halves.constant = [half_probability(r, ConstantForce()) for r in half_rows]
halves.balducci = [half_probability(r, Balducci()) for r in half_rows]
@assert round.(Tuple(halves[1, 2:4]); digits=4) == (0.1777, 0.1646, 0.1512) # hide
@assert round.(Tuple(halves[2, 2:4]); digits=4) == (0.1512, 0.1646, 0.1777) # hide
halves
```

Only a constant force gives both policies the same probability. This is why `AnnualProbability()` can work from the length of a row alone, and why the other assumptions need the issue date from the census.

## Choose the age basis

The function `age_at` must match the table. This table uses age nearest birthday (ANB) at issue, and each rate applies to one policy year. So the age increases on the policy anniversary, as in `age_at`.

For a table based on actual birthdays, measure the age from the birth date:

```@example within
function age_from_birth(birth_date, date)
    return yearfrac(birth_date, date, ActualActualPolicy(birth_date))
end

@assert age_from_birth(Date(1940, 7, 1), Date(2024, 7, 1)) == 84 # hide
age_from_birth(Date(1940, 7, 1), Date(2025, 1, 1))
```

A row can then cross a birthday. `decrement` uses the rate for each part, so you do not need to split the row there.

## Match a LifeContingencies model

[LifeContingencies.jl](https://github.com/JuliaActuary/LifeContingencies.jl) uses the same assumption types. A `SingleLife` uses `UniformDeaths()` unless you choose another. For a policy that stays in force, multiply `1 - expected` over its rows to get its survival over the study:

```@example within
policy_rows = filter(r -> r.policy_id == 1, rows)
prod(1 - r.expected for r in policy_rows)
```

Add the package with `Pkg.add("LifeContingencies")`. It gives the same survival for the life, from its age on January 1, 2024 to its age on January 1, 2025:

```@example within
import LifeContingencies

policy = census[1, :]
life = LifeContingencies.SingleLife(table.select; issue_age = policy.issue_age)

years_since_issue(date) = age_at(policy, date) - policy.issue_age
survival_2024 = LifeContingencies.survival(
    life,
    years_since_issue(Date(2024, 1, 1)),
    years_since_issue(Date(2025, 1, 1)),
)
@assert survival_2024 ≈ prod(1 - r.expected for r in policy_rows) # hide
survival_2024 # hide
```

## Use the rows in a likelihood

[`study_loglikelihood`](@ref) takes the probability for each row as a function or a column. It adds `log(p)` for a death and `log(1 - p)` for a row without one.

```@example within
@assert study_loglikelihood(uniform, rows) ≈ study_loglikelihood(:expected, rows) # hide
@assert study_loglikelihood(uniform, rows) ≈ sum(r -> r.actual == 1 ? log(r.expected) : log(1 - r.expected), rows) # hide
study_loglikelihood(uniform, rows)
```

The probabilities are already in the `expected` column, so `study_loglikelihood(:expected, rows)` gives the same value. Use `:expected` only with `IntervalProbability()` rows. For the other models, pass the annual probability or intensity.

## Limits

- **A number applies to every row.** `expected = 0.1` gives each row a probability of 0.1, whatever its length. Use a function when the rows have different lengths.
- **Industry exposure rules.** The Society of Actuaries (SOA) and its Individual Life Experience Committee (ILEC) count a death's exposure to the next policy anniversary. `Balducci()` changes the probability, not the exposure. A death's exposure still stops at the end of the row or the study. See [Events in a partial policy year](statistics.md#Events-in-a-partial-policy-year).
- **Lapses.** A lapse still stops on its recorded date. As with `AnnualProbability()`, the expected deaths are approximate when lapses and deaths compete within a row.
- **Rates that change within a year.** Each assumption spreads one rate over one year of age. If a rate changes on another date, such as an improvement factor on January 1, use `AnnualProbability()` and split there.
- **Recorded dates of death.** These are not used within a row. Use `EventIntensity()` to model the time until death, or [model each policy from issue](inception.md) for a force that rises with age.
