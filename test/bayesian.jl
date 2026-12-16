using DataFrames
using Distributions

@testset "Bayesian study models" begin
    b = ExperienceAnalysis.Anniversary(Year(1))
    census = [(issue_date=Date(2024), end_date=Date(2024, 7, 1), event=true, group=:A),
              (issue_date=Date(2024), end_date=Date(2024, 12, 31), event=false, group=:B)]
    rows = exposure_table(Study(b, EventIntensity()), census; expected=0.2)
    p = only(gamma_posterior(rows; shape=2, rate=3))
    @test p.events == 1 && p.offset == 1.5
    @test p.shape == 3 && p.rate == 4.5
    reference = Gamma(3, 1/4.5)
    @test p.mean ≈ mean(reference)
    @test p.lower ≈ quantile(reference, 0.025)
    @test p.upper ≈ quantile(reference, 0.975)
    groups = gamma_posterior(DataFrame(rows); shape=2, rate=3, by=:group)
    @test groups[1].group == :A && groups[1].mean ≈ 3/3.5
    @test groups[2].group == :B && groups[2].mean ≈ 2/4
    relative = only(gamma_posterior(rows; shape=2, rate=2, offset=:expected))
    @test relative.offset ≈ 0.3
    @test relative.mean ≈ 3 / 2.3
    @test study_loglikelihood(0.2, rows) ≈ log(0.2) - 1.5 * 0.2
    @test study_loglikelihood(r -> r.group == :A ? 0.2 : 0.4, rows) ≈ log(0.2) - 0.5
    @test study_loglikelihood(0.0, rows) == -Inf
    @test study_loglikelihood(0.0, rows[2:2]) == 0
    @test study_loglikelihood(-1.0, rows) == -Inf
    @test_throws DomainError gamma_posterior(rows; shape=0, rate=1)
    @test_throws DomainError gamma_posterior(rows; shape=1, rate=-1)
    @test_throws ArgumentError gamma_posterior(rows; shape=1, rate=1, offset=:amount)
    @test_throws ArgumentError gamma_posterior([merge(rows[1], (expected=0,))];
                                               shape=1, rate=1, offset=:expected)

    binary = exposure_table(Study(b, AnnualProbability(); study_end=Date(2024, 7, 1)), census)
    @test_throws ArgumentError gamma_posterior(binary; shape=2, rate=3)
    @test study_loglikelihood(0.19, binary) ≈ log(0.1) + log(0.9)
    @test study_loglikelihood(1e-20, binary) ≈ log(5e-21)
    @test study_loglikelihood(0.0, binary) == -Inf
    @test study_loglikelihood(1.0, binary) == -Inf
    @test study_loglikelihood(1.0, binary[1:1]) == 0
    @test study_loglikelihood(0.2, binary[1:0]) == 0
end
