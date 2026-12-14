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
        3 * log(p[1]) + 72 * log1p(-p[1]) + log(p[2]) + 24 * log1p(-p[2])
    @test Turing.logprior(model, params) ≈ logpdf(Normal(-3, 1), params.center) +
        logpdf(Exponential(0.5), params.spread) + sum(x -> logpdf(Normal(), x), params.z)
    gradient = ForwardDiff.gradient(q) do rates
        study_loglikelihood(r -> rates[r.group], binary)
    end
    @test gradient ≈ @. (274 / 366) * (1 - q)^(274 / 366 - 1) *
        ([3, 1] / p - [72, 24] / (1 - p))
end
