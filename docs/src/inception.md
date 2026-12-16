# Model each policy from issue

**Can one model of each policy's life replace a grid of A/E cells?** A traditional study divides experience into cells and compares each cell with a table. Here we write hazards for death and lapse as functions of attained age and time since issue. Every policy contributes the part of its life the study observed. One Bayesian fit gives smooth select and ultimate rates, a projection for a new policy with credible intervals and checks against the familiar cells.

This tutorial uses the example environment from [Partial pooling with Turing](turing.md). The census is simulated from known hazards, so you can compare the fit with the truth. With your own data, replace the census and skip the comparisons with the true hazards.

## 1. Load the example

Set up `examples/turing` as described in the [Turing tutorial](turing.md). Start Julia with several threads so the four chains run in parallel, then include the example in a fresh session.

```sh
julia --threads=4 --project=examples/turing
```

```julia
include("examples/turing/inception.jl")
length(census.policy_id)   # 26_597 policies
```

The file simulates 40,000 policies issued from 2000 to mid-2024, with issue ages 30 to 65. It follows each from issue to death, lapse or December 31, 2024. Then it keeps what an insurer would hold for a study of 2020–2024: policies in force on January 1, 2020, plus later issues. Policies that left before 2020 are absent, as they would be in an in-force extract.

The generating hazards are annual intensities:

| Decrement | Hazard | True values |
|:---|:---|:---|
| Death | `exp(a + b * (age - 50) + s * (policy_year <= 2))` | `exp(a) = 0.004`, `b = 0.09`, `exp(s) = 0.6` |
| Lapse | `exp(l[min(policy_year, 3)])` | 10%, 7% and 4% in years 1, 2 and 3+ |

## 2. Observe each policy from study entry

"From issue" describes the model, not the exposure. A policy issued on July 1, 2008 and still in force in 2020 enters the study in its twelfth policy year. The model knows its duration and attained age. The years before 2020 are not exposure, because only survivors could appear in the extract. Counting that time is called immortal time bias.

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

Now start the exposure at issue instead, to see the bias:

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

Mortality rises with age during each row. `EventIntensity()` multiplies a rate by exposure, so `true_rate` returns the average mortality over the row, and expected deaths are the integrated mortality.

Both tables contain the same 1,139 deaths. The study window has 102,388 exposure years. Starting exposure at issue adds 160,000 years in which no death could have been recorded, and A/E falls from 0.976 to 0.47. A model fitted to the inflated table would understate mortality by about half.

`EventIntensity()` is the right observation model here. It exposes each policy from the study start or issue to its death, lapse or study end, so each row holds the time at risk that the survival likelihood in step 4 needs.

## 3. Build one table per decrement

Deaths and lapses share the same time at risk. Only the event flag differs, so build two tables with the same study. Then add the attained age at the start of each row.

```julia
is_lapse(policy) = policy.status == :lapse

deaths = with_age(exposure_table(study, census; event = is_death))
lapses = with_age(exposure_table(study, census; event = is_lapse))

length(deaths)                  # 125_063 rows
sum(r.actual for r in deaths)   # 1_139 deaths
sum(r.actual for r in lapses)   # 4_597 lapses
```

Anniversary rows keep `policy_year` constant within each row, so the select multiplier and the lapse rate are constant too. Attained age rises during the row, and mortality rises with it. The model integrates mortality from the age at the start of the row to its end. Splitting rows further, with their own starting ages, leaves the likelihood unchanged. Split at January 1, for example with `Split(Anniversary(Year(1)), Calendar(Year(1)))`, if a calendar-year term enters the model.

Compute covariates once, outside the model. The sampler then evaluates the likelihood thousands of times without repeating any date arithmetic.

## 4. Write the model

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

The Turing model sets the priors and adds the two likelihoods:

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

- A survival likelihood has two parts. Every row subtracts the hazard integrated over its time at risk. A death adds the log of the hazard at the moment of death. [`study_loglikelihood`](@ref) does this for a rate that is constant within each row, such as the lapse rate. Mortality changes within a row, so `mortality_loglikelihood` uses its integral and its value at the end of the row. Using one mortality rate for both parts, such as the rate at the middle of the row, would give probabilities that do not add up to 1.
- Deaths are recorded to the day. The likelihood places each death at the end of its last exposed day, so the age at death is at most one day too high. This changes its hazard by less than 0.03%.
- The priors are weakly informative. A Gompertz slope near 0.08 per year of age is typical of adult mortality. A standard deviation of 1 on a log intensity spans almost a factor of three either way.
- Centering age at 50 keeps `a` and `b` from being strongly correlated.
- The two likelihoods add because deaths and lapses are treated as independent competing risks. Each decrement censors the other. If lapse is antiselective, model the dependence explicitly.
- The hazard functions are ordinary Julia functions. The same functions generate the census, define the likelihood and project new policies.

## 5. Sample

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

Turing's default initial values are uniform on (−2, 2) in the unconstrained space. That would put mortality at age 50 between 0.14 and 7.4 deaths per year of exposure, and the age slope anywhere between −2 and 2, where the likelihood is extremely steep. `InitFromPrior()` starts each chain from a prior draw instead.

One run took about 200 seconds with four chains in parallel. A gradient over both tables of 125,063 rows takes 3.7 ms. There were no numerical errors, every `rhat` was at most 1.003 and the largest tree depth was 5.

## 6. Compare the posterior with the truth

`Turing.returned` gives the named tuple of parameters for each draw. `summarize` reports a posterior mean and central 90% interval.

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

The intervals for all three mortality parameters cover the truth. The lapse intervals for years 1 and 2 fall short of it. In this sample 448 policies lapsed in their second year against 498 expected under the true rate, a shortfall of 2.2 standard deviations. The posterior describes the experience in this sample, which ran light. Three simulations of two million policies each put lapse A/E against the true rates between 0.996 and 1.004 in every policy year, so the shortfall is sampling variation. With six parameters, one or two 90% intervals missing the truth is not unusual.

The select multiplier has the widest interval relative to its size. Only 51 deaths occurred in policy years 1 and 2, and only those years inform it directly.

## 7. Project a new policy from issue

The fitted hazards describe a policy for its whole life, not only the cells observed. For a policy issued at age 45, `projection` gives the share in force at the start of each policy year and the deaths and lapses during it. It integrates deaths over each year, because mortality rises and the number in force falls during the year. Apply it to every draw to carry parameter uncertainty into the projection.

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

These probabilities form a select and ultimate table with uncertainty attached. The jump from year 2 to year 3 is the end of the select period. The persistency interval inherits the light early lapses from step 6. These intervals reflect uncertainty in the parameters only. For a block of new policies, also simulate the binomial variation in deaths and lapses.

## 8. Check the model against cells

A/E by cell remains a useful diagnostic. For each band, `predictive_check` compares actual deaths with the counts the fitted model predicts. For each posterior draw it computes expected deaths in the band, then draws a Poisson count, so the range includes both parameter uncertainty and random variation. The example file defines it, along with the bands `duration` and `age_band`:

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

Every band falls within its predictive range. A band outside its range points to a missing term, such as a longer select period or a different age shape. Add the term to the hazard and refit. You need not adjust the cell.

## When to use this approach

- **It uses all the data at once.** Thin cells borrow strength through the shape of the hazard, and the posterior quantifies what remains uncertain.
- **The assumptions are explicit.** Gompertz ageing, a two-year select period and independent lapse are choices you can test and revise. A cell study makes similar choices implicitly when it graduates or blends rates.
- **It projects directly.** The same functions give a table, a projection or a cash-flow model input.
- **Mind the assumptions.** Mortality follows the Gompertz shape within and between rows, and lapses are independent of mortality. Check the shape against cells before relying on extrapolation beyond the observed ages and durations.
- **Scale.** Likelihood cost is linear in rows. A gradient over two tables of two million rows each takes about 61 ms, so the same fit at that size would take roughly an hour. If the hazard depends only on discrete covariates, rows with identical covariates can be summed first without changing the likelihood.

The automated checks in `examples/turing/checks.jl` confirm that the likelihood is a proper probability distribution, that its gradient matches a hand-derived one and that splitting rows does not change it. To run the fit as a script, use `julia --threads=4 --project=examples/turing examples/turing/inception.jl`.
