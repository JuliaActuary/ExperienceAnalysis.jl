# Choose how deaths fall within a year

For a policy with a March 1 anniversary, a calendar year study needs the probability of death between January 1 and March 1, given survival to January 1. How do we get that probability from a table that gives one rate for the whole policy year?

`AnnualProbability()` assumes a constant force of mortality within each row. If your valuation assumes uniform deaths and you want the study to match, use `IntervalProbability()` and supply the probability for each row through `expected`.

## A calendar year study

For this example, add [MortalityTables.jl](https://github.com/JuliaActuary/MortalityTables.jl) to your [Julia environment](index.md#Set-up-Julia). ExperienceAnalysis doesn't require it for `AnnualProbability()`.

```julia
using Pkg
Pkg.add("MortalityTables")
```

Our census has four policies on older lives. The first is the one with the March 1 anniversary.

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

Splitting at anniversaries and January 1 lets us apply the right policy year rate to each part of 2024.

```@example within
study = Study(
    Split(Anniversary(Year(1)), Calendar(Year(1))),
    IntervalProbability();
    study_start = Date(2024, 1, 1),
    study_end = Date(2024, 12, 31),
)
nothing # hide
```

## From dates to ages

In a select table, the rate depends on age at issue and time since issue. `table.select[r.issue_age]` gives the rates for one issue age, indexed by attained age. For a table without a select period, use `table.ultimate`.

Our table uses age nearest birthday (ANB) at issue. We add the time since issue to that age on the `from` and `until` dates. `decrement` then gives the probability of death between the two ages, given survival to the first.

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

We pass `ActualActualPolicy` to `yearfrac` to match the study's [default day count](intervals.md#Count-days-as-years). It divides days by the length of each policy year, 365 or 366, so age increases by exactly 1 between anniversaries. If your census uses different names for `issue_date` and `issue_age`, change them in these functions too.

We'll start with `UniformDeaths()`, which spreads deaths evenly over the year.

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

`IntervalProbability()` puts the value returned by `uniform` directly into `expected`. The probability already accounts for the dates. If you supply `expected = 0.1`, every row gets 0.1 regardless of length, so use a function when the periods differ.

## Comparing the three assumptions

`ConstantForce()` holds the force of mortality steady throughout the year. Under `Balducci()` it falls as the year progresses. We can compare the three on the same rows. The dot in `uniform.(rows)` applies `uniform` to each row in turn.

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

In the first row we're near the end of the policy year. Uniform deaths give a higher probability than a constant force, and Balducci gives a lower one. In the fifth row, just after the anniversary on policy 3, the order reverses.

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

The totals are within about 0.5% of one another because the differences largely cancel here. You may see less cancellation if most policies enter or leave at the same point in the policy year.

As a check, we can supply the annual rates to `AnnualProbability()`. We should recover the constant force result on every row.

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

## Two policies with the same exposure

Suppose we observe two policies for the last six months of 2025. The policy issued January 1, 2025 is in the second half of its policy year. The one issued July 1, 2025 is in the first half. Their exposure dates are identical.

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

To make the difference easy to see, we'll use an annual rate of 0.3 for both.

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

Under uniform deaths, we expect equal numbers of deaths in equal periods for a group followed from issue. Fewer people are still alive later in the year, so each survivor faces a higher probability of death over the same length of time. That's why the January policy has the higher probability here. Balducci reverses the order. Only a constant force lets us use the annual rate and exposure alone.

The choice matters most at high rates. At `q = 0.01`, the half-year probabilities under uniform deaths and Balducci each differ by about 0.25% from the constant force probability. See [Events in a partial policy year](statistics.md#Events-in-a-partial-policy-year) for the effect on A/E at `q = 0.3`.

## When rates change on birthdays

If the table uses actual birthdays, measure age from birth instead of adding duration to issue age.

```@example within
function age_from_birth(birth_date, date)
    return yearfrac(birth_date, date, ActualActualPolicy(birth_date))
end

@assert age_from_birth(Date(1940, 7, 1), Date(2024, 7, 1)) == 84 # hide
age_from_birth(Date(1940, 7, 1), Date(2025, 1, 1))
```

When a row spans a birthday, `decrement` uses the appropriate rate on each side. You can keep the row intact.

## Checking survival against a valuation

Policy 1 stayed in force throughout 2024. To get its probability of surviving the year, multiply the conditional survival probabilities, `1 - expected`, across its rows.

```@example within
policy_rows = filter(r -> r.policy_id == 1, rows)
prod(1 - r.expected for r in policy_rows)
```

[LifeContingencies.jl](https://github.com/JuliaActuary/LifeContingencies.jl) uses the same assumptions, with `UniformDeaths()` as the default for a `SingleLife`. Add it with `Pkg.add("LifeContingencies")`. We should get the same survival probability from January 1, 2024 to January 1, 2025. Here we pass the time since issue on each date.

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

## Using the probabilities in a likelihood

For a row with probability `p`, [`study_loglikelihood`](@ref) adds `log(p)` for a death and `log(1 - p)` otherwise.

```@example within
@assert study_loglikelihood(uniform, rows) ≈ study_loglikelihood(:expected, rows) # hide
@assert study_loglikelihood(uniform, rows) ≈ sum(r -> r.actual == 1 ? log(r.expected) : log(1 - r.expected), rows) # hide
study_loglikelihood(uniform, rows)
```

The call `study_loglikelihood(:expected, rows)` gives the same result because `expected` already contains the probabilities. Use `:expected` this way only with `IntervalProbability()`. The other models require an annual probability or intensity.

## Exposure and the timing of exits

All three assumptions give the same exposure. A death gets exposure through the end of its row, capped at study end. `Balducci()` changes the probability but won't reproduce the [exposure rule](statistics.md#Events-in-a-partial-policy-year) of the Society of Actuaries (SOA) and its Individual Life Experience Committee (ILEC), which continues exposure to the next policy anniversary.

As with `AnnualProbability()`, a lapse ends exposure on its recorded date. Expected deaths are approximate when lapses and deaths compete within a row.

Each assumption distributes one annual rate over a year of age. If mortality improvement changes the rate on January 1, split there and use `AnnualProbability()`.

Neither probability model uses the timing of death within the row. To use it, choose `EventIntensity()` or [model each policy from issue](inception.md) for mortality that rises with age.
