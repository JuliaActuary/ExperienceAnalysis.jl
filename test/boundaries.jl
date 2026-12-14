@testset "Study boundaries" begin
    issue = Date(2025, 1, 1)
    cutoff = Date(2025, 3, 31)
    later = Date(2026, 12, 31)
    for basis in (ExperienceAnalysis.Anniversary(Year(1)), ExperienceAnalysis.Calendar(Year(1)),
                  ExperienceAnalysis.AnniversaryCalendar(Year(1), Year(1)))
        @test only(exposure(basis, issue, cutoff)).to == cutoff
        @test only(exposure(basis, issue, cutoff, true)).to == Date(2025, 12, 31)
        @test only(exposure(basis, issue, later; study_end=cutoff)).to == cutoff
        @test isempty(exposure(basis, issue, later; study_end=cutoff, right_partials=false))
        @test isempty(exposure(basis, issue, cutoff, true; study_end=cutoff, right_partials=false))
        @test isempty(exposure(basis, issue, cutoff; study_start=cutoff, left_partials=false))
        @test only(exposure(basis, issue, later; study_end=cutoff + Year(1),
                            right_partials=false)).to == Date(2025, 12, 31)
        @test last(exposure(basis, issue, cutoff + Year(1))).to == cutoff + Year(1)
        @test exposure(basis, issue, later, true; study_end=cutoff) ==
              exposure(basis, issue, later, false; study_end=cutoff)
    end
    @test_throws DomainError ExperienceAnalysis.Anniversary(Month(0))
    @test_throws DomainError ExperienceAnalysis.Calendar(Week(-1))
    @test_throws ArgumentError ExperienceAnalysis.AnniversaryCalendar(nothing, nothing)
    daily = ExperienceAnalysis.Anniversary(Day(1))
    @test only(exposure(daily, Date(1900), cutoff; study_start=cutoff)).policy_timestep ==
          Dates.value(cutoff - Date(1900)) + 1
end

@testset "Late entry agrees with clipping the original schedule" begin
    for start in (Date(1996, 2, 29), Date(1997, 1, 31), Date(2000, 8, 15)),
        step in (Year(1), Year(2), Month(1), Month(3), Week(2), Day(7)),
        cal in (nothing, Month(3), Year(1)),
        cutoff in (Date(2024, 2, 29), Date(2024, 3, 1), Date(2024, 12, 31))
        basis = ExperienceAnalysis.AnniversaryCalendar(step, cal)
        stop = Date(2025, 2, 1)
        original = exposure(basis, start, stop)
        clipped = [merge(x, (from=max(x.from, cutoff),)) for x in original if x.to >= cutoff]
        rows = exposure(basis, start, stop; study_start=cutoff)
        @test rows == clipped
        @test sum(x -> Dates.value(x.to - x.from) + 1, rows) == Dates.value(stop - cutoff) + 1
        @test all(x -> start + (x.policy_timestep - 1) * step <= x.from <= x.to <
                       start + x.policy_timestep * step, rows)
    end
end
