using Distributions, StableRNGs

@testset "Constant-force experience over a leap cycle" begin
    rng = StableRNG(123)
    daily = 1 - 0.6^(1 / (365.25 * 4))
    annual = -expm1(365.25 * log1p(-daily))
    issue_dates = Date(2011):Day(1):Date(2011, 12, 31)
    cutoff = Date(2014, 12, 31)
    census = map(1:1_000_000) do _
        issue = rand(rng, issue_dates)
        death = issue + Day(rand(rng, Geometric(daily)))
        (issue_date=issue, end_date=death, event=true)
    end

    # Match the simulation's fixed daily probability even in leap years.
    fraction(a, b) = Dates.value(b - a) / 365.25
    anniversary = ExperienceAnalysis.Anniversary(Year(1))
    for basis in (refine(anniversary, Calendar(Year(1))),
                  ExperienceAnalysis.Calendar(Year(1)), anniversary)
        # Bound peak memory while exercising the public study path.
        events = zeros(Int, 2)
        expected = zeros(2)
        for batch in Iterators.partition(census, 25_000)
            study = Study(basis, AnnualProbability(); study_end=cutoff, fraction)
            rows = exposure_table(study, batch; expected=annual)
            for row in rows
                cut = basis === anniversary && row.issue_date + Year(row.policy_year) - Day(1) > cutoff
                events[1 + cut] += row.actual
                expected[1 + cut] += row.expected
            end
        end
        @test sum(events) / sum(expected) ≈ 1.0 rtol=5e-3
        # Only pure policy years can cross this December 31 cutoff.
        if basis === anniversary
            for i in 1:2
                @test events[i] > 0
                @test abs(events[i] - expected[i]) < 5 * sqrt(expected[i])
            end
        end
    end
end

@testset "Study-end eligibility is independent of outcome" begin
    basis = ExperienceAnalysis.Anniversary(Year(1))
    cutoff = Date(2024, 7, 1) # 183 days of 366
    # One fully observed year followed by a half year. Include an early
    # lapse and a death in year two, as well as an open policy.
    for (mode, deaths, rate) in ((AnnualProbability(), 19, 0.19), (EventIntensity(), 20, 0.20))
        census = map(1:100) do i
            stop = i <= deaths ? Date(2023, 12, 31) :
                   i == 21 ? Date(2024, 2, 1) : i == 22 ? cutoff : missing
            (issue_date=Date(2023), end_date=stop, event=i <= deaths || i == 22)
        end
        study = Study(basis, mode; study_end=cutoff, right_partials=false)
        rows = exposure_table(study, census; expected=rate)
        @test length(rows) == 100
        @test all(r -> r.policy_year == 1, rows)
        @test only(experience_summary(rows)).ae ≈ 1
    end

    # 1 - sqrt(1 - 0.19) = 0.10 in the half year, for deaths and survivors alike.
    census = [(issue_date=Date(2024), end_date=i <= 10 ? Date(2024, 3, 1) : missing,
               event=i <= 10) for i in 1:100]
    study = Study(basis, AnnualProbability(); study_end=cutoff)
    rows = exposure_table(study, census; expected=0.19)
    @test all(r -> r.until == cutoff + Day(1) && r.exposure == 0.5 && r.expected ≈ 0.10, rows)
    @test only(experience_summary(rows)).ae ≈ 1
    @test only(exposure(study, Date(2024), Date(2024, 3, 1); event=true)).until == cutoff + Day(1)
end
