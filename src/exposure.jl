abstract type Schedule end
Base.broadcastable(s::Schedule) = Ref(s)

"""
    Anniversary(period)

Start intervals at multiples of a positive `period` from issue.
Monthly anniversaries from January 31 return to March 31 after February.
"""
struct Anniversary{P<:DatePeriod} <: Schedule
    period::P
    function Anniversary(period::P) where {P<:DatePeriod}
        Dates.value(period) > 0 || throw(DomainError(period, "period must be positive"))
        new{P}(period)
    end
end

"""
    Calendar(period)

Start intervals on calendar boundaries. Use `Calendar(Quarter(1))` for quarters.
"""
struct Calendar{P<:DatePeriod} <: Schedule
    period::P
    function Calendar(period::P) where {P<:DatePeriod}
        Dates.value(period) > 0 || throw(DomainError(period, "period must be positive"))
        new{P}(period)
    end
end

"""
    Cutpoints(dates)

Start intervals on specified dates, such as rate changes. The last interval
is open-ended. Set a finite `study_end` if an event can extend exposure
beyond the last cut.
"""
struct Cutpoints <: Schedule
    dates::Vector{Date}
    Cutpoints(dates) = new(sort!(unique!(collect(Date, dates))))
end

"""
    Split(schedule, others...)

Combine schedules. Each interval starts at a boundary from any schedule
and ends at the next distinct boundary. Order and repeated dates make no
difference. Nested `Split` schedules are flattened.

```jldoctest
julia> using Dates, ExperienceAnalysis

julia> Split(Cutpoints([Date(2024, 7, 1)]), Split(Cutpoints([Date(2025, 1, 1)])))
Split(Cutpoints([Date("2024-07-01")]), Cutpoints([Date("2025-01-01")]))
```
"""
struct Split{T<:Tuple{Schedule,Vararg{Schedule}}} <: Schedule
    schedules::T
    function Split(schedule::Schedule, others::Schedule...)
        schedules = _flatten((schedule, others...))
        return new{typeof(schedules)}(schedules)
    end
end

_parts(s::Schedule) = (s,)
_parts(s::Split) = s.schedules
_flatten(::Tuple{}) = ()
_flatten(t::Tuple) = (_parts(first(t))..., _flatten(Base.tail(t))...)

function Base.show(io::IO, s::Split)
    print(io, "Split(")
    for (i, schedule) in enumerate(s.schedules)
        i > 1 && print(io, ", ")
        show(io, schedule)
    end
    print(io, ")")
end

# Locate the containing interval directly. Month/year distances can overcount
# by one before the anniversary day. Always add to issue to avoid drift.
_elapsed(a, b, ::Year) = year(b) - year(a)
_elapsed(a, b, ::Month) = 12 * (year(b) - year(a)) + month(b) - month(a)
_elapsed(a, b, ::Quarter) = div(_elapsed(a, b, Month(1)), 3)
_elapsed(a, b, ::Week) = div(Dates.value(b - a), 7)
_elapsed(a, b, ::Day) = Dates.value(b - a)

function _step(period, issue, date)
    n = div(_elapsed(issue, date, period), Dates.value(period))
    return n + 1 - (issue + n * period > date)
end

"""
    policy_step(period, issue, date)

Return the number of the policy period containing `date`. Period 1 starts
at `issue`. A date before issue raises a `DomainError`.
"""
function policy_step(period::DatePeriod, issue::Date, date::Date)
    date >= issue || throw(DomainError(date, "date precedes issue"))
    return _step(Anniversary(period).period, issue, date)
end

function _bounds(s::Anniversary, issue, date)
    n = _step(s.period, issue, date)
    return issue + (n - 1) * s.period, issue + n * s.period
end

function _bounds(s::Calendar, issue, date)
    first = floor(date, s.period)
    return first, first + s.period
end

function _bounds(s::Cutpoints, issue, date)
    i = searchsortedlast(s.dates, date)
    return (i == 0 ? issue : s.dates[i],
            i == length(s.dates) ? typemax(Date) : s.dates[i + 1])
end

# Latest start and earliest end. Recursing over the tuple, inlined, keeps the
# speed of nested pairs; map with maximum and minimum was about 5% slower.
@inline _bounds(s::Split, issue, date) = _bounds_all(s.schedules, issue, date)
@inline _bounds_all(t::Tuple{Schedule}, issue, date) = _bounds(first(t), issue, date)
@inline function _bounds_all(t::Tuple, issue, date)
    a, b = _bounds(first(t), issue, date)
    c, d = _bounds_all(Base.tail(t), issue, date)
    return max(a, c), min(b, d)
end

"""
    ActualActualPolicy(issue)
    ActualActualPolicy()

Measure exposure in policy years. Divide days in each policy year by its
length, then add the fractions. This is Actual/Actual ICMA with annual
anniversaries of `issue`. By default `Study` uses `ActualActualPolicy()`
and supplies each policy's issue date.

```jldoctest
julia> using Dates, ExperienceAnalysis

julia> yearfrac(Date(2024, 2, 29), Date(2025, 2, 28), ActualActualPolicy(Date(2020, 2, 29)))
1.0
```
"""
struct ActualActualPolicy{T<:Union{Nothing,Date}} <: DayCount
    issue::T
end
ActualActualPolicy() = ActualActualPolicy(nothing)

function Base.show(io::IO, dc::ActualActualPolicy)
    print(io, "ActualActualPolicy(")
    isnothing(dc.issue) || show(io, dc.issue)
    print(io, ")")
end

function DayCounts.yearfrac(from::Date, until::Date, dc::ActualActualPolicy{Date})
    from > until && return -yearfrac(until, from, dc)
    issue = dc.issue
    issue <= from || throw(DomainError(from, "interval starts before issue $issue"))
    i = _step(Year(1), issue, from)
    a, b = issue + Year(i - 1), issue + Year(i)
    until <= b && return Dates.value(until - from) / Dates.value(b - a)
    j = _step(Year(1), issue, until)
    c, d = issue + Year(j - 1), issue + Year(j)
    return Dates.value(b - from) / Dates.value(b - a) + (j - i - 1) +
           Dates.value(until - c) / Dates.value(d - c)
end

# The day count for one policy: the study's, with the policy's issue date
# when the study uses the policy-year default.
_for_policy(dc::DayCount, issue) = dc
_for_policy(::ActualActualPolicy{Nothing}, issue) = ActualActualPolicy(issue)

abstract type ObservationModel end

"""
    AnnualProbability()

Record whether the event occurred. The annual probability implies a
constant force within each row. Count exposure through the row end for
the target event, never past study end. SOA and ILEC studies continue
a death to the next anniversary.
"""
struct AnnualProbability <: ObservationModel end

"""
    IntervalProbability()

Supply the event probability for each interval given survival to its
start. This lets you choose how deaths fall within the year. A single
number applies unchanged to every row. As with [`AnnualProbability`](@ref),
an observed event counts once and gets exposure through the row end,
capped at study end.
"""
struct IntervalProbability <: ObservationModel end

const _BinaryModel = Union{AnnualProbability,IntervalProbability}

"""
    EventIntensity()

Count events and time at risk through the event day. Supply an annual intensity.
"""
struct EventIntensity <: ObservationModel end

"""
    Study(schedule, model; study_start=typemin(Date), study_end=typemax(Date),
          left_partials=true, right_partials=true, daycount=ActualActualPolicy())

Define the intervals and observation model (`AnnualProbability()`,
`IntervalProbability()` or `EventIntensity()`). Both study dates count.
Set `left_partials=false` to drop an interval cut short by `study_start`.
`right_partials=false` drops every interval scheduled to end after
`study_end`, even if the insured died or the policy lapsed before then.

Exposure is `yearfrac(from, until, daycount)`. The default counts actual
days by policy year regardless of schedule. Other DayCounts.jl conventions
include `ActualActualISDA()` for calendar years and `Actual365Fixed()`.
Exposure must be positive. With 30/360, splitting can change totals
and some one-day rows have zero exposure, raising a `DomainError`.
"""
struct Study{S<:Schedule,M<:ObservationModel,D<:DayCount}
    schedule::S
    model::M
    study_start::Date
    study_end::Date
    left_partials::Bool
    right_partials::Bool
    daycount::D

    function Study(schedule::S, model::M; study_start::Date=typemin(Date),
                   study_end::Date=typemax(Date), left_partials::Bool=true,
                   right_partials::Bool=true,
                   daycount::D=ActualActualPolicy()) where {S<:Schedule,M<:ObservationModel,D<:DayCount}
        study_start <= study_end || throw(DomainError(study_start, "study starts after $study_end"))
        new{S,M,D}(schedule, model, study_start, study_end, left_partials, right_partials, daycount)
    end
end
Base.broadcastable(s::Study) = Ref(s)

# Inclusive input dates are converted once at the observation boundary.
_after(date) = date == typemax(Date) ? date : date + Day(1)
_until(::EventIntensity, boundary, observed_stop, event) = min(boundary, observed_stop)
_until(::_BinaryModel, boundary, observed_stop, event) = event ? boundary : min(boundary, observed_stop)

"""
    exposure(study, issue, end_date; event=false)

Return a vector of named tuples for one continuous period of coverage.
`end_date` includes the last observed day. Use `missing` for an open
policy with a finite `study_end`.

Set `event=true` for the target decrement. Otherwise exposure stops at
exit and `actual` stays zero. Only `AnnualProbability()` and
`IntervalProbability()` continue a target event's exposure through the
interval, capped at study end.

Each row includes `from` and excludes `until`. It gives `policy_year`
at `from`, `exposure` in years, `actual` (0 or 1) and `model`.

```jldoctest
julia> using Dates, ExperienceAnalysis

julia> study = Study(Anniversary(Year(1)), EventIntensity());

julia> only(exposure(study, Date(2025), Date(2025, 3, 31))).until
2025-04-01
```
"""
function exposure(study::Study{S,M}, issue::Date, end_date::Union{Missing,Date};
                  event::Bool=false) where {S,M}
    stop = if ismissing(end_date)
        event && throw(ArgumentError("a target event needs an end date"))
        study.study_end == typemax(Date) && throw(ArgumentError("open policies need study_end"))
        typemax(Date)
    else
        end_date
    end
    issue <= stop || throw(DomainError(issue, "issue date follows end date $stop"))
    rows = Vector{@NamedTuple{from::Date, until::Date, policy_year::Int, exposure::Float64,
                       actual::Int, model::M}}()
    start = max(issue, study.study_start)
    horizon = _after(study.study_end)
    observed_stop = _after(min(stop, study.study_end))
    target = event && stop <= study.study_end
    daycount = _for_policy(study.daycount, issue)
    while start < observed_stop
        left, right = _bounds(study.schedule, issue, start)
        !study.right_partials && right > horizon && break
        if study.left_partials || max(left, issue) == start
            observed = target && stop < right
            until = _until(study.model, min(right, horizon), observed_stop, observed)
            until == typemax(Date) && throw(ArgumentError("open interval needs a finite study end"))
            years = yearfrac(start, until, daycount)
            isfinite(years) && years > 0 || throw(DomainError(years, "expected positive finite exposure"))
            push!(rows, (from=start, until=until, policy_year=_step(Year(1), issue, start),
                         exposure=Float64(years), actual=Int(observed), model=study.model))
        end
        start = right
    end
    return rows
end
