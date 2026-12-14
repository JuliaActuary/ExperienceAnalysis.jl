# ExperienceAnalysis.jl

ExperienceAnalysis.jl turns policy histories into exposure intervals. Use them to compare actual and expected events (A/E), estimate rates, quantify uncertainty or analyze recurring transactions.

## Start here

| If you want to… | Follow this guide |
|---|---|
| Calculate a mortality A/E and check every row | [Basic tutorial](basic.md) |
| Estimate an intensity and an A/E multiplier with credible intervals | [Bayesian tutorial](bayesian.md) |
| Share information across groups and summarize posterior draws | [Partial pooling with Turing](turing.md) |
| Fit mortality and lapse hazards from issue and project a new policy | [Model each policy from issue](inception.md) |
| Update code written for 2.x | [Migration guide](migration.md) |

## Set up Julia

The examples use ExperienceAnalysis 3 and Julia 1.10 or later. From a checkout of this version, start Julia in the repository root and run the following commands. A temporary environment keeps the tutorial separate from your other projects.

```julia
using Pkg
Pkg.activate(; temp=true)
Pkg.develop(path=pwd())
using Dates, ExperienceAnalysis
pkgversion(ExperienceAnalysis)
```

For a registered 3.x release, use `Pkg.add(name="ExperienceAnalysis", version="3")` in your project instead of developing the checkout. Check that `pkgversion(ExperienceAnalysis)` reports 3.x. The basic and Bayesian tutorials require only the package and Julia's standard library. The optional [Turing tutorial](turing.md) and [model from issue](inception.md) share their own project.

## Choose what you observe

Suppose a policy starts on January 1 and the insured dies on March 31. You can record the death as a binary outcome in a policy year or use the time until death. That choice affects the denominator and the likelihood.

```@example overview
using Dates, ExperienceAnalysis
schedule = Anniversary(Year(1))
issue, death = Date(2025), Date(2025, 3, 31)
function observed(model)
    study = Study(schedule, model; study_end=Date(2025, 12, 31))
    only(exposure(study, issue, death; event=true))
end
binary = observed(AnnualProbability())
timed = observed(EventIntensity())
@assert binary.actual == timed.actual == 1 # hide
@assert binary.exposure == 1 && timed.exposure ≈ 90/365 # hide
(binary_years=binary.exposure, days_at_risk=Dates.value(timed.until - timed.from))
```

| Question | Model | Annual input for `expected` | Exposure for this death |
|---|---|---|---|
| Did death occur during the interval? | `AnnualProbability()` | Probability `q` | One year |
| How long was the policy at risk? | `EventIntensity()` | Intensity `m` per year | 90 days |

Both stop at study end. A competing exit, such as a lapse in a mortality study, stops on its recorded day. Use `EventIntensity()` for transactions so that withdrawals after an exit cannot match continued exposure.

## Find details

- [Exposure conventions](intervals.md) covers calendar and anniversary schedules, custom cut dates, partial intervals and combining batches.
- [Statistical assumptions](statistics.md) covers the expected-event formulas, count intervals and credibility.
- The [API reference](api.md) lists signatures, keywords and return values.
