abstract type ExposurePeriod end

"""
    AnniversaryCalendar(policy_period, calendar_period)

Split at both policy anniversaries and calendar boundaries. A split at a
calendar boundary does not advance the policy timestep.
"""
struct AnniversaryCalendar{T<:Union{Nothing,DatePeriod},U<:Union{Nothing,DatePeriod}} <: ExposurePeriod
    pol_period::T
    cal_period::U

    function AnniversaryCalendar(policy::T, calendar::U) where {T<:Union{Nothing,DatePeriod},U<:Union{Nothing,DatePeriod}}
        isnothing(policy) && isnothing(calendar) && throw(ArgumentError("supply at least one period"))
        for p in (policy, calendar)
            isnothing(p) || Dates.value(p) > 0 || throw(DomainError(p, "period must be positive"))
        end
        return new{T,U}(policy, calendar)
    end
end

"""Split at multiples of `period` from the original issue date."""
Anniversary(period::DatePeriod) = AnniversaryCalendar(period, nothing)

"""Split on calendar boundaries, e.g. `Calendar(Month(3))` for quarters."""
Calendar(period::DatePeriod) = AnniversaryCalendar(nothing, period)

Base.broadcastable(basis::ExposurePeriod) = Ref(basis)

function validate(from::Date, to::Date, study_start::Date, study_end::Date)
    from <= to || throw(DomainError(from, "issue date follows end date $to"))
    study_start <= study_end || throw(DomainError(study_start, "study starts after $study_end"))
    return from <= study_end && study_start <= to
end

# Locate the containing policy interval directly, even for a study starting
# decades after issue. Month/year distances can overcount by one before the
# anniversary day. Always add to issue to avoid drift after short months.
_elapsed(a, b, ::Year) = year(b) - year(a)
_elapsed(a, b, ::Month) = 12 * (year(b) - year(a)) + month(b) - month(a)
@static if isdefined(Dates, :Quarter)
    _elapsed(a, b, ::Dates.Quarter) = div(_elapsed(a, b, Month(1)), 3)
end
_elapsed(a, b, ::Week) = div(Dates.value(b - a), 7)
_elapsed(a, b, ::Day) = Dates.value(b - a)

function _policy_bounds(issue, start, period)
    n = div(_elapsed(issue, start, period), Dates.value(period))
    n -= issue + n * period > start
    return (issue + n * period, issue + (n + 1) * period, n + 1)
end
_policy_bounds(issue, start, ::Nothing) = (issue, typemax(Date), nothing)

function _calendar_bounds(start, period)
    first = floor(start, period)
    return first, first + period
end
_calendar_bounds(start, ::Nothing) = (typemin(Date), typemax(Date))

"""
    exposure(basis, from::Date, to::Date, continued_exposure=false;
             study_start=typemin(Date), study_end=typemax(Date),
             left_partials=true, right_partials=true)

Return inclusive `(from, to, policy_timestep)` intervals in date order.
The timestep is one-based from issue, or `nothing` on a pure calendar basis.

With continuation, a termination observed in the study receives the rest of
its interval, even beyond study end. A later termination is censored at study
end. Disable partials to exclude intervals truncated by the corresponding
study boundary. An ordinary termination on or before study end is retained
when continuation is off. Non-overlapping dates give an empty vector.

```jldoctest
julia> using Dates, ExperienceAnalysis

julia> b = ExperienceAnalysis.Anniversary(Year(1));

julia> only(exposure(b, Date(2025, 1, 1), Date(2025, 3, 31))).to
2025-03-31
```
"""
function exposure(
    basis::AnniversaryCalendar, from::Date, to::Date, continued_exposure=false;
    study_start::Date=typemin(Date), study_end::Date=typemax(Date),
    left_partials::Bool=true, right_partials::Bool=true,
)
    T = isnothing(basis.pol_period) ? Nothing : Int
    rows = NamedTuple{(:from, :to, :policy_timestep),Tuple{Date,Date,T}}[]
    validate(from, to, study_start, study_end) || return rows
    start = max(from, study_start)
    stop = min(to, study_end)
    pol, next_pol, step = _policy_bounds(from, start, basis.pol_period)
    cal, next_cal = _calendar_bounds(start, basis.cal_period)
    keep_left = left_partials || max(pol, cal) == start
    extend = continued_exposure && to <= study_end
    while true
        boundary = min(next_pol, next_cal)
        boundary > start || throw(ArgumentError("period does not advance the date"))
        natural_end = boundary - Day(1)
        last_period = stop < boundary
        if last_period && !right_partials && natural_end > study_end && (extend || to > study_end)
            break
        end
        if keep_left
            finish = extend ? natural_end : min(natural_end, stop)
            push!(rows, (from=start, to=finish, policy_timestep=step))
        end
        last_period && break
        start = boundary
        keep_left = true
        if next_pol == boundary
            step += 1
            next_pol = from + step * basis.pol_period
        end
        if next_cal == boundary
            next_cal += basis.cal_period
        end
    end
    return rows
end
