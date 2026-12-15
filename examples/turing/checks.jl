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

@testset "Interval probabilities and AD" begin
    study = Study(Anniversary(Year(1)), IntervalProbability(); study_end=Date(2024, 9, 30))
    rows = exposure_table(study, census)
    deaths = sum(r -> r.actual, rows)
    ll(p) = study_loglikelihood(p, rows)
    @test ll(0.02) ≈ deaths * log(0.02) + (length(rows) - deaths) * log1p(-0.02)
    @test ForwardDiff.derivative(ll, 0.02) ≈ deaths / 0.02 - (length(rows) - deaths) / 0.98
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
    p = params(θ)

    # Each row's integrated mortality H, and its derivative in the age slope b.
    z(r) = p.b * r.exposure
    H(r) = I.mortality(p, r.age, r.policy_year) * expm1(z(r)) / p.b
    ∂H(r) = H(r) * (r.age - 50) + I.mortality(p, r.age, r.policy_year) *
                                  (z(r) * exp(z(r)) - expm1(z(r))) / p.b^2
    end_age(r) = r.age + r.exposure
    λ(r) = I.lapse(p, r.policy_year)
    @test Turing.loglikelihood(model, p) ≈
        sum(r -> r.actual * I.log_mortality(p, end_age(r), r.policy_year) - H(r), deaths) +
        sum(r -> r.actual * log(λ(r)) - λ(r) * r.exposure, lapses)
    score = [sum(r -> r.actual - H(r), deaths),
             sum(r -> r.actual * (end_age(r) - 50) - ∂H(r), deaths),
             sum(r -> (r.actual - H(r)) * (r.policy_year <= 2), deaths),
             (sum(r -> (r.actual - λ(r) * r.exposure) * (min(r.policy_year, 3) == k), lapses) for k in 1:3)...]
    @test ForwardDiff.gradient(x -> Turing.loglikelihood(model, params(x)), θ) ≈ score
end

# One policy year starting at age 50 in an ultimate year (c = 0.004, b = 0.09,
# λ = 0.04), and its second half for a life that enters halfway. Reference
# values from composite Simpson integration with 200,000 intervals.
@testset "Inception likelihood is a probability distribution" begin
    I = Inception
    row(age, t, d, l) = [(age=age, policy_year=3, exposure=t, actual=d, model=EventIntensity())],
                        [(policy_year=3, exposure=t, actual=l, model=EventIntensity())]
    loglik(age, t, d, l) = let (deaths, lapses) = row(age, t, d, l)
        I.mortality_loglikelihood(I.truth, deaths) +
            study_loglikelihood(r -> I.lapse(I.truth, r.policy_year), lapses)
    end
    @test loglik(50, 1, 1, 0) ≈ -5.47564644158248
    @test loglik(50, 1, 0, 1) ≈ -3.26306134858843
    @test loglik(50, 1, 0, 0) ≈ -0.04418552372023

    integral(f, T; n=2000) = sum(i -> f((i - 0.5) * T / n), 1:n) * T / n   # midpoint rule
    for (age, T, reference) in ((50, 1, (0.00409317291446, 0.03913039080307, 0.95677643628247)),
                                (50.5, 0.5, (0.00211616832307, 0.01978038521025, 0.97810344646669)))
        death = integral(t -> exp(loglik(age, t, 1, 0)), T)
        lapse = integral(t -> exp(loglik(age, t, 0, 1)), T)
        @test death ≈ reference[1] atol=1e-9
        @test lapse ≈ reference[2] atol=1e-9
        @test exp(loglik(age, T, 0, 0)) ≈ reference[3] atol=1e-10
        @test death + lapse + exp(loglik(age, T, 0, 0)) ≈ 1 atol=1e-8
    end

    # At a zero slope, integrated mortality is c t and its slope derivative c t^2 / 2.
    flat = merge(I.truth, (b=0.0,))
    @test I.average_mortality(flat, 50, 3, 0.7) ≈ 0.004
    for t in (0.5, 1.0)
        H(b) = I.average_mortality(merge(I.truth, (b=b,)), 50, 3, t) * t
        @test ForwardDiff.derivative(H, 0.0) ≈ 0.004 * t^2 / 2
        @test ForwardDiff.derivative(H, 1e-7) ≈ (H(1e-7 + 1e-4) - H(1e-7 - 1e-4)) / 2e-4 rtol=1e-6
    end
end

@testset "Inception likelihood does not depend on the schedule" begin
    I = Inception
    study(schedule) = Study(schedule, EventIntensity(); study_start=Date(2020), study_end=Date(2024, 12, 31))
    total(schedule) = begin
        deaths = I.with_age(exposure_table(study(schedule), I.census; event=r -> r.status == :death))
        lapses = I.with_age(exposure_table(study(schedule), I.census; event=r -> r.status == :lapse))
        I.mortality_loglikelihood(I.truth, deaths) +
            study_loglikelihood(r -> I.lapse(I.truth, r.policy_year), lapses)
    end
    years = Anniversary(Year(1))
    @test total(years) ≈ total(Split(years, Calendar(Year(1)))) ≈ total(Anniversary(Month(1)))

    # A death on the last day of policy year 2 keeps the select multiplier.
    census = [(issue_date=Date(2022, 3, 1), issue_age=40, end_date=Date(2024, 2, 29), status=:death)]
    rows = I.with_age(exposure_table(study(years), census; event=r -> r.status == :death))
    @test [(r.policy_year, r.actual, r.age) for r in rows] == [(1, 0, 40), (2, 1, 41)]
    @test last(rows).exposure == 1
    s = I.truth.s
    c = 0.004 * exp(0.09 * (41 - 50) + s)
    @test I.mortality_loglikelihood(I.truth, rows[2:2]) ≈ log(0.004) + 0.09 * (42 - 50) + s - c * expm1(0.09) / 0.09
end

@testset "Inception projection" begin
    I = Inception
    rows = I.projection(I.truth, 45; years=10)
    hazard = sum(k -> I.average_mortality(I.truth, 45 + k - 1, k, 1) + I.lapse(I.truth, k), 1:10)
    last_row = last(rows)
    @test last_row.inforce - last_row.death - last_row.lapse ≈ exp(-hazard)
    @test all(i -> rows[i + 1].inforce ≈ rows[i].inforce - rows[i].death - rows[i].lapse, 1:9)
    @test sum(r -> r.death + r.lapse, rows) ≈ 1 - exp(-hazard)

    # Policy year 3 from issue age 48 is the first ultimate year, at age 50.
    year3 = I.projection(I.truth, 48; years=3)[3]
    @test year3.death / year3.inforce ≈ 0.00409317291446 atol=1e-10
    @test year3.lapse / year3.inforce ≈ 0.03913039080307 atol=1e-10
    year2 = I.projection(I.truth, 48; years=3)[2]
    @test year2.death / year2.inforce < 0.6 * year3.death / year3.inforce
end
