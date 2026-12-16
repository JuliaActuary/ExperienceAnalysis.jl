# Partial pooling with Turing

**How much should two groups with different amounts of data learn from one another?** First check the sampler against the exact answer from the [Bayesian tutorial](bayesian.md). Then fit annual probabilities with a shared distribution across groups. This second model changes both the observation window and the quantity being estimated.

## 1. Load the example

The example files are in the package repository, so download it first. They have their own environment with Turing 0.49, which needs Julia 1.11 or later. Run these commands in a terminal.

```sh
git clone https://github.com/JuliaActuary/ExperienceAnalysis.jl
cd ExperienceAnalysis.jl
julia --project=examples/turing -e 'using Pkg; Pkg.instantiate()'
julia --project=examples/turing examples/turing/checks.jl
julia --project=examples/turing
```

At the Julia prompt, load the census and model definitions. Including the file prepares the data without starting the sampler.

```julia
include("examples/turing/study.jl")
@assert length(census) == 100
@assert sum(r.actual for r in at_risk) == 4
```

The file sets up two tables from the same census. Each has one row per person here. In your own study, construct the tables once outside the model. The inputs to `study_loglikelihood` can then change at each draw without repeating the date calculations.

## 2. Check the sampler against a known answer

The model `common_intensity` places a Gamma prior on the intensity. Turing uses shape and **scale**, so `Gamma(2, 1/50)` corresponds to `shape=2, rate=50` in `gamma_posterior`. Pooling the observations first makes each likelihood evaluation depend on two numbers, four deaths and 98 years at risk.

```julia
totals = experience_totals(at_risk)
exact = only(gamma_posterior(totals; shape=2, rate=50))
draws = sample(Xoshiro(81), common_intensity(totals),
               NUTS(500, 0.9), MCMCSerial(), 2000, 4)
(exact_mean=exact.mean, sampled_mean=mean(draws[:m]))
```

One run gave 0.04054 analytically and 0.04064 by sampling. Expect some Monte Carlo variation. A large discrepancy is a reason to check the prior parameterization, exposure units and sampling diagnostics before fitting a more complex model.

## 3. Change to a binary observation window

Suppose we only know whether each person died by **September 30**. We now model a probability. The example creates `binary` with `AnnualProbability()` and an inclusive study end of September 30, 2024. All 100 lives enter January 1. Four deaths and 96 survivors share the same window of 274 days. No other exits occur.

```julia
@assert all(r -> r.until == Date(2024, 10, 1) && r.exposure == 274/366, binary)
p = 1 - (1 - 0.04)^(274 / 366)
@assert study_loglikelihood(0.04, binary) ≈ 4 * log(p) + 96 * log1p(-p)
unpooled = 1 .- (1 .- [2/75, 2/25]).^(366/274)
```

For annual probability `q`, the probability over `t` years is `1 - (1 - q)^t`. Inverting this formula gives separate annual estimates of about 3.55% and 10.54%. The shortcut works here because all windows have the same length. Keep individual rows when exposures differ. The common intensity from step 2 answers a different question.

## 4. Share information on the log-odds scale

The file you included defines this model. Read it to see where the package likelihood enters Turing.

```julia
@model function pooled_probability(rows, n_groups)
    center ~ Normal(-3, 1)
    spread ~ Exponential(0.5)
    z ~ filldist(Normal(), n_groups)
    annual_q = @. inv(1 + exp(-(center + spread * z)))
    ll = study_loglikelihood(rows) do row
        annual_q[row.group]
    end
    Turing.@addlogprob! (; loglikelihood=ll)
    return annual_q
end
```

- `center` is the shared center of group log odds. Its prior is centered at −3, which corresponds to a probability of about 4.7%.
- `spread` controls how much the groups can differ. The exponential prior has mean 0.5. With only two groups, check sensitivity to this choice.
- `z` gives each group a standard normal deviation. The inverse logit maps each resulting log odds to a probability. Group identifiers must index `annual_q`, here 1 and 2.
- The callback supplies an annual probability for each row. The package handles partial years. The named `loglikelihood` contribution keeps the likelihood separate from the prior.

## 5. Sample and inspect the fit

```julia
model = pooled_probability(binary, 2)
chains = sample(Xoshiro(82), model, NUTS(1000, 0.99), MCMCSerial(), 2000, 4)
display(Turing.summarystats(chains))
sum(chains[:numerical_error])
```

Check for divergent transitions, agreement among chains (`rhat` near one), effective sample sizes for the center and tails, and small Monte Carlo errors relative to the precision you need. Investigate warnings before interpreting estimates. In one run there were no numerical errors and all four parameter estimates of `rhat` were below 1.01.

## 6. Recover and interpret annual probabilities

`Turing.returned` evaluates the model's return value at each posterior draw. Transform each draw to a probability before taking means and quantiles. The helper `group_estimates` combines iterations and chains and returns the mean and central 95% interval for each group.

```julia
probabilities = Turing.returned(model, chains)
group_estimates(probabilities)
```

Illustrative results from four chains with 2,000 retained draws each are shown below.

| Group | Deaths by September 30 | Separate annual estimate | Pooled posterior mean | 95% credible interval |
|:---|---:|---:|---:|---:|
| 1 | 2 of 75 | 3.55% | 4.88% | 1.36%–10.38% |
| 2 | 2 of 25 | 10.54% | 6.40% | 1.80%–15.90% |

The smaller group moves further toward the shared center. Both intervals are wide. With only two deaths per group, the apparent difference in annual probabilities is uncertain.

As a final check, simulate counts for another set of groups with the same sizes and follow-up. Each draw uses a new probability from the fitted model and a new binomial count.

```julia
rng = Xoshiro(83)
for (group, n) in enumerate((75, 25))
    replicated = [rand(rng, Binomial(n, 1 - (1 - q[group])^(274/366)))
                  for q in vec(probabilities)]
    println((group=group, observed=2, predicted=quantile(replicated, [0.025, 0.5, 0.975])))
end
```

In this run, the central 95% predictive ranges were 0–8 deaths for group 1 and 0–4 for group 2. Both include the two observed deaths. Unusual counts can signal a poor fit. With so few events, this check alone cannot establish that the model is adequate. Try changing the spread prior and repeating the fit.

To run the two fits together from the repository root, use `julia --project=examples/turing examples/turing/study.jl`. The separate checks compare likelihoods and derivatives with analytical values and verify that summaries use all chains.

Next, [Model each policy from issue](inception.md) fits mortality and lapse hazards from issue for every policy in one model.
