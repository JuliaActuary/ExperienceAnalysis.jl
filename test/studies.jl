using DataFrames, StableRNGs

@testset "Policy-year day count" begin
    policy = ActualActualPolicy(Date(2020, 2, 29))
    @test yearfrac(Date(2023, 2, 28), Date(2024, 2, 29), policy) == 1
    @test yearfrac(Date(2020, 2, 29), Date(2023, 2, 28), policy) == 3
    @test yearfrac(Date(2023, 12, 31), Date(2024, 3, 1), policy) ≈ 60/366 + 1/365
    @test yearfrac(Date(2024, 2, 29), Date(2023, 2, 28), policy) == -1
    @test yearfrac(Date(2021), Date(2021), policy) == 0
    @test_throws DomainError yearfrac(Date(2019), Date(2021), policy)
    @test_throws MethodError yearfrac(Date(2023), Date(2024), ActualActualPolicy())
    @test repr(ActualActualPolicy()) == "ActualActualPolicy()"
    @test repr(policy) == "ActualActualPolicy($(repr(Date(2020, 2, 29))))"

    # The same years as Actual/Actual ICMA on an annual schedule of anniversaries.
    rng = StableRNG(7)
    for issue in (Date(2019, 8, 31), Date(2020, 2, 29), Date(2021, 1, 1))
        icma = ActualActualICMA(1, [issue + Year(k) for k in 0:12])
        pairs = [(a, a + Day(rand(rng, 0:1000))) for a in issue .+ Day.(rand(rng, 0:3000, 500))]
        @test all(((a, b),) -> yearfrac(a, b, ActualActualPolicy(issue)) ≈ yearfrac(a, b, icma), pairs)
    end
end

@testset "Study day counts" begin
    issue, stop = Date(2023, 7, 1), Date(2024, 12, 31)
    rows(daycount) = exposure(Study(Anniversary(Year(1)), EventIntensity(); daycount), issue, stop)
    @test getproperty.(rows(ActualActualPolicy()), :exposure) == [1, 184/365]
    @test getproperty.(rows(Actual365Fixed()), :exposure) ≈ [366/365, 184/365]
    @test getproperty.(rows(Actual36525()), :exposure) ≈ [366/365.25, 184/365.25]
    @test getproperty.(rows(FixedYears(0.5)), :exposure) == [0.5, 0.5]
    @test_throws MethodError Study(Anniversary(Year(1)), EventIntensity(); daycount=(a, b) -> 0.5)
end

@testset "Limits of 30/360 day counts" begin
    # The last row runs from January 30 to January 31, 2024, which 30/360
    # counts as zero days. It must fail rather than lose the event.
    annual = Anniversary(Year(1))
    issue, stop = Date(2023, 1, 30), Date(2024, 1, 30)
    for event in (false, true)
        for dc in (Thirty360(), ThirtyE360(), ThirtyE360ISDA(Date(2030)))
            @test_throws DomainError exposure(Study(annual, EventIntensity(); daycount=dc), issue, stop; event)
        end
        rows = exposure(Study(annual, EventIntensity()), issue, stop; event)
        @test (last(rows).from, last(rows).until) == (Date(2024, 1, 30), Date(2024, 1, 31))
        @test last(rows).exposure ≈ 1 / 366 && last(rows).actual == event
    end

    # Thirty360 gives January 30 days, but 31 when the month is split at the 31st.
    january(schedule, dc) = sum(r -> r.exposure, exposure(
        Study(schedule, EventIntensity(); daycount=dc), Date(2025), Date(2025, 1, 31)))
    split = Split(annual, Cutpoints([Date(2025, 1, 31)]))
    @test 360 * [january(annual, Thirty360()), january(split, Thirty360())] ≈ [30, 31]
    @test 365 * [january(annual, Actual365Fixed()), january(split, Actual365Fixed())] ≈ [31, 31]
end

@testset "Census to A/E" begin
    census = DataFrame(policy_id=1:3, issue_date=fill(Date(2023), 3),
                       end_date=[Date(2023, 3, 1), Date(2023, 12, 31), missing],
                       status=[:death, :lapse, :active], q=[0.1, 0.2, 0.3],
                       sex=[:F, :M, :F], face=[10, 20, 30])
    b = ExperienceAnalysis.Anniversary(Year(1))
    study = Study(b, AnnualProbability(); study_end=Date(2023, 12, 31))
    rows = exposure_table(study, census;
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
    grouped = experience_summary(rows; by=(:sex, :policy_year), weight=r -> r.face)
    @test [r.sex for r in grouped] == [:F, :M]
    @test sum(r -> r.actual, grouped) == weighted.actual
    @test sum(r -> r.expected, grouped) ≈ weighted.expected
    @test first(grouped).ae ≈ 1
    @test only(experience_summary(rows; by=r -> (year=year(r.from),))).year == 2023
    @test ismissing(only(experience_summary(rows; weight=0)).rate)
    @test_throws ArgumentError exposure_table(Study(b, AnnualProbability()), census; event=nothing)
    @test_throws ArgumentError exposure_table(study, census; event=r -> true)
    @test_throws ArgumentError experience_summary(rows; by=:exposure)
    @test_throws ArgumentError experience_summary(rows; weight=-1)
    @test_throws ArgumentError experience_summary(rows; weight=:face, confidence=0.95)
    @test_throws ArgumentError experience_summary(rows; weight=:face, credibility=LimitedFluctuation())
end

@testset "Row census with missing end dates gives one row type" begin
    census = [(issue_date=Date(2023), end_date=Date(2023, 3, 1), event=true),
              (issue_date=Date(2023), end_date=missing, event=false)]
    study = Study(Anniversary(Year(1)), EventIntensity(); study_end=Date(2023, 12, 31))
    rows = exposure_table(study, census; expected=0.1)
    @test isconcretetype(eltype(rows))
    @test isequal(rows, exposure_table(study, DataFrame(census); expected=0.1))
    @test getproperty.(rows, :actual) == [1, 0]
end

@testset "Target event, censoring, custom columns and assumptions" begin
    schedule = Split(Anniversary(Year(1)), Calendar(Year(1)))
    b = Study(schedule, AnnualProbability())
    policies = [(start=Date(2023, 7, 1), stop=Date(2024, 1, 1), event=true)]
    options = (issue=:start, termination=:stop)
    rows = exposure_table(b, policies; options..., expected=r -> 0.1 * r.policy_year)
    @test length(rows) == 2
    @test rows[1].actual == 0 && rows[2].actual == 1
    @test sum(r -> r.exposure, rows) ≈ 1
    @test prod(1 - r.expected for r in rows) ≈ 0.9
    censored = exposure_table(Study(schedule, AnnualProbability(); study_end=Date(2023, 12, 31)), policies; options...)
    @test only(censored).actual == 0
    @test ismissing(only(experience_summary(censored)).ae)
    @test ismissing(only(experience_summary(censored)).expected)
    central = exposure_table(Study(schedule, EventIntensity()), policies; options..., expected=1.2)
    @test central[2].exposure ≈ 1/366
    @test central[2].expected ≈ 1.2/366
    @test central[2].actual == 1
    @test all(r -> r.expected == 1, exposure_table(b, policies; options..., expected=1.0))
    flat = exposure_table(Study(schedule, AnnualProbability(); daycount=FixedYears(0.5)), policies; options..., expected=0)
    @test all(r -> r.exposure == 0.5, flat)
    @test ismissing(only(experience_summary(flat)).ae)
    @test isempty(experience_summary(exposure_table(Study(schedule, AnnualProbability(); study_start=Date(2025)), policies; options...)))
    @test exposure_table(b, policies[1:0]; options...) isa Vector{<:NamedTuple}
    @test exposure_table(Study(schedule, AnnualProbability(); study_start=Date(2025)), policies; options...) isa Vector{<:NamedTuple}
    @test_throws DomainError exposure_table(b, policies; options..., expected=1.1)
    @test_throws ArgumentError exposure_table(b, policies; options..., expected=NaN)
    @test_throws MethodError Study(schedule, :other)
    @test_throws TypeError exposure_table(b, policies; options..., event=r -> missing)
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
    firstyear = (policy_id=1, from=Date(2023), until=Date(2024), exposure=1.0)
    secondyear = (policy_id=1, from=Date(2024), until=Date(2025), exposure=1.0)
    rows = [secondyear, firstyear, merge(firstyear, (policy_id=2,))]
    tx = (policy_id=[1, 1, 1], date=[firstyear.until - Day(1), secondyear.from, secondyear.from],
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
    @test_throws ArgumentError transaction_summary(rows, [(policy_id=1, date=firstyear.until - Day(1), amount=Inf)])
end
