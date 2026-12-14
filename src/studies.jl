"""
    exposure_fraction(from::Date, to::Date; issue=nothing)

Years of exposure, including both endpoints. Divide each calendar year's days
by its length (Actual/Actual ISDA). With `issue`, use policy years instead,
including February 29 anniversaries. Complete years contribute exactly one.
"""
function exposure_fraction(from::Date, to::Date; issue=nothing)
    from <= to || throw(DomainError(to, "end precedes start"))
    origin = isnothing(issue) ? Date(year(from), 1, 1) : issue
    origin <= from || throw(DomainError(from, "interval starts before issue"))
    a, b, i = _policy_bounds(origin, from, Year(1))
    to < b && return (Dates.value(to - from) + 1) / Dates.value(b - a)
    c, d, j = _policy_bounds(origin, to, Year(1))
    return Dates.value(b - from) / Dates.value(b - a) + (j - i - 1) +
           (Dates.value(to - c) + 1) / Dates.value(d - c)
end

function _column(row, name::Symbol)
    name in propertynames(row) || throw(ArgumentError("missing column $name"))
    return getproperty(row, name)
end

_lookup(row, name::Symbol) = _column(row, name)
_lookup(row, value::Real) = value
_lookup(row, f) = f(row)

function _nonnegative(value, label)
    value isa Real && isfinite(value) && value >= 0 && isfinite(Float64(value)) ||
        throw(ArgumentError("$label must be a finite nonnegative number, got $value"))
    return Float64(value)
end

function _expected(row, rates, basis)
    rate = _nonnegative(_lookup(row, rates), "expected rate")
    if basis === :intensity
        return _nonnegative(rate * row.exposure, "expected events")
    end
    rate <= 1 || throw(DomainError(rate, "annual probability exceeds one"))
    return -expm1(row.exposure * log1p(-rate))
end

function _study_rows(basis, row, issue, termination, event, expected, rate_basis,
                     fraction, study_end, options)
    for name in (:from, :to, :policy_timestep, :exposure, :actual, :expected)
        name in propertynames(row) && throw(ArgumentError("rename reserved census column $name"))
    end
    start = _column(row, issue)
    stop = _column(row, termination)
    target = isnothing(event) ? false : _lookup(row, event)
    target isa Bool || throw(ArgumentError("event must resolve to true or false"))
    if ismissing(stop)
        target && throw(ArgumentError("a target event needs an end date"))
        study_end == typemax(Date) && throw(ArgumentError("open policies need study_end"))
        stop = typemax(Date)
    end
    start isa Date && stop isa Date || throw(ArgumentError("issue and end must be dates"))
    intervals = exposure(basis, start, stop, target && rate_basis === :probability;
                         study_end=study_end, options...)
    return map(intervals) do interval
        observed = target && stop <= study_end && interval.from <= stop <= interval.to
        detail = merge(row, interval)
        years = if isnothing(fraction)
            origin = isnothing(basis.pol_period) ? nothing : start
            exposure_fraction(interval.from, interval.to; issue=origin)
        else
            _nonnegative(fraction(detail), "exposure fraction")
        end
        years > 0 || throw(DomainError(years, "a retained interval needs positive exposure"))
        result = merge(detail, (exposure=years, actual=Int(observed)))
        isnothing(expected) && return result
        return merge(result, (expected=_expected(result, expected, rate_basis),))
    end
end

"""
    exposure_table(basis, census; issue=:issue_date, termination=:end_date,
                   event=:event, expected=nothing, rate_basis=:probability,
                   fraction=nothing, study_start=typemin(Date), study_end=typemax(Date),
                   left_partials=true, right_partials=true)

Expand a Tables.jl census with one record per policy spell. Return named tuples
retaining census columns and adding `from`, `to`, `policy_timestep`, `exposure`
(in years), `actual` (0 or 1), and optionally `expected` (events). These column
names are reserved. An open spell can have a missing end with a finite study end.

`event` is a Boolean column name, a predicate on a census row, or `nothing` for
a study without terminating events. For `:probability`, continue the target
event to interval end and convert an annual probability q to 1 − (1 − q)^exposure.
For `:intensity`, stop on the event date and multiply the annual intensity by
exposure. `expected` supplies that annual input as a number, a column name or a
function of the expanded row. Leave it out for observed experience only.

By default use policy years on an anniversary or combined basis and calendar
years otherwise. Override with `fraction = row -> ...` on the dated row.
"""
function exposure_table(basis::AnniversaryCalendar, census;
                        issue::Symbol=:issue_date, termination::Symbol=:end_date,
                        event=:event, expected=nothing, rate_basis::Symbol=:probability,
                        fraction=nothing, study_start::Date=typemin(Date),
                        study_end::Date=typemax(Date), left_partials::Bool=true,
                        right_partials::Bool=true)
    rate_basis in (:probability, :intensity) || throw(ArgumentError("unknown rate basis $rate_basis"))
    study_start <= study_end || throw(DomainError(study_start, "study starts after $study_end"))
    options = (study_start=study_start, left_partials=left_partials, right_partials=right_partials)
    rows = [detail for row in Tables.namedtupleiterator(census)
            for detail in _study_rows(basis, row, issue, termination, event, expected,
                                      rate_basis, fraction, study_end, options)]
    # An empty flattened comprehension can infer Any[], which is not a row table.
    return isempty(rows) ? NamedTuple[] : rows
end
