function _column(row, name::Symbol)
    name in propertynames(row) || throw(ArgumentError("missing column $name"))
    return getproperty(row, name)
end

_lookup(row, name::Symbol) = _column(row, name)
_lookup(row, value::Real) = value
_lookup(row, f) = f(row)

function _nonnegative(value, label)
    value isa Real && isfinite(value) && value >= 0 ||
        throw(ArgumentError("$label must be a finite nonnegative number, got $value"))
    return Float64(value)
end

_logsurvival(q, years) = years * log1p(-q)
_expected(::AnnualProbability, q, years) = -expm1(_logsurvival(q, years))
_expected(::IntervalProbability, p, years) = p <= 1 ? p : throw(DomainError(p, "expected a probability"))
_expected(::EventIntensity, m, years) = m * years

function _study_rows(study, row, issue, termination, event::E, expected::X) where {E,X}
    for name in (:from, :until, :policy_year, :exposure, :actual, :expected, :model)
        name in propertynames(row) && throw(ArgumentError("rename reserved census column $name"))
    end
    target = isnothing(event) ? false : _lookup(row, event)
    intervals = exposure(study, _column(row, issue), _column(row, termination); event=target)
    return map(intervals) do interval
        detail = merge(row, interval)
        isnothing(expected) && return detail
        rate = _nonnegative(_lookup(detail, expected), "expected rate")
        merge(detail, (expected=_expected(study.model, rate, interval.exposure),))
    end
end

"""
    exposure_table(study, census; issue=:issue_date, termination=:end_date,
                   event=:event, expected=nothing)

Supply a Tables.jl census with one row per continuous period of coverage.
Each [`exposure`](@ref) row retains the census columns. The names `from`, `until`,
`policy_year`, `exposure`, `actual`, `model` and `expected` are reserved.

`issue` and `termination` name the date columns. For `event`, name a Boolean
column, pass a function returning a Boolean for each census row, or use
`nothing` to count no exits.

Omit `expected` for observed experience alone. To add an `expected` column
of event counts, supply a rate as a number, column name or function of
the exposure row.

- `AnnualProbability()` converts annual probability q to 1 − (1 − q)^exposure.
- `IntervalProbability()` uses the row probability unchanged.
- `EventIntensity()` multiplies annual intensity by exposure.
"""
function exposure_table(study::Study, census; issue::Symbol=:issue_date,
                        termination::Symbol=:end_date, event=:event, expected=nothing)
    # Columns give every census row one concrete type, even when a row vector
    # mixes `missing` and dates. Otherwise the output rows have several types
    # and every later pass over them dispatches at run time.
    columns = Tables.columntable(census)
    rows = [detail for row in Tables.namedtupleiterator(columns)
            for detail in _study_rows(study, row, issue, termination, event, expected)]
    return isempty(rows) ? NamedTuple[] : rows
end
