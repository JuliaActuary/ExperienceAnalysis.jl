# Probability of death between times s and t of a policy year, given survival
# to s, for an annual rate q under each within-year assumption.
const within_year = (constant=(q, s, t) -> 1 - (1 - q)^(t - s),
                     uniform=(q, s, t) -> (t - s) * q / (1 - s * q),
                     balducci=(q, s, t) -> (t - s) * q / (1 - (1 - t) * q))

# The same for an exposure row that lies within one policy year.
function row_probability(law, q)
    time(r, date) = yearfrac(r.issue_date, date, ActualActualPolicy(r.issue_date)) - (r.policy_year - 1)
    return r -> law(q, time(r, r.from), time(r, r.until))
end

@testset "Interval probabilities" begin
    annual, calendar = Anniversary(Year(1)), Calendar(Year(1))
    both = Split(annual, calendar)
    window = (study_start=Date(2023, 4, 1), study_end=Date(2025, 9, 30))
    census = [(issue_date=Date(2022, 7, 1), end_date=Date(2024, 3, 15), event=true, face=100),
              (issue_date=Date(2022, 10, 5), end_date=Date(2024, 8, 9), event=false, face=200),
              (issue_date=Date(2023, 2, 28), end_date=missing, event=false, face=300)]

    @testset "Rows match AnnualProbability" begin
        for schedule in (annual, calendar, both), partials in (true, false)
            rows(model) = exposure_table(Study(schedule, model; window..., right_partials=partials), census)
            fields(r) = Base.structdiff(r, (model=nothing,))
            @test isequal(fields.(rows(IntervalProbability())), fields.(rows(AnnualProbability())))
            @test all(r -> r.model === IntervalProbability(), rows(IntervalProbability()))
        end
    end

    @testset "A constant force gives the AnnualProbability results" begin
        rows = exposure_table(Study(both, IntervalProbability(); window...), census;
                              expected=row_probability(within_year.constant, 0.3))
        reference = exposure_table(Study(both, AnnualProbability(); window...), census; expected=0.3)
        @test getproperty.(rows, :expected) ≈ getproperty.(reference, :expected)
        @test study_loglikelihood(:expected, rows) ≈ study_loglikelihood(0.3, reference)
        for options in ((;), (; weight=:face), (; by=:policy_year), (; confidence=0.9))
            for (a, b) in zip(experience_summary(rows; options...), experience_summary(reference; options...))
                @test keys(a) == keys(b) && all(values(a) .≈ values(b))
            end
        end
    end

    # Two open policies with identical exposure rows. Only the issue date says
    # which half of the policy year each row covers.
    @testset "Where a row falls in the policy year" begin
        study = Study(annual, IntervalProbability(); study_start=Date(2025, 7, 1), study_end=Date(2025, 12, 31))
        policies = [(issue_date=issue, end_date=missing, event=false) for issue in (Date(2025), Date(2025, 7, 1))]
        @test allequal(only(exposure(study, r.issue_date, missing)) for r in policies)
        for (law, january, july) in ((:constant, 0.16456544086830, 0.16456544086830),
                                     (:uniform, 0.17766334084326, 0.15123287671233),
                                     (:balducci, 0.15123287671233, 0.17766334084326))
            rows = exposure_table(study, policies; expected=row_probability(within_year[law], 0.3))
            @test getproperty.(rows, :expected) ≈ [january, july] atol=1e-13
        end
    end

    # 0.15 of the 0.85 alive at midyear die in the second half. Converting that
    # probability again for half a year of exposure would give 0.0925.
    @testset "The probability is not annualized" begin
        study = Study(annual, IntervalProbability(); study_start=Date(2024, 1, 1))
        midyear = [(issue_date=Date(2023, 7, 2), end_date=Date(2024, 7, 1), event=false)]
        row = only(exposure_table(study, midyear; expected=row_probability(within_year.uniform, 0.3)))
        @test row.exposure == 0.5
        @test row.expected ≈ 0.15 / 0.85
    end

    @testset "Split rows recover the annual rate" begin
        year = [(issue_date=Date(2023, 7, 1), end_date=Date(2024, 6, 30), event=false)]
        schedules = (annual, both, Anniversary(Month(1)), Split(annual, Cutpoints([Date(2023, 8, 3), Date(2024, 2, 29)])))
        for law in within_year, schedule in schedules
            p = row_probability(law, 0.3)
            rows = exposure_table(Study(schedule, IntervalProbability()), year; expected=p)
            @test 1 - prod(r -> 1 - r.expected, rows) ≈ 0.3
            @test study_loglikelihood(p, rows) ≈ log(0.7)
        end
    end

    @testset "Likelihood" begin
        rows = exposure_table(Study(annual, IntervalProbability()),
                              [(issue_date=Date(2024), end_date=Date(2024, 3), event=true),
                               (issue_date=Date(2024), end_date=Date(2024, 3), event=false)])
        @test getproperty.(rows, :exposure) ≈ [1, 61 / 366]
        # The probability is for the row, so exposure does not change it.
        @test study_loglikelihood(0.2, rows) ≈ log(0.2) + log(0.8)
        @test study_loglikelihood(1e-20, rows) ≈ log(1e-20)
        @test study_loglikelihood(big"0.2", rows) isa BigFloat
        death, alive = rows[1:1], rows[2:2]
        @test study_loglikelihood(1.0, death) == study_loglikelihood(0.0, alive) == 0
        @test study_loglikelihood(0.0, death) == study_loglikelihood(1.0, alive) == -Inf
        @test study_loglikelihood(-0.1, alive) == study_loglikelihood(1.1, death) == -Inf
    end

    @testset "Invalid uses" begin
        study = Study(annual, IntervalProbability(); window...)
        @test_throws DomainError exposure_table(study, census; expected=1.01)
        @test_throws ArgumentError exposure_table(study, census; expected=-0.01)
        @test_throws ArgumentError exposure_table(study, census; expected=NaN)
        rows = exposure_table(study, census; expected=0.1)
        totals = experience_totals(rows)
        @test_throws ArgumentError gamma_posterior(rows; shape=2, rate=3)
        @test_throws ArgumentError study_loglikelihood(0.1, totals)
        @test_throws ArgumentError experience_totals([merge(rows[1], (actual=2,))])
        other = experience_totals(exposure_table(Study(annual, AnnualProbability(); window...), census; expected=0.1))
        @test_throws ArgumentError totals + other
        @test_throws ArgumentError transaction_summary([merge(r, (policy_id=1,)) for r in rows[1:1]],
                                                       [(policy_id=1, date=rows[1].from, amount=1.0)])
    end
end
