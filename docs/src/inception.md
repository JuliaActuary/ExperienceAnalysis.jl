# Model each policy from issue

**Can one model of each policy's life replace a grid of A/E cells?** A traditional study divides experience into cells and compares each cell with a table. Here we write hazards for death and lapse as functions of attained age and time since issue. Every policy contributes the part of its life the study observed. One Bayesian fit gives smooth select and ultimate rates, a projection for a new policy with credible intervals and checks against the familiar cells.

This tutorial uses the example environment from [Partial pooling with Turing](turing.md). The census is simulated from known hazards, so you can compare the fit with the truth. With your own data, replace the census and keep the remaining steps.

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
|---|---|---|
| Death | `exp(a + b * (age - 50) + s * (policy_year <= 2))` | `exp(a) = 0.004`, `b = 0.09`, `exp(s) = 0.6` |
| Lapse | `exp(l[min(policy_year, 3)])` | 10%, 7% and 4% in years 1, 2 and 3+ |

## 2. Observe each policy from study entry

"From issue" describes the model, not the exposure. A policy issued on July 1, 2008 and still in force in 2020 enters the study in its twelfth policy year. The model knows its duration and attained age. The years before 2020 are not exposure, because only survivors could appear in the extract. Counting that time is called immortal time bias.

```julia
study = Study(Anniversary(Year(1)), EventIntensity();
              study_start=Date(2020), study_end=Date(2024, 12, 31))
is_death(r) = r.status == :death
truth_rate(r) = mortality(truth, midpoint_age(r), r.policy_year)

observed = exposure_table(study, census; event=is_death, expected=truth_rate)
from_issue = Study(Anniversary(Year(1)), EventIntensity(); study_end=Date(2024, 12, 31))
inflated = exposure_table(from_issue, census; event=is_death, expected=truth_rate)
only(experience_summary(observed)).ae, only(experience_summary(inflated)).ae
```

Both tables contain the same 1,139 deaths. Against the true hazards, the study window gives A/E of 0.976 on 102,388 exposure years. Starting exposure at issue adds 160,000 years in which no death could have been recorded, and A/E falls to 0.47. A model fitted to the inflated table would understate mortality by about half.

`EventIntensity()` is the right observation model here. Each row contributes `actual * log(m) - m * t`, where `m` is the hazard and `t` the time at risk. Summed over a policy's rows, this is the survival likelihood for a hazard that is constant within each row, with entry at the study start or issue and exit at death, lapse or study end.

## 3. Build one table per decrement

Deaths and lapses share the same time at risk. Only the event flag differs, so build two tables with the same study. Then add the attained age at the middle of each row.

```julia
deaths = with_age(exposure_table(study, census; event=r -> r.status == :death))
lapses = with_age(exposure_table(study, census; event=r -> r.status == :lapse))
length(deaths), sum(r.actual for r in deaths), sum(r.actual for r in lapses)
# (125063, 1139, 4597)
```

Anniversary rows keep `policy_year` constant within each row, so the select and lapse terms are exact. Attained age changes during the row. The model evaluates mortality at the midpoint. For a Gompertz slope of 0.09, this approximates the integrated hazard over a year to within about 0.03%. Refine the schedule, for example with `refine(Anniversary(Year(1)), Calendar(Year(1)))` or `Anniversary(Month(1))`, if hazards change faster or if a calendar-year term enters the model.

Compute covariates once, outside the model. The sampler then evaluates the likelihood thousands of times without repeating any date arithmetic.

## 4. Write the model

```julia
@model function policy_model(deaths, lapses)
    a ~ Normal(log(0.005), 1)             # log mortality intensity at 50, ultimate
    b ~ Normal(0.08, 0.03)                # Gompertz slope per year of age
    s ~ Normal(0, 0.5)                    # log select multiplier, policy years 1-2
    l ~ filldist(Normal(log(0.05), 1), 3) # log lapse intensity, years 1, 2 and 3+
    p = (; a, b, s, l)
    ll = study_loglikelihood(r -> mortality(p, r.age, r.policy_year), deaths) +
         study_loglikelihood(r -> lapse(p, r.policy_year), lapses)
    Turing.@addlogprob! (; loglikelihood=ll)
    return p
end
```

- The priors are weakly informative. A Gompertz slope near 0.08 per year of age is typical of adult mortality. A standard deviation of 1 on a log intensity spans almost a factor of three either way.
- Centering age at 50 keeps `a` and `b` from being strongly correlated.
- The two likelihoods add because deaths and lapses are treated as independent competing risks. Each decrement censors the other. If lapse is antiselective, model the dependence explicitly.
- `mortality` and `lapse` are ordinary functions. The same functions generate the census, define the likelihood and project new policies.

## 5. Sample

```julia
model = policy_model(deaths, lapses)
chains = sample(Xoshiro(2027), model, NUTS(1000, 0.8), MCMCThreads(), 1000, 4;
                initial_params=fill(InitFromPrior(), 4))
display(Turing.summarystats(chains))
sum(chains[:numerical_error])
```

Turing's default initial values are uniform on (−2, 2) in the unconstrained space. That would put mortality at age 50 between 0.14 and 7.4 deaths per year of exposure, and the age slope anywhere between −2 and 2, where the likelihood is extremely steep. `InitFromPrior()` starts each chain from a prior draw instead.

One run took about 95 seconds with four chains in parallel. A gradient over both tables of 125,063 rows takes 1.6 ms. There were no numerical errors, every `rhat` was at most 1.004 and the largest tree depth was 6.

## 6. Compare the posterior with the truth

`Turing.returned` gives the named tuple of parameters for each draw. `summarize` reports a posterior mean and central 90% interval.

```julia
draws = vec(Turing.returned(model, chains))
summarize(exp.(getproperty.(draws, :a)))
summarize(getproperty.(draws, :b))
summarize(exp.(getproperty.(draws, :s)))
[summarize([exp(p.l[k]) for p in draws]) for k in 1:3]
```

| Quantity | Truth | Posterior mean | 90% interval | Crude rate in this sample |
|---|---:|---:|---:|---:|
| Mortality intensity at 50, per 1,000 | 4.00 | 4.08 | 3.69–4.48 | |
| Gompertz slope `b` | 0.090 | 0.087 | 0.083–0.092 | |
| Select multiplier `exp(s)` | 0.60 | 0.69 | 0.54–0.85 | |
| Lapse, year 1 | 10.0% | 9.4% | 8.8%–9.9% | 9.4% |
| Lapse, year 2 | 7.0% | 6.3% | 5.8%–6.8% | 6.3% |
| Lapse, years 3+ | 4.0% | 3.9% | 3.8%–4.0% | 3.9% |

The mortality parameters cover the truth. The early lapse intervals do not. In this sample 448 policies lapsed in their second year against 498 expected under the true rate, a shortfall of 2.2 standard deviations. The posterior describes the experience in this sample, which ran light. Three simulations of two million policies each put lapse A/E against the true rates between 0.996 and 1.004 in every policy year, so the shortfall is sampling variation. With six parameters, one or two 90% intervals missing the truth is not unusual.

The select multiplier has the widest interval. Only 51 deaths occurred in policy years 1 and 2. The model borrows the age slope from all durations, so those deaths inform the select level alone.

## 7. Project a new policy from issue

The fitted hazards describe a policy for its whole life, not only the cells observed. For a policy issued at age 45, `projection` gives the share in force at the start of each policy year and the deaths and lapses during it. Apply it to every draw to carry parameter uncertainty into the projection.

```julia
single_decrement(p, k) = -expm1(-mortality(p, 45 + k - 0.5, k))
[summarize([1000 * single_decrement(p, k) for p in draws]) for k in (1, 2, 3, 5, 10)]

projections = [projection(p, 45) for p in draws]
summarize([last(x).inforce - last(x).death - last(x).lapse for x in projections])
summarize([sum(r.death for r in x) for x in projections])
```

| Issue age 45 | Truth | Posterior mean | 90% interval |
|---|---:|---:|---:|
| Mortality rate, policy year 1, per 1,000 | 1.60 | 1.89 | 1.49–2.33 |
| Mortality rate, policy year 2 | 1.75 | 2.06 | 1.63–2.54 |
| Mortality rate, policy year 3 | 3.19 | 3.27 | 2.93–3.63 |
| Mortality rate, policy year 5 | 3.82 | 3.90 | 3.51–4.29 |
| Mortality rate, policy year 10 | 5.98 | 6.02 | 5.54–6.50 |
| In force after 10 years | 58.9% | 60.0% | 59.3%–60.8% |
| Death claim within 10 years | 2.79% | 2.92% | 2.66%–3.18% |

The mortality rates form a select and ultimate table with uncertainty attached. The jump from year 2 to year 3 is the end of the select period. The persistency interval inherits the light early lapses from step 6. These intervals reflect uncertainty in the parameters only. For a block of new policies, also simulate the binomial variation in deaths and lapses.

## 8. Check the model against cells

A/E by cell remains a useful diagnostic. For each band, `predictive_check` compares actual deaths with the counts the fitted model predicts. For each posterior draw it computes expected deaths in the band, then draws a Poisson count, so the range includes both parameter uncertainty and random variation. The example file defines it, along with the bands `duration` and `age_band`:

```julia
function predictive_check(rng, band, labels, deaths, draws)
    map(labels) do label
        rows = filter(r -> band(r) == label, deaths)
        expected = [sum(r -> mortality(p, r.age, r.policy_year) * r.exposure, rows) for p in draws]
        replicated = [rand(rng, Poisson(e)) for e in expected]
        lower, upper = quantile(replicated, [0.05, 0.95])
        (; label, actual=sum(r.actual for r in rows), expected=mean(expected),
           range=(floor(Int, lower), ceil(Int, upper)))
    end
end
```

```julia
rng = Xoshiro(5)
thinned = draws[1:10:end]
[predictive_check(rng, duration, ["Policy years 1–2", "Policy years 3–5",
                                  "Policy years 6–10", "Policy years 11+"], deaths, thinned);
 predictive_check(rng, age_band, ["Attained age under 45", "Attained age 45–54",
                                  "Attained age 55–64", "Attained age 65+"], deaths, thinned)]
```

| Band | Actual deaths | Expected | 90% predictive range |
|---|---:|---:|---:|
| Policy years 1–2 | 51 | 52.4 | 36–71 |
| Policy years 3–5 | 123 | 124.1 | 105–146 |
| Policy years 6–10 | 228 | 236.0 | 209–266 |
| Policy years 11+ | 737 | 726.2 | 672–782 |
| Attained age under 45 | 35 | 31.7 | 22–43 |
| Attained age 45–54 | 103 | 115.4 | 97–136 |
| Attained age 55–64 | 282 | 275.4 | 243–309 |
| Attained age 65+ | 719 | 716.3 | 654–775 |

Every band falls within its predictive range. A band outside its range points to a missing term, such as a longer select period or a different age shape. Add the term to the hazard and refit. You need not adjust the cell.

## When to use this approach

- **It uses all the data at once.** Thin cells borrow strength through the shape of the hazard, and the posterior quantifies what remains uncertain.
- **The assumptions are explicit.** Gompertz ageing, a two-year select period and independent lapse are choices you can test and revise. A cell study makes similar choices implicitly when it graduates or blends rates.
- **It projects directly.** The same functions give a table, a projection or a cash-flow model input.
- **Mind the approximations.** Hazards are constant within each row, and lapses are independent of mortality. Check the shape against cells before relying on extrapolation beyond the observed ages and durations.
- **Scale.** Likelihood cost is linear in rows. A gradient over two tables of two million rows each takes about 28 ms, so the same fit at that size would take roughly half an hour. If the hazard depends only on discrete covariates, rows with identical covariates can be summed first without changing the likelihood.

The CI checks in `examples/turing/checks.jl` compare this model's likelihood and gradient with the closed-form score of the piecewise-exponential likelihood. To run the fit as a script, use `julia --threads=4 --project=examples/turing examples/turing/inception.jl`.
