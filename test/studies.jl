using DataFramesMeta

@testset "Year fractions" begin
    @test exposure_fraction(Date(2024), Date(2024, 12, 31)) == 1
    @test exposure_fraction(Date(2023, 12, 31), Date(2024, 1, 1)) ≈ 1/365 + 1/366
    @test exposure_fraction(Date(2023), Date(2025, 12, 31)) == 3
    @test exposure_fraction(Date(2023, 2, 28), Date(2024, 2, 28); issue=Date(2020, 2, 29)) == 1
    @test_throws DomainError exposure_fraction(Date(2022), Date(2021))
    @test_throws DomainError exposure_fraction(Date(2022), Date(2023); issue=Date(2024))
end

@testset "Census to A/E" begin
    census = DataFrame(policy_id=1:3, issue_date=fill(Date(2023), 3),
                       end_date=[Date(2023, 3, 1), Date(2023, 12, 31), missing],
                       status=[:death, :lapse, :active], q=[0.1, 0.2, 0.3],
                       sex=[:F, :M, :F], face=[10, 20, 30])
    b = ExperienceAnalysis.Anniversary(Year(1))
    rows = exposure_table(b, census; study_end=Date(2023, 12, 31),
                          expected=:q, event=r -> r.status === :death)
    @test DataFrame(rows).actual == [1, 0, 0]
    @test all(r -> r.exposure == 1, rows)
    @test first(rows).end_date == Date(2023, 3, 1)
    total = only(experience_summary(rows))
    @test total.actual == total.events == 1
    @test total.exposure == 3
    @test total.expected ≈ 0.6
    @test total.rate ≈ 1/3
    @test total.ae ≈ 1/0.6
    weighted = only(experience_summary(DataFrame(rows); weight=:face))
    @test weighted.events == 1
    @test weighted.actual == 10
    @test weighted.exposure == 60
    @test weighted.expected ≈ 14
    @test weighted.ae ≈ 10 / 14
    grouped = experience_summary(rows; by=(:sex, :policy_timestep), weight=r -> r.face)
    @test [r.sex for r in grouped] == [:F, :M]
    @test sum(r -> r.actual, grouped) == weighted.actual
    @test sum(r -> r.expected, grouped) ≈ weighted.expected
    @test first(grouped).ae ≈ 1
    @test only(experience_summary(rows; by=r -> (year=year(r.from),))).year == 2023
    @test ismissing(only(experience_summary(rows; weight=0)).rate)
    @test_throws ArgumentError exposure_table(b, census; event=nothing)
    @test_throws ArgumentError exposure_table(b, census; event=r -> true, study_end=Date(2024))
    @test_throws ArgumentError experience_summary(rows; by=:exposure)
    @test_throws ArgumentError experience_summary(rows; weight=-1)
    @test_throws ArgumentError experience_summary(rows; weight=:face, confidence=0.95)
    @test_throws ArgumentError experience_summary(rows; weight=:face, credibility=LimitedFluctuation())
end

@testset "Target event, censoring, custom columns and assumptions" begin
    b = ExperienceAnalysis.AnniversaryCalendar(Year(1), Year(1))
    policies = [(start=Date(2023, 7, 1), stop=Date(2024, 1, 1), event=true)]
    options = (issue=:start, termination=:stop)
    rows = exposure_table(b, policies; options..., expected=r -> 0.1 * r.policy_timestep)
    @test length(rows) == 2
    @test rows[1].actual == 0 && rows[2].actual == 1
    @test sum(r -> r.exposure, rows) ≈ 1
    @test prod(1 - r.expected for r in rows) ≈ 0.9
    censored = exposure_table(b, policies; options..., study_end=Date(2023, 12, 31))
    @test only(censored).actual == 0
    @test ismissing(only(experience_summary(censored)).ae)
    @test ismissing(only(experience_summary(censored)).expected)
    central = exposure_table(b, policies; options..., rate_basis=:intensity, expected=1.2)
    @test central[2].exposure ≈ 1/366
    @test central[2].expected ≈ 1.2/366
    @test central[2].actual == 1
    @test all(r -> r.expected == 1, exposure_table(b, policies; options..., expected=1.0))
    flat = exposure_table(b, policies; options..., expected=0, fraction=r -> 0.5)
    @test all(r -> r.exposure == 0.5, flat)
    @test ismissing(only(experience_summary(flat)).ae)
    @test isempty(experience_summary(exposure_table(b, policies; options..., study_start=Date(2025))))
    @test exposure_table(b, policies[1:0]; options...) isa Vector{<:NamedTuple}
    @test exposure_table(b, policies; options..., study_start=Date(2025)) isa Vector{<:NamedTuple}
    @test_throws DomainError exposure_table(b, policies; options..., expected=1.1)
    @test_throws ArgumentError exposure_table(b, policies; options..., expected=NaN)
    @test_throws ArgumentError exposure_table(b, policies; options..., rate_basis=:other)
    @test_throws ArgumentError exposure_table(b, policies; options..., event=r -> missing)
    @test_throws ArgumentError exposure_table(b, rows; options...)
end

@testset "Count intervals and credibility" begin
    lf = LimitedFluctuation()
    @test lf.full ≈ 1082.217381638165 rtol=1e-9
    @test credibility(lf, 0) == 0
    @test credibility(lf, 1083) == 1
    @test credibility(lf, 100) ≈ sqrt(100 / lf.full)
    @test credibility(BuhlmannStraub(100), 50) ≈ 1/3
    @test_throws DomainError BuhlmannStraub(0)
    @test_throws DomainError LimitedFluctuation(level=1)
    rows = [(actual=0, exposure=50.0, expected=5.0)]
    zero = only(experience_summary(rows; confidence=0.95, credibility=lf))
    @test zero.rate_lower == zero.ae_lower == zero.credibility == 0
    @test zero.ae_upper ≈ -log(0.025)/5
    @test zero.adjusted_rate ≈ 0.1
    one = only(experience_summary([(actual=1, exposure=50, expected=4)];
                                 confidence=0.95, credibility=BuhlmannStraub(50)))
    @test one.rate_lower ≈ -log(0.975)/50
    @test one.rate_upper ≈ 5.571643390938898/50
    @test one.adjusted_rate ≈ 0.05
    @test_throws DomainError experience_summary(rows; confidence=1.0)
    @test_throws ArgumentError experience_summary([(actual=-1, exposure=1.0)])
    @test_throws ArgumentError experience_summary([(actual=0, exposure=1.0, expected=missing)])
    @test_throws ArgumentError experience_summary([(actual=0, exposure=NaN)])
    @test_throws DomainError experience_summary([(actual=0, exposure=0.0)])
end

@testset "Transaction matching" begin
    firstyear = (policy_id=1, from=Date(2023), to=Date(2023, 12, 31), exposure=1.0)
    secondyear = (policy_id=1, from=Date(2024), to=Date(2024, 12, 31), exposure=1.0)
    rows = [secondyear, firstyear, merge(firstyear, (policy_id=2,))]
    tx = (policy_id=[1, 1, 1], date=[firstyear.to, secondyear.from, secondyear.from],
          amount=[10, 30, -5])
    groups = transaction_summary(rows, tx; by=:policy_id)
    @test groups[1].amount == 35
    @test groups[1].transactions == 3
    @test groups[1].frequency == 1.5
    @test groups[1].utilization == 1
    @test groups[2].utilization == 0
    @test ismissing(groups[2].average_amount)
    @test first(transaction_summary(rows, tx; by=:from)).amount == 25
    @test_throws ArgumentError transaction_summary([firstyear, firstyear], tx)
    @test_throws ArgumentError transaction_summary([firstyear], tx)
    @test only(transaction_summary([firstyear], tx; unmatched=:ignore)).amount == 10
    @test only(transaction_summary(rows, NamedTuple[])).transactions == 0
    @test_throws ArgumentError transaction_summary(rows, [(policy_id=1, date=firstyear.to, amount=Inf)])
end
