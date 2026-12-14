# Bayesian studies

Use the same census and study window for point estimates and a likelihood. Each row from [`exposure_table`](@ref) records its `rate_basis`. Choose that basis before fitting the model, because the target event receives different exposure under the two conventions. Both methods below use unweighted events. A face amount is not an event count.

## Estimate an annual intensity

Four of 100 lives die halfway through a leap year. The remaining 96 contribute a year each, for 98 years at risk. The illustrative prior has mean 0.04 per year and contributes 50 years to the posterior denominator.

```@example posterior
using Dates, ExperienceAnalysis
census = [(issue_date=Date(2024), end_date=i <= 4 ? Date(2024, 7, 1) : Date(2024, 12, 31),
           event=i <= 4, group=i % 4 == 0 ? 2 : 1) for i in 1:100]
basis = ExperienceAnalysis.Anniversary(Year(1))
at_risk = exposure_table(basis, census; rate_basis=:intensity, expected=0.04)
post = only(gamma_posterior(at_risk; shape=2, rate=50))
@assert post.events == 4 && post.offset == 98
@assert post.mean ≈ 6/148
post
```

The [Gamma–Poisson update](https://cran.rstudio.com/web/packages/glmbayes/vignettes/Chapter-02-S04.html) adds events to the prior shape and time at risk to the prior rate. The same parameter-dependent likelihood arises under a constant event intensity with independent censoring, using the recorded inclusive exposure as time at risk. This is a continuous-time approximation when dates are rounded to days. The bounds are equal-tailed posterior credible limits. For posterior draws in Distributions.jl, use `Gamma(post.shape, inv(post.rate))` because its second argument is scale.

## Estimate an A/E multiplier

Use expected events as the denominator when the parameter multiplies each row's baseline intensity. The prior below is centered at one. With `by`, each group receives its own independent update with the same prior.

```@example posterior
relative = only(gamma_posterior(at_risk; shape=2, rate=2, offset=:expected))
@assert relative.offset ≈ 98 * 0.04
@assert relative.mean ≈ 6 / (2 + 98 * 0.04)
gamma_posterior(at_risk; shape=2, rate=2, offset=:expected, by=:group, level=0.90)
```

The baseline is treated as fixed. An event under a zero baseline is impossible for any finite multiplier. Check the assumption lookup if this occurs. A group with neither events nor expected events retains its prior.

## Model probabilities with partial pooling

For a binary interval outcome, an annual probability `q` implies survival `(1-q)^t` over `t` exposure years. Deaths and survivors share the study cutoff. This likelihood uses the event indicator within the window. Use intensity rows if you want to model event timing. For informative competing exits, model their dependence explicitly.

```@example posterior
binary = exposure_table(basis, census; rate_basis=:probability, study_end=Date(2024, 9, 30))
@assert all(r -> r.to == Date(2024, 9, 30), binary)
p = 1 - (1 - 0.04)^(274 / 366)
@assert study_loglikelihood(0.04, binary) ≈ 4 * log(p) + 96 * log1p(-p)
study_loglikelihood(r -> r.group == 1 ? 0.04 : 0.03, binary)
```

With Turing, estimate a shared center and spread across group log odds. Compute the exposure table once, outside the model. The function supplied to [`study_loglikelihood`](@ref) returns each row's annual probability. [DynamicPPL's likelihood accumulator](https://turinglang.org/DynamicPPL.jl/stable/api/) keeps the likelihood separate from the prior.

```julia
using Turing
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

The [runnable example](https://github.com/JuliaActuary/ExperienceAnalysis.jl/tree/master/examples/turing) includes both the common intensity and partially pooled models. From the repository root with a current Julia release, run the following commands.

```sh
julia --project=examples/turing -e 'using Pkg; Pkg.develop(path=pwd()); Pkg.instantiate()'
julia --project=examples/turing examples/turing/checks.jl
julia --project=examples/turing examples/turing/study.jl
```

The checks compare likelihoods and derivatives against analytical values. The sampler example runs one chain for illustration. For an assumption study, examine multiple chains, convergence diagnostics, and posterior predictive checks by group and observation window.
