_ratio(x, y) = iszero(y) ? missing : x / y

_groupby(name::Symbol) = _groupby((name,))
function _groupby(names::Tuple)
    all(x -> x isa Symbol, names) || throw(ArgumentError("group names must be symbols"))
    return row -> NamedTuple{names}(map(name -> _column(row, name), names))
end
_groupby(f) = f

# One accumulator per group, in first-seen order, including for unsorted inputs.
function _aggregate(update!, finish, init, rows, by)
    group = _groupby(by)
    positions = Dict{NamedTuple,Int}()
    keys = NamedTuple[]
    totals = typeof(init())[]
    for row in rows
        key = group(row)
        key isa NamedTuple || throw(ArgumentError("group function must return a named tuple"))
        i = get!(positions, key) do
            push!(keys, key)
            push!(totals, init())
            length(keys)
        end
        update!(totals[i], row)
    end
    isempty(keys) && return NamedTuple[]
    return map(keys, totals) do key, total
        result = finish(total)
        any(n -> n in propertynames(result), propertynames(key)) &&
            throw(ArgumentError("group name conflicts with a summary column"))
        merge(key, result)
    end
end

mutable struct _Experience
    count::Int
    exposure::Float64
    actual::Float64
    expected::Float64
    has_expected::Union{Nothing,Bool}
end
_Experience() = _Experience(0, 0.0, 0.0, 0.0, nothing)

function _accumulate!(t::_Experience, row, weight)
    w = isnothing(weight) ? 1.0 : _nonnegative(_lookup(row, weight), "weight")
    actual = _column(row, :actual)
    actual isa Integer && actual >= 0 || throw(ArgumentError("actual must be a nonnegative count"))
    exposed = _nonnegative(_column(row, :exposure), "exposure")
    exposed > 0 || throw(DomainError(exposed, "exposure must be positive"))
    has_expected = :expected in propertynames(row)
    !isnothing(t.has_expected) && t.has_expected != has_expected &&
        throw(ArgumentError("expected must be supplied on every row or none"))
    t.count = Base.Checked.checked_add(t.count, Int(actual))
    t.exposure += w * exposed
    t.actual += w * actual
    t.has_expected = has_expected
    if has_expected
        t.expected += w * _nonnegative(row.expected, "expected")
    end
    return nothing
end

function _summary(t, confidence, method)
    all(isfinite, (t.actual, t.exposure, t.expected)) || throw(OverflowError("nonfinite total"))
    rate = _ratio(t.actual, t.exposure)
    expected = t.has_expected ? t.expected : missing
    ae = t.has_expected ? _ratio(t.actual, expected) : missing
    result = (events=t.count, exposure=t.exposure, actual=t.actual,
              expected=expected, rate=rate, ae=ae)
    if !isnothing(confidence)
        # Equal-tailed Garwood limits on the Poisson mean, scaled by fixed denominators.
        tail = (1 - confidence) / 2
        lo = t.count == 0 ? 0.0 : StatsFuns.chisqinvcdf(2.0 * t.count, tail) / 2
        hi = StatsFuns.chisqinvccdf(2.0 * t.count + 2, tail) / 2
        bounds = (rate_lower=lo / t.exposure, rate_upper=hi / t.exposure,
                  ae_lower=ismissing(ae) ? missing : lo / expected,
                  ae_upper=ismissing(ae) ? missing : hi / expected)
        result = merge(result, bounds)
    end
    if !isnothing(method)
        z = method isa LimitedFluctuation ? credibility(method, t.count) : credibility(method, t.exposure)
        blended = ismissing(rate) || !t.has_expected ? missing :
                  z * rate + (1 - z) * expected / t.exposure
        result = merge(result, (credibility=z, adjusted_rate=blended))
    end
    return result
end

"""
    experience_summary(rows; by=(), weight=nothing, confidence=nothing, credibility=nothing)

Summarize an exposure table or other table of positive exposure, integer
actual counts and optional expected events. Group by a symbol, tuple of symbols
or function returning a named tuple. Results follow first appearance.

`events` counts unweighted actual events. `weight` names an amount column or
computes one from a row. It scales actual, expected and exposure together.
`rate` and `ae` divide totals by exposure and expected events respectively.
Undefined ratios and unavailable expectations return `missing`.

`confidence=0.95` requests exact Poisson rate and A/E intervals under a fixed
denominator assumption. Use `credibility=LimitedFluctuation()` or
`credibility=BuhlmannStraub(k)` to blend observed and expected rates.
Poisson intervals and limited fluctuation require unweighted counts.
"""
function experience_summary(rows; by=(), weight=nothing, confidence=nothing,
                            credibility::Union{Nothing,LimitedFluctuation,BuhlmannStraub}=nothing)
    if !isnothing(confidence)
        0 < confidence < 1 || throw(DomainError(confidence, "confidence must be between zero and one"))
    end
    if !isnothing(weight) && (!isnothing(confidence) || credibility isa LimitedFluctuation)
        throw(ArgumentError("count-based inference requires unweighted experience"))
    end
    rows isa AbstractVector && isempty(rows) && return NamedTuple[]
    return _aggregate((t, r) -> _accumulate!(t, r, weight),
                      t -> _summary(t, confidence, credibility), _Experience,
                      Tables.namedtupleiterator(rows), by)
end
