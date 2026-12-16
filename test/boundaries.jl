@testset "Study boundaries" begin
    issue = Date(2025, 1, 1)
    cutoff = Date(2025, 3, 31)
    later = Date(2026, 12, 31)
    a, b = Anniversary(Year(1)), Calendar(Year(1))
    for schedule in (a, b, Split(a, b))
        p = Study(schedule, AnnualProbability())
        @test only(exposure(p, issue, cutoff)).until == cutoff + Day(1)
        @test only(exposure(p, issue, cutoff; event=true)).until == Date(2026)
        @test last(exposure(p, issue, cutoff + Year(1))).until == cutoff + Year(1) + Day(1)
        for model in (EventIntensity(), AnnualProbability(), IntervalProbability())
            s = Study(schedule, model; study_end=cutoff)
            @test only(exposure(s, issue, later)).until == cutoff + Day(1)
            @test only(exposure(s, issue, cutoff; event=true)).until == cutoff + Day(1)
            @test exposure(s, issue, later; event=true) == exposure(s, issue, later)
            full = Study(schedule, model; study_end=cutoff, right_partials=false)
            @test isempty(exposure(full, issue, later))
            @test isempty(exposure(full, issue, cutoff))
            @test isempty(exposure(full, issue, cutoff; event=true))
            late = Study(schedule, model; study_start=cutoff, left_partials=false)
            @test isempty(exposure(late, issue, cutoff))
            next = Study(schedule, model; study_end=cutoff + Year(1), right_partials=false)
            @test only(exposure(next, issue, later)).until == Date(2026)
        end
    end
    @test_throws DomainError Anniversary(Month(0))
    @test_throws DomainError Calendar(Week(-1))
    @test_throws DomainError policy_step(Day(1), cutoff, issue)
    daily = Study(Anniversary(Day(1)), EventIntensity(); study_start=cutoff)
    row = only(exposure(daily, Date(1900), cutoff))
    @test row.policy_year == 126
    @test policy_step(Day(1), Date(1900), row.from) == Dates.value(cutoff - Date(1900)) + 1
    @test exposure.(daily, [issue, issue], [cutoff, cutoff]) == fill(exposure(daily, issue, cutoff), 2)
end

@testset "Late entry agrees with clipping the original schedule" begin
    for start in (Date(1996, 2, 29), Date(1997, 1, 31), Date(2000, 8, 15)),
        step in (Year(1), Year(2), Month(1), Month(3), Week(2), Day(7)),
        cal in (nothing, Month(3), Year(1)),
        cutoff in (Date(2024, 2, 29), Date(2024, 3, 1), Date(2024, 12, 31))
        a = Anniversary(step)
        basis = isnothing(cal) ? a : Split(a, Calendar(cal))
        stop = Date(2025, 2, 1)
        original = exposure(Study(basis, EventIntensity()), start, stop)
        clipped = [(max(x.from, cutoff), x.until) for x in original if x.until > cutoff]
        rows = exposure(Study(basis, EventIntensity(); study_start=cutoff), start, stop)
        @test [(x.from, x.until) for x in rows] == clipped
        @test sum(x -> Dates.value(x.until - x.from), rows) == Dates.value(stop - cutoff) + 1
        @test all(rows) do x
            n = policy_step(step, start, x.from)
            start + (n - 1) * step <= x.from < x.until <= start + n * step
        end
    end
end
