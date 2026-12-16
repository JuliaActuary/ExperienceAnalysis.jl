# Choose how deaths fall within a year

A mortality table gives one probability for each year of age. An exposure row often covers only part of that year, so you need an assumption about when deaths occur. `AnnualProbability()` assumes a constant force. With `IntervalProbability()` you choose the assumption: you supply the probability for each row's own dates.

[MortalityTables.jl](https://github.com/JuliaActuary/MortalityTables.jl) has three assumptions: `UniformDeaths()`, `ConstantForce()` and `Balducci()`. This tutorial uses them with a select table and compares the expected deaths.

Use this method in either of these cases:

- Annual rates are high and the study cuts many policy years short. At `q = 0.01`, uniform deaths and Balducci are each within about 0.5% of a constant force. [Events in a partial policy year](statistics.md#Events-in-a-partial-policy-year) measures the difference at `q = 0.3`.
- Your expected deaths must match another model, such as a valuation that uses uniform deaths.

For other studies, `AnnualProbability()` is simpler and needs no table package.

## Set up the study

Add MortalityTables 3 to your environment. ExperienceAnalysis itself does not need it.

```julia
using Pkg
Pkg.add(name="MortalityTables", version="3")
```

The census has four policies on older lives. The study covers calendar year 2024 and splits at policy anniversaries and January 1.

```@example within
using Dates, ExperienceAnalysis, MortalityTables
table = MortalityTables.table("2001 VBT Residual Standard Select and Ultimate - Male Nonsmoker, ANB")
census = [
    (policy_id=1, issue_age=80, issue_date=Date(2015, 3, 1), end_date=missing, status=:active),
    (policy_id=2, issue_age=82, issue_date=Date(2017, 11, 15), end_date=Date(2024, 6, 10), status=:death),
    (policy_id=3, issue_age=78, issue_date=Date(2012, 8, 20), end_date=Date(2024, 9, 30), status=:lapse),
    (policy_id=4, issue_age=85, issue_date=Date(2020, 2, 1), end_date=missing, status=:active),
]
schedule = Split(Anniversary(Year(1)), Calendar(Year(1)))
window = (study_start=Date(2024), study_end=Date(2024, 12, 31))
study = Study(schedule, IntervalProbability(); window...)
nothing # hide
```

## Calculate the probability for each row

A row gives the dates `from` and `until`. Convert both to ages, then call `decrement` from MortalityTables. It returns the probability of death between two ages, given survival to the first.

```@example within
age_at(r, date) = r.issue_age + yearfrac(r.issue_date, date, ActualActualPolicy(r.issue_date))

probability(assumption) = r -> decrement(table.select[r.issue_age],
                                         age_at(r, r.from), age_at(r, r.until), assumption)
nothing # hide
```

In `age_at`, `yearfrac` gives the years from issue to a date. `ActualActualPolicy` divides the days by the days in the policy year, 365 or 366, so the age increases by exactly 1 on each policy anniversary. It is also the default day count of a `Study`. See [Count days as years](intervals.md#Count-days-as-years).

`table.select[r.issue_age]` is the select row for the issue age. For a table without a select period, use `table.ultimate`. In the row function, use your own census column names in place of `issue_date` and `issue_age`.

Pass the function to `expected`:

```@example within
is_death(r) = r.status == :death
rows = exposure_table(study, census; event=is_death, expected=probability(UniformDeaths()))
@assert length(rows) == 7 && sum(r -> r.actual, rows) == 1 # hide
[(; r.policy_id, r.from, r.until, age=round(age_at(r, r.from); digits=2), r.actual,
    expected=round(r.expected; digits=4)) for r in rows]
```

`IntervalProbability()` uses this value as the expected deaths for the row. It does not convert it again for the length of the row. The `exposure` column is still the time at risk in years, and a death still receives the rest of its row.

## Compare the assumptions

Change one argument to change the assumption:

```@example within
function study_under(assumption)
    rows = exposure_table(study, census; event=is_death, expected=probability(assumption))
    s = only(experience_summary(rows))
    return (assumption=nameof(typeof(assumption)), events=s.events,
            expected=round(s.expected; digits=4), ae=round(s.ae; digits=3))
end
comparison = study_under.([UniformDeaths(), ConstantForce(), Balducci()])
@assert getproperty.(comparison, :expected) == [0.4556, 0.4544, 0.4532] # hide
comparison
```

The totals differ by about 0.5%, but single rows differ by more:

```@example within
row_values = [(; r.policy_id, r.from, r.until,
                 uniform=round(probability(UniformDeaths())(r); digits=4),
                 constant=round(probability(ConstantForce())(r); digits=4),
                 balducci=round(probability(Balducci())(r); digits=4)) for r in rows]
@assert Tuple(row_values[1])[4:6] == (0.0198, 0.0188, 0.018) # hide
@assert Tuple(row_values[5])[4:6] == (0.019, 0.0206, 0.0223) # hide
row_values
```

Uniform deaths give a higher probability to a row at the end of the policy year, such as the first row, and a lower one to a row at the start, such as the fifth row. Balducci does the reverse. A calendar year study has both kinds of row, so most of the difference cancels. It does not cancel when most policies enter or leave the study at the same point in the policy year.

`ConstantForce()` gives the same expected deaths as `AnnualProbability()` with the annual rate:

```@example within
annual_rate(r) = table.select[r.issue_age][r.issue_age + r.policy_year - 1]
annual_rows = exposure_table(Study(schedule, AnnualProbability(); window...), census;
                             event=is_death, expected=annual_rate)
interval_rows = exposure_table(study, census; event=is_death, expected=probability(ConstantForce()))
@assert getproperty.(annual_rows, :expected) ≈ getproperty.(interval_rows, :expected)
(annual=round(sum(r -> r.expected, annual_rows); digits=4),
 interval=round(sum(r -> r.expected, interval_rows); digits=4))
```

## Why the row needs the policy's dates

Take two open policies, issued on January 1 and July 1, 2025, and a study of the last six months of 2025. Both have one row with the same dates and the same exposure. The first is in the second half of its policy year, and the second is in the first half.

```@example within
high = UltimateMortality([0.3]; start_age=0)
pair = [(issue_age=0, issue_date=d, end_date=missing, event=false) for d in (Date(2025), Date(2025, 7, 1))]
half_year = Study(Anniversary(Year(1)), IntervalProbability();
                  study_start=Date(2025, 7, 1), study_end=Date(2025, 12, 31))
halves = map([UniformDeaths(), ConstantForce(), Balducci()]) do assumption
    p(r) = decrement(high, age_at(r, r.from), age_at(r, r.until), assumption)
    january, july = exposure_table(half_year, pair; expected=p)
    (assumption=nameof(typeof(assumption)), january=round(january.expected; digits=4),
     july=round(july.expected; digits=4))
end
@assert getproperty.(halves, :january) == [0.1777, 0.1646, 0.1512] # hide
@assert getproperty.(halves, :july) == [0.1512, 0.1646, 0.1777] # hide
halves
```

Only a constant force gives both policies the same probability. This is why `AnnualProbability()` can work from the length of a row alone, and why the other assumptions need the issue date from the census.

## Choose the age basis

The function `age_at` must match the table. This table uses age nearest birthday (ANB) at issue, and each rate applies to one policy year. So the age increases on the policy anniversary, as in `age_at`.

For a table based on actual birthdays, measure the age from the birth date:

```@example within
age_from_birth(birth_date, date) = yearfrac(birth_date, date, ActualActualPolicy(birth_date))
@assert age_from_birth(Date(1940, 7, 1), Date(2024, 7, 1)) == 84
age_from_birth(Date(1940, 7, 1), Date(2025, 1, 1))
```

A row can then cross a birthday. `decrement` uses the rate for each part, so you do not need to split the row there.

## Match a LifeContingencies model

[LifeContingencies.jl](https://github.com/JuliaActuary/LifeContingencies.jl) uses the same assumption types. A `SingleLife` uses `UniformDeaths()` unless you choose another. The rows of a policy that stays in force multiply to its survival over the study:

```@example within
import LifeContingencies
policy = census[1]
policy_rows = filter(r -> r.policy_id == 1, rows)
life = LifeContingencies.SingleLife(table.select; issue_age=policy.issue_age)
time(date) = yearfrac(policy.issue_date, date, ActualActualPolicy(policy.issue_date))

from_rows = prod(1 - r.expected for r in policy_rows)
from_life = LifeContingencies.survival(life, time(Date(2024)), time(Date(2025)))
@assert from_rows ≈ from_life
(from_rows=round(from_rows; digits=6), from_life=round(from_life; digits=6))
```

## Use the rows in a likelihood

[`study_loglikelihood`](@ref) takes the probability for each row as a function or a column. It adds `log(p)` for a death and `log(1 - p)` for a row without one.

```@example within
p = probability(UniformDeaths())
@assert study_loglikelihood(p, rows) ≈ study_loglikelihood(:expected, rows)
@assert study_loglikelihood(p, rows) ≈ sum(r -> r.actual == 1 ? log(r.expected) : log(1 - r.expected), rows) # hide
study_loglikelihood(p, rows)
```

## Limits

- **A number applies to every row.** `expected=0.1` gives each row a probability of 0.1, whatever its length. Use a function when the rows have different lengths.
- **SOA and ILEC exposure.** `Balducci()` changes the probability, not the exposure. Deaths still stop at the end of the row or the study. See [Events in a partial policy year](statistics.md#Events-in-a-partial-policy-year).
- **Lapses.** A lapse still stops on its recorded date. As with `AnnualProbability()`, the expected deaths are approximate when lapses and deaths compete within a row.
- **Rates that change within a year.** Each assumption spreads one rate over one year of age. If a rate changes on another date, such as an improvement factor on January 1, use `AnnualProbability()` and split there.
- **Recorded dates of death.** These are not used within a row. Use `EventIntensity()` to model the time until death, or [model each policy from issue](inception.md) for a force that rises with age.
