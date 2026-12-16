# Model each policy from issue

Suppose you have five years of experience and want to project a new policy for 10 years. Some of the older policies in your study have already reached those later durations. How can you use their experience when you only see part of each policy's history?

We'll fit mortality by attained age and duration, and lapse by duration, in one Bayesian model. We'll use the same functions to simulate a census, fit the model and project a policy issued at age 45. The familiar A/E cells give us a way to check the fit.

## The policies in the study

Set up `examples/turing` as in [Partial pooling with Turing](turing.md). From the repository root, start a fresh Julia session with enough threads to run four chains in parallel.

```sh
julia --threads=4 --project=examples/turing
```

At the Julia prompt, load the model and the simulated census.

```julia
include("examples/turing/inception.jl")
length(census.policy_id)   # 26_597 policies
```

The file simulates 40,000 policies issued from 2000 to mid-2024 at ages 30 to 65. It follows each policy until death, lapse or December 31, 2024. For our study of 2020–2024, we keep the policies in force on January 1, 2020 and all later issues.

Here are the hazards (annual intensities) used in the simulation. With your own census, skip comparisons with these known values.

| Decrement | Hazard | True values |
|:---|:---|:---|
| Death | `exp(a + b * (age - 50) + s * (policy_year <= 2))` | `exp(a) = 0.004`, `b = 0.09`, `exp(s) = 0.6` |
| Lapse | `exp(l[min(policy_year, 3)])` | 10%, 7% and 4% in years 1, 2 and 3+ |

## When does exposure begin?

Consider a policy issued July 1, 2008 and still in force on January 1, 2020. It enters the study in its twelfth policy year. We need the issue date for duration and attained age. Should we count those earlier years as exposure?

We'll start at issue or January 1, 2020, whichever comes later. `EventIntensity()` counts time at risk through death, lapse or study end. `true_rate` returns the average mortality intensity over each row. Multiplying by exposure gives expected deaths, the integral of the hazard over that period.

```julia
study = Study(
    Anniversary(Year(1)),
    EventIntensity();
    study_start = Date(2020, 1, 1),
    study_end = Date(2024, 12, 31),
)

is_death(policy) = policy.status == :death
true_rate(r) = average_mortality(truth, entry_age(r), r.policy_year, r.exposure)

observed = exposure_table(study, census; event = is_death, expected = true_rate)
only(experience_summary(observed)).ae  # 0.976
```

Now see what happens if we remove `study_start` and count from issue for everyone.

```julia
from_issue = Study(
    Anniversary(Year(1)),
    EventIntensity();
    study_end = Date(2024, 12, 31),
)

inflated = exposure_table(
    from_issue,
    census;
    event = is_death,
    expected = true_rate,
)
only(experience_summary(inflated)).ae  # 0.47
```

Both studies have 1,139 deaths. The first has 102,388 exposure years. The second adds 160,000 years without adding a single death, and A/E falls from 0.976 to 0.47.

Think of the policy issued in 2008. Had the insured died before 2020, we'd never have seen the policy in our extract. Counting those earlier years as exposure introduces *immortal time bias*. Fitting the model to `inflated` would understate mortality by about half.

## One table for each decrement

A policy that lapses contributes time at risk to both studies and an event only to the lapse study. We'll use the original `study` for both tables and change which exit counts. `with_age` adds attained age at the start of each row.

```julia
is_lapse(policy) = policy.status == :lapse

deaths = with_age(exposure_table(study, census; event = is_death))
lapses = with_age(exposure_table(study, census; event = is_lapse))

length(deaths)                  # 125_063 rows
sum(r.actual for r in deaths)   # 1_139 deaths
sum(r.actual for r in lapses)   # 4_597 lapses
```

Between anniversaries the select multiplier and lapse rate stay constant. Calculating starting ages once saves the sampler from repeating the date arithmetic thousands of times.

## Mortality between anniversaries

In our Gompertz model, the log of the force of mortality rises linearly with age within each policy year. So the force at death differs from the average force over the time at risk.

The log likelihood in `inception.jl` uses both. For every row we subtract the integrated hazard. For a death we also add the log of the hazard at death. Using the midpoint rate of each observed row for both terms can give probabilities of death, lapse and survival that fail to sum to 1.

```julia
function mortality_loglikelihood(p, deaths)
    return sum(deaths) do r
        # Every row subtracts the mortality integrated over its time at risk.
        average = average_mortality(p, r.age, r.policy_year, r.exposure)
        integrated = average * r.exposure

        # A death adds the log mortality at the end of the row.
        at_end = log_mortality(p, r.age + r.exposure, r.policy_year)
        r.actual * at_end - integrated
    end
end
```

We know only the day of death, so we put the death at the end of that day. This overstates age by at most one day and changes the hazard by less than 0.03% under the rates used to simulate the census.

Splitting a row again leaves the likelihood unchanged if each part uses its own starting age. If you add a calendar year effect, split at January 1 with `Split(Anniversary(Year(1)), Calendar(Year(1)))`.

## Fitting mortality and lapse together

The lapse rate stays constant within each row, so we can use [`study_loglikelihood`](@ref) directly. We treat mortality and lapse as independent competing risks and add their log likelihoods. Each exit censors the other. A lapse ends our observation of mortality and a death ends our observation of lapse. If [lapse is antiselective](statistics.md#When-lapse-depends-on-health), model the dependence explicitly.

```julia
@model function policy_model(deaths, lapses)
    # Log mortality intensity at age 50, after the select period
    a ~ Normal(log(0.005), 1)

    # Gompertz slope per year of age
    b ~ Normal(0.08, 0.03)

    # Log select multiplier, policy years 1 and 2
    s ~ Normal(0, 0.5)

    # Log lapse intensity, policy years 1, 2 and 3+
    l ~ filldist(Normal(log(0.05), 1), 3)

    p = (; a, b, s, l)
    lapse_rate(r) = lapse(p, r.policy_year)

    ll_deaths = mortality_loglikelihood(p, deaths)
    ll_lapses = study_loglikelihood(lapse_rate, lapses)
    Turing.@addlogprob! (; loglikelihood = ll_deaths + ll_lapses)

    return p
end
```

The priors are weakly informative. They allow a wide range of rates while favoring plausible values. A Gompertz slope near 0.08 per year of age is typical of adult mortality. A standard deviation of 1 on a log intensity spans almost a factor of three either way. Centering age at 50 helps reduce the correlation between `a` and `b`.

### Starting the chains

By default, Turing's NUTS sampler starts uniformly on (−2, 2) in the unconstrained parameter space. That puts ultimate mortality at age 50 between 0.14 and 7.4 deaths per year of exposure and the age slope anywhere between −2 and 2. The likelihood can be extremely steep there. `InitFromPrior()` gives each chain a starting point drawn from the priors.

```julia
model = policy_model(deaths, lapses)

chains = sample(
    Xoshiro(2027),
    model,
    NUTS(1000, 0.8),
    MCMCThreads(),
    1000,  # draws per chain
    4;     # chains
    initial_params = fill(InitFromPrior(), 4),
)

display(Turing.summarystats(chains))
sum(chains[:numerical_error])
```

Check the [sampling diagnostics](turing.md#Sampling-diagnostics) before using the estimates. One run took about 200 seconds with four chains in parallel. It had no numerical errors, every `rhat` was at most 1.003 and the largest tree depth was 5.

## How well did we recover the rates?

`Turing.returned` gives us a named tuple of parameters for each posterior draw. We exponentiate the log intensities and the log select multiplier before calling `summarize` to get a mean and central 90% credible interval.

```julia
draws = vec(Turing.returned(model, chains))

summarize([exp(p.a) for p in draws])     # mortality intensity at 50
summarize([p.b for p in draws])          # Gompertz slope
summarize([exp(p.s) for p in draws])     # select multiplier

summarize([exp(p.l[1]) for p in draws])  # lapse, year 1
summarize([exp(p.l[2]) for p in draws])  # lapse, year 2
summarize([exp(p.l[3]) for p in draws])  # lapse, years 3+
```

| Quantity | Truth | Posterior mean | 90% interval | Crude rate in this sample |
|:---|---:|---:|---:|---:|
| Mortality intensity at 50, per 1,000 | 4.00 | 3.90 | 3.53–4.30 | |
| Gompertz slope `b` | 0.090 | 0.090 | 0.085–0.094 | |
| Select multiplier `exp(s)` | 0.60 | 0.71 | 0.55–0.88 | |
| Lapse, year 1 | 10.00% | 9.38% | 8.83%–9.96% | 9.4% |
| Lapse, year 2 | 7.00% | 6.29% | 5.80%–6.80% | 6.3% |
| Lapse, years 3+ | 4.00% | 3.92% | 3.81%–4.03% | 3.9% |

All three mortality intervals contain the true values. Relative to its size, the select multiplier has the widest interval. Only policy years 1 and 2 inform it directly, and we had just 51 deaths in those years.

The lapse intervals for years 1 and 2 fall below the true rates. The crude rates help explain why. In year 2, 448 policies lapsed against 498 expected under the true rate, a shortfall of 2.2 standard deviations.

In three simulations of two million policies each, lapse A/E against the true rates ranged from 0.996 to 1.004 in every policy year. This suggests sampling variation. With six parameters, one or two 90% intervals can easily miss the true values.

## A new policy issued at age 45

First we'll build a select and ultimate mortality table. For each policy year we want the probability of death for a life reaching that year, assuming no lapses.

```julia
# Probability of death in policy year k without lapses, for issue age 45
function mortality_rate(p, k)
    age = 45 + k - 1
    return 1 - exp(-average_mortality(p, age, k, 1))
end

for k in (1, 2, 3, 5, 10)
    rates = [1000 * mortality_rate(p, k) for p in draws]
    println("Policy year $k: ", summarize(rates))
end
```

Now allow for lapse. `projection` gives the share in force at the start of each year and the deaths and lapses during it. It integrates deaths over the year because mortality rises as the share in force falls. We project once for each posterior draw.

```julia
projections = [projection(p, 45) for p in draws]

# Share in force after 10 years
in_force_after(x) = last(x).inforce - last(x).death - last(x).lapse
summarize(in_force_after.(projections))

# Share with a death claim within 10 years
death_claims(x) = sum(r.death for r in x)
summarize(death_claims.(projections))
```

| Issue age 45 | Truth | Posterior mean | 90% interval |
|:---|---:|---:|---:|
| Death probability without lapses, policy year 1, per 1,000 | 1.60 | 1.84 | 1.45–2.28 |
| Policy year 2, per 1,000 | 1.75 | 2.02 | 1.58–2.49 |
| Policy year 3, per 1,000 | 3.19 | 3.12 | 2.79–3.46 |
| Policy year 5, per 1,000 | 3.82 | 3.73 | 3.37–4.11 |
| Policy year 10, per 1,000 | 5.98 | 5.83 | 5.37–6.31 |
| In force after 10 years | 58.9% | 60.1% | 59.4%–60.8% |
| Death claim within 10 years | 2.79% | 2.82% | 2.56%–3.08% |

The jump from year 2 to year 3 marks the end of the select period. Low early lapses raise projected persistency after 10 years to 60.1%, compared with 58.9% using the true rates from the simulation.

These intervals reflect uncertainty in the parameters only. To predict actual counts for a new block, also simulate the binomial variation in deaths and lapses.

## Checking the fit by policy year and age

A model can fit total deaths well and still miss a pattern by duration or age. For each band and posterior draw, `predictive_check` computes expected deaths on the observed exposure, then draws a Poisson count. The predictive range includes both parameter uncertainty and random variation in deaths.

```julia
function predictive_check(rng, band, label, deaths, draws)
    rows = filter(r -> band(r) == label, deaths)

    # Expected deaths in the band, for each posterior draw
    expected = map(draws) do p
        sum(rows) do r
            average_mortality(p, r.age, r.policy_year, r.exposure) * r.exposure
        end
    end

    replicated = [rand(rng, Poisson(e)) for e in expected]
    lower, upper = quantile(replicated, [0.05, 0.95])
    return (;
        label,
        actual = sum(r.actual for r in rows),
        expected = mean(expected),
        lower = floor(Int, lower),
        upper = ceil(Int, upper),
    )
end
```

The example file groups rows by policy year with `duration` and by attained age at the midpoint of the row with `age_band`.

```julia
rng = Xoshiro(5)
thinned = draws[1:10:end]

policy_years = [
    "Policy years 1–2",
    "Policy years 3–5",
    "Policy years 6–10",
    "Policy years 11+",
]
for label in policy_years
    println(predictive_check(rng, duration, label, deaths, thinned))
end

attained_ages = [
    "Attained age under 45",
    "Attained age 45–54",
    "Attained age 55–64",
    "Attained age 65+",
]
for label in attained_ages
    println(predictive_check(rng, age_band, label, deaths, thinned))
end
```

| Band | Actual deaths | Expected | 90% predictive range |
|:---|---:|---:|---:|
| Policy years 1–2 | 51 | 52.3 | 35–70 |
| Policy years 3–5 | 123 | 121.7 | 102–142 |
| Policy years 6–10 | 228 | 233.3 | 204–264 |
| Policy years 11+ | 737 | 731.2 | 672–794 |
| Attained age under 45 | 35 | 29.9 | 20–40 |
| Attained age 45–54 | 103 | 111.2 | 91–132 |
| Attained age 55–64 | 282 | 271.5 | 239–305 |
| Attained age 65+ | 719 | 725.9 | 668–784 |

Every count falls within its predictive range. A pattern of discrepancies could suggest a longer select period or a different mortality curve by age. Try revising the hazard and refitting the study.

Cells with few deaths draw on experience at other ages and durations through the shared hazards. Before extrapolating beyond the observed ages and durations, check the assumptions against the cells. We've assumed Gompertz mortality within and across rows, a two-year select period and independence of mortality and lapse.

## Running the study on a larger census

The time to evaluate the likelihood grows in proportion to the number of rows. Its gradient measures how the log likelihood changes with each parameter. Computing the gradient took 3.7 ms for both tables of 125,063 rows and about 61 ms for two tables of two million rows each. At that size the fit would take roughly an hour. If hazards depend only on discrete characteristics, you can total the experience for each distinct combination first without changing the likelihood.

From the repository root, `julia --threads=4 --project=examples/turing examples/turing/inception.jl` runs the fit. The tests in `examples/turing/checks.jl` verify that the exit and survival probabilities sum to 1, the gradient agrees with a hand calculation and splitting rows preserves the likelihood.
