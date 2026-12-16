# Partial pooling with Turing

Two deaths among 25 lives suggest higher mortality than two among 75. How much of that difference should we carry into next year's assumptions?

The [Bayesian study](bayesian.md) gave each group a separate estimate. We'll let both groups influence each estimate while allowing their annual probabilities to differ. This is *partial pooling*.

## Set up the examples

The examples use Turing 0.49. They need Julia 1.11 or later to load ExperienceAnalysis from this repository via `[sources]` in `examples/turing/Project.toml`. Run these commands in a terminal.

```sh
git clone https://github.com/JuliaActuary/ExperienceAnalysis.jl
cd ExperienceAnalysis.jl
julia --project=examples/turing -e 'using Pkg; Pkg.instantiate()'
julia --project=examples/turing examples/turing/checks.jl
julia --project=examples/turing
```

At the Julia prompt, load the census and models. This builds `at_risk` and `binary`, each with one row per person for all 100 lives, without starting the sampler.

```julia
include("examples/turing/study.jl")
```

## A check on the sampler

We'll use a method called Markov chain Monte Carlo (MCMC) to sample from the posterior. Each run of the sampler produces a *chain*, a sequence of related draws. We can check their average against a posterior mean we know exactly.

For a common intensity, `at_risk` gives us four deaths and 98 years at risk. The `common_intensity` model uses `Gamma(2, 1/50)`. Turing takes shape and **scale**, equivalent to `shape = 2, rate = 50` in `gamma_posterior`.

```julia
totals = experience_totals(at_risk)
exact = only(gamma_posterior(totals; shape = 2, rate = 50))

draws = sample(
    Xoshiro(81),
    common_intensity(totals),
    NUTS(500, 0.9),
    MCMCSerial(),
    2000,  # draws per chain
    4,     # chains
)

exact.mean, mean(draws[:m])
```

One run gave 0.04054 for the exact mean and 0.04064 by sampling. Some variation is natural. If the difference looks large, check the prior parameters, exposure units and sampling diagnostics before continuing.

## Separate annual probabilities

Now suppose we know only who died by September 30, 2024. In `binary` all 100 lives enter January 1. The four deaths and 96 survivors each contribute 274 days through September 30. There are no other exits.

Under the constant force assumed by `AnnualProbability()`, an annual probability `q` gives `1 - (1 - q)^t` over `t` years. We can solve for `q` separately for each group.

```julia
t = 274 / 366                  # years observed
died = [2 / 75, 2 / 25]        # share of each group that died

unpooled = 1 .- (1 .- died) .^ (1 / t)
```

The separate annual estimates are about 3.55% and 10.54%. This shortcut requires equal observation periods. Keep individual rows when exposures differ.

## How the groups share experience

Here's the model we loaded from `study.jl`. Both groups help estimate `center`, the typical log odds of death, and `spread`, how much groups vary around that center. A small spread pulls the estimated probabilities closer together.

```julia
@model function pooled_probability(rows, n_groups)
    center ~ Normal(-3, 1)
    spread ~ Exponential(0.5)
    z ~ filldist(Normal(), n_groups)
    annual_q = @. inv(1 + exp(-(center + spread * z)))
    ll = study_loglikelihood(rows) do row
        annual_q[row.group]
    end
    Turing.@addlogprob! (; loglikelihood = ll)
    return annual_q
end
```

The `~` lines specify the priors. A value of −3, the prior mean for `center`, corresponds to a probability of about 4.7%. The exponential prior for `spread` has mean 0.5. For each group we multiply a standard normal draw `z` by `spread` and add it to `center`. The inverse logit converts those log odds to an annual probability.

Group IDs must index `annual_q`, here 1 and 2. The `do` block picks the group probability for each row. `study_loglikelihood` adjusts for partial years, and `loglikelihood` keeps the data contribution separate from the prior. Building the rows outside the model saves repeating the date calculations at every draw.

## Sampling diagnostics

```julia
model = pooled_probability(binary, 2)

chains = sample(
    Xoshiro(82),
    model,
    NUTS(1000, 0.99),
    MCMCSerial(),
    2000,  # draws per chain
    4,     # chains
)

display(Turing.summarystats(chains))
sum(chains[:numerical_error])
```

Investigate warnings before using the estimates.

- A *divergence* means the sampler lost numerical accuracy and may have missed part of the posterior. Check `numerical_error`.
- `rhat` near one suggests the chains agree.
- The *effective sample size* estimates how many independent draws would give comparable precision. Check both the center and tails of the distribution.
- Monte Carlo error measures uncertainty from using a finite number of draws. It should be small relative to the precision you need.

One run had no numerical errors and all four `rhat` values were below 1.01.

## Annual probabilities and death counts

At each draw, `Turing.returned` evaluates the model's return value, the two annual probabilities. This puts the draws on the probability scale before we take means and quantiles. `group_estimates` combines iterations and chains to give each group's mean and central 95% credible interval.

```julia
probabilities = Turing.returned(model, chains)
group_estimates(probabilities)
```

Here are results from four chains with 2,000 retained draws each.

| Group | Deaths by September 30 | Separate annual estimate | Pooled posterior mean | 95% credible interval |
|:---|---:|---:|---:|---:|
| 1 | 2 of 75 | 3.55% | 4.88% | 1.36%–10.38% |
| 2 | 2 of 25 | 10.54% | 6.40% | 1.80%–15.90% |

The smaller group's estimate moves further toward the shared center. Two deaths per group leave considerable uncertainty about the difference. Since we have only two groups, try another prior for `spread` and see how much the results change.

Would the fitted model often produce counts like ours? For each draw, convert the annual probabilities back to the study period and simulate a binomial death count per group.

```julia
rng = Xoshiro(83)

for (group, lives) in enumerate([75, 25])
    replicated = map(vec(probabilities)) do q
        p = 1 - (1 - q[group])^t
        rand(rng, Binomial(lives, p))
    end
    println("Group $group: ", quantile(replicated, [0.025, 0.5, 0.975]))
end
```

The central 95% predictive ranges in this run were 0–8 deaths for group 1 and 0–4 for group 2. Both include the two deaths we saw. Unusual counts can reveal a poor fit, but so few events give us little power to detect one.

From the repository root, `julia --project=examples/turing examples/turing/study.jl` runs both fits. The separate checks compare likelihoods and derivatives with analytical values and verify that summaries include every chain.

[Model each policy from issue](inception.md) fits mortality and lapse together.
