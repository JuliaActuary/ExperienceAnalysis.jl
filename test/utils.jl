# Compare the new engine against the historical, hand-checked fixtures.
# Convert exclusive endpoints for comparison only. The period label in the
# old cases referred to the first (anniversary) schedule, or nothing.
_fixture_period(s::Calendar) = nothing
_fixture_period(s::Anniversary) = s.period
_fixture_period(s::Split) = _fixture_period(first(s.schedules))

function fixture_intervals(schedule, issue, last_day, event=false; kwargs...)
    study = Study(schedule, AnnualProbability(); kwargs...)
    period = _fixture_period(schedule)
    return [(from=r.from, to=r.until - Day(1),
             policy_timestep=isnothing(period) ? nothing : policy_step(period, issue, r.from))
            for r in exposure(study, issue, last_day; event)]
end

@testset "Study input dates" begin
    schedule = Anniversary(Year(1))
    @test_throws DomainError Study(schedule, EventIntensity(); study_start=Date(2025), study_end=Date(2024))
    study = Study(schedule, EventIntensity(); study_start=Date(2024), study_end=Date(2024, 12, 31))
    @test_throws DomainError exposure(study, Date(2025), Date(2024))
    @test isempty(exposure(study, Date(2022), Date(2023)))
    @test isempty(exposure(study, Date(2025), missing))
    @test only(exposure(study, Date(2024, 12, 31), missing)).exposure == 1/365
    @test only(exposure(study, Date(2024), Date(2024); event=true)).actual == 1
    @test_throws ArgumentError exposure(study, Date(2024), missing; event=true)
    @test_throws ArgumentError exposure(Study(schedule, AnnualProbability()), Date(2024), missing)
    @test_throws MethodError exposure(study, Date(2024), Date(2025), true)
end

# Custom day count conventions, defined the way a user would define one.
struct Actual36525 <: DayCount end
ExperienceAnalysis.yearfrac(from::Date, until::Date, ::Actual36525) = Dates.value(until - from) / 365.25
struct FixedYears <: DayCount
    years::Float64
end
ExperienceAnalysis.yearfrac(::Date, ::Date, dc::FixedYears) = dc.years
