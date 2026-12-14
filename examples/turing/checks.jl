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
