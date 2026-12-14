using ForwardDiff, Test
include("study.jl")

@testset "Turing likelihood and AD" begin
    intensity = common_intensity(at_risk)
    pooled = common_intensity(experience_totals(at_risk))
    @test Turing.loglikelihood(pooled, (m=0.04,)) ≈ Turing.loglikelihood(intensity, (m=0.04,))
    @test ForwardDiff.derivative(m -> Turing.loglikelihood(pooled, (m=m,)), 0.04) ≈ 4 / 0.04 - 98
    ll(m) = Turing.loglikelihood(intensity, (m=m,))
    @test ll(0.04) ≈ 4 * log(0.04) - 98 * 0.04
    @test ForwardDiff.derivative(ll, 0.04) ≈ 4 / 0.04 - 98

    model = pooled_probability(binary, 2)
    params = (center=-3.0, spread=0.5, z=[-1.0, 1.0])
    q = @. inv(1 + exp(-(params.center + params.spread * params.z)))
    p = @. 1 - (1 - q)^(274 / 366)
    @test Turing.loglikelihood(model, params) ≈
        2 * log(p[1]) + 73 * log1p(-p[1]) + 2 * log(p[2]) + 23 * log1p(-p[2])
    @test Turing.logprior(model, params) ≈ logpdf(Normal(-3, 1), params.center) +
        logpdf(Exponential(0.5), params.spread) + sum(x -> logpdf(Normal(), x), params.z)
    gradient = ForwardDiff.gradient(q) do rates
        study_loglikelihood(r -> rates[r.group], binary)
    end
    @test gradient ≈ @. (274 / 366) * (1 - q)^(274 / 366 - 1) *
        ([2, 2] / p - [73, 23] / (1 - p))
end

@testset "Tutorial summaries across iterations and chains" begin
    probabilities = reshape([[x, 10x] for x in 0.01:0.01:0.04], 2, 2)
    estimates = group_estimates(probabilities)
    @test getproperty.(estimates, :mean) ≈ [0.025, 0.25]
    @test estimates[1].lower ≈ 0.01075
    @test estimates[2].upper ≈ 0.3925
end

# The inception example defines its own `census`, so keep it in a module.
module Inception
include("inception.jl")
end

@testset "Inception model likelihood and gradient" begin
    I = Inception
    study = Study(Anniversary(Year(1)), EventIntensity();
                  study_start=Date(2020), study_end=Date(2024, 12, 31))
    deaths = I.with_age(exposure_table(study, I.census; event=r -> r.status == :death))
    lapses = I.with_age(exposure_table(study, I.census; event=r -> r.status == :lapse))
    @test isconcretetype(eltype(deaths))
    @test all(r -> r.from >= Date(2020), deaths)
    @test getproperty.(deaths, :exposure) == getproperty.(lapses, :exposure)
    @test sum(r -> r.actual, deaths) == count(==(:death), I.census.status)
    @test sum(r -> r.actual, lapses) == count(==(:lapse), I.census.status)

    model = I.policy_model(deaths, lapses)
    θ = [log(0.005), 0.08, -0.3, log(0.09), log(0.06), log(0.05)]
    params(x) = (a=x[1], b=x[2], s=x[3], l=x[4:6])
    μ(r) = I.mortality(params(θ), r.age, r.policy_year)
    λ(r) = I.lapse(params(θ), r.policy_year)
    @test Turing.loglikelihood(model, params(θ)) ≈
        sum(r -> r.actual * log(μ(r)) - μ(r) * r.exposure, deaths) +
        sum(r -> r.actual * log(λ(r)) - λ(r) * r.exposure, lapses)

    # Score of the piecewise-exponential likelihood: events minus expected,
    # weighted by each parameter's covariate.
    residual(rate, r) = r.actual - rate(r) * r.exposure
    score = [sum(r -> residual(μ, r), deaths),
             sum(r -> residual(μ, r) * (r.age - 50), deaths),
             sum(r -> residual(μ, r) * (r.policy_year <= 2), deaths),
             (sum(r -> residual(λ, r) * (min(r.policy_year, 3) == k), lapses) for k in 1:3)...]
    @test ForwardDiff.gradient(x -> Turing.loglikelihood(model, params(x)), θ) ≈ score
end

@testset "Inception projection" begin
    I = Inception
    rows = I.projection(I.truth, 45; years=10)
    hazard = sum(k -> I.mortality(I.truth, 45 + k - 0.5, k) + I.lapse(I.truth, k), 1:10)
    @test last(rows).inforce - last(rows).death - last(rows).lapse ≈ exp(-hazard)
    @test all(i -> rows[i + 1].inforce ≈ rows[i].inforce - rows[i].death - rows[i].lapse, 1:9)
    μ, λ = I.mortality(I.truth, 45.5, 1), I.lapse(I.truth, 1)
    @test rows[1].death / rows[1].lapse ≈ μ / λ
end
