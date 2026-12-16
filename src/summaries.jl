_ratio(x, y) = iszero(y) ? missing : x / y

# Column names become a type parameter, so the compiler knows the type of each key.
_groupby(name::Symbol) = _groupby((name,))
_groupby(names::Tuple{Vararg{Symbol}}) = _select(Val(names))
_groupby(f) = f
_select(::Val{names}) where {names} = row -> NamedTuple{names}(map(name -> _column(row, name), names))

# Tables.jl gives every row of a vector the columns of its first row. A field
# that only some rows have, such as `expected`, would then vanish before the
# totals can reject the batch. A vector of named tuples needs no conversion.
_summary_rows(rows::AbstractVector{<:NamedTuple}) = rows
_summary_rows(rows) = Tables.namedtupleiterator(rows)

# One accumulator per group, in first-seen order, including for unsorted inputs.
_aggregate(update, finish, init, rows, by) = _accumulate(update, finish, init, rows, _groupby(by))

# The type parameters make Julia compile this loop for each grouping function.
function _accumulate(update::U, finish, init, rows, group::G) where {U,G}
    positions = Dict{NamedTuple,Int}()
    keys = NamedTuple[]
    totals = typeof(init())[]
    for row in rows
        key = group(row)
        i = get!(positions, key) do
            push!(keys, key)
            push!(totals, init())
            length(keys)
        end
        totals[i] = update(totals[i], row)
    end
    isempty(keys) && return NamedTuple[]
    return map(keys, totals) do key, total
        result = finish(total)
        any(n -> n in propertynames(result), propertynames(key)) &&
            throw(ArgumentError("group name conflicts with a summary column"))
        merge(key, result)
    end
end

# Preserve the information needed to combine batches before computing
# ratios, credibility or a posterior. A zero baseline with an observed event
# remains impossible even if the other rows have positive expectations.
struct ExperienceTotals
    rows::Int
    events::Int
    exposure::Float64
    actual::Float64
    expected::Union{Nothing,Float64}
    model::Union{Nothing,AnnualProbability,IntervalProbability,EventIntensity}
    weighted::Bool
    impossible::Bool
end

Base.zero(::Type{ExperienceTotals}) = ExperienceTotals(0, 0, 0.0, 0.0, nothing, nothing, false, false)
Base.zero(::ExperienceTotals) = zero(ExperienceTotals)

function Base.:+(a::ExperienceTotals, b::ExperienceTotals)
    a.rows == 0 && return b
    b.rows == 0 && return a
    a.model === b.model || throw(ArgumentError("cannot pool different observation models"))
    a.weighted == b.weighted || throw(ArgumentError("cannot pool counts with amounts"))
    isnothing(a.expected) == isnothing(b.expected) ||
        throw(ArgumentError("expected must be supplied on every row or none"))
    expected = isnothing(a.expected) ? nothing : a.expected + b.expected
    return ExperienceTotals(a.rows + b.rows, a.events + b.events, a.exposure + b.exposure,
                            a.actual + b.actual, expected, a.model, a.weighted,
                            a.impossible || b.impossible)
end

function _contribution(row, weight::W) where {W}
    w = isnothing(weight) ? 1.0 : _nonnegative(_lookup(row, weight), "weight")
    actual = _column(row, :actual)
    actual isa Integer && actual >= 0 || throw(ArgumentError("actual must be a nonnegative count"))
    years = _nonnegative(_column(row, :exposure), "exposure")
    years > 0 || throw(DomainError(years, "exposure must be positive"))
    expected = hasproperty(row, :expected) ? w * _nonnegative(row.expected, "expected") : nothing
    model = hasproperty(row, :model) ? row.model : nothing
    model isa _BinaryModel && actual > 1 && throw(ArgumentError("expected a binary outcome"))
    return ExperienceTotals(1, actual, w * years, w * actual, expected, model,
                            !isnothing(weight), actual > 0 && expected == 0)
end

"""
    experience_totals(rows; weight=nothing)

Reduce a batch to additive totals. Use `+` to combine disjoint batches of the
same study in the same units, then call `experience_summary` or, for
unweighted intensity data, `gamma_posterior`. An empty batch is the identity.
"""
function experience_totals(rows; weight::W=nothing) where {W}
    total = zero(ExperienceTotals)
    for row in _summary_rows(rows)
        total += _contribution(row, weight)
    end
    return total
end

function _grouped_totals(finish, t::ExperienceTotals, by, weight=nothing)
    by === () && isnothing(weight) || throw(ArgumentError("group and weight before pooling"))
    return t.rows == 0 ? NamedTuple[] : [finish(t)]
end

function _grouped_totals(finish, rows, by, weight=nothing)
    by === () && return _grouped_totals(finish, experience_totals(rows; weight), ())
    return _aggregate((t, r) -> t + _contribution(r, weight), finish,
                      () -> zero(ExperienceTotals), _summary_rows(rows), by)
end

function _summary(t, confidence, method)
    if t.weighted && (!isnothing(confidence) || method isa LimitedFluctuation)
        throw(ArgumentError("count-based inference requires unweighted experience"))
    end
    rate = _ratio(t.actual, t.exposure)
    expected = isnothing(t.expected) ? missing : t.expected
    ae = ismissing(expected) ? missing : _ratio(t.actual, expected)
    result = (events=t.events, exposure=t.exposure, actual=t.actual,
              expected=expected, rate=rate, ae=ae)
    if !isnothing(confidence)
        # Equal-tailed Garwood limits on the Poisson mean, scaled by fixed denominators.
        tail = (1 - confidence) / 2
        lo = t.events == 0 ? 0.0 : StatsFuns.chisqinvcdf(2.0 * t.events, tail) / 2
        hi = StatsFuns.chisqinvccdf(2.0 * t.events + 2, tail) / 2
        bounds = (rate_lower=lo / t.exposure, rate_upper=hi / t.exposure,
                  ae_lower=ismissing(ae) ? missing : lo / expected,
                  ae_upper=ismissing(ae) ? missing : hi / expected)
        result = merge(result, bounds)
    end
    if !isnothing(method)
        z = method isa LimitedFluctuation ? credibility(method, t.events) : credibility(method, t.exposure)
        blended = ismissing(rate) || ismissing(expected) ? missing :
                  z * rate + (1 - z) * expected / t.exposure
        result = merge(result, (credibility=z, adjusted_rate=blended))
    end
    return result
end

"""
    experience_summary(rows; by=(), weight=nothing, confidence=nothing, credibility=nothing)

Summarize an exposure table or other table of positive exposure, integer
actual counts and optional expected events. For a single summary you can
also pass precomputed [`experience_totals`](@ref).

Group by a symbol, tuple of symbols
or function returning a named tuple. Results follow first appearance.

`events` counts unweighted actual events. `weight` names an amount column or
computes one from a row. It scales actual, expected and exposure together.
`rate` and `ae` divide totals by exposure and expected events respectively.
Undefined ratios and unavailable expectations return `missing`.

`confidence=0.95` requests exact Poisson rate and A/E intervals under a fixed
denominator assumption. Use `credibility=LimitedFluctuation()` or
`credibility=BuhlmannStraub(k)` to blend observed and expected rates.
Poisson intervals and limited fluctuation require unweighted counts.

Each result has the group columns and `events`, `exposure`, `actual`, `expected`,
`rate` and `ae`. `confidence` adds `rate_lower`, `rate_upper`, `ae_lower` and
`ae_upper`. `credibility` adds `credibility` and `adjusted_rate`.
"""
function experience_summary(rows; by=(), weight=nothing, confidence=nothing,
                            credibility::Union{Nothing,LimitedFluctuation,BuhlmannStraub}=nothing)
    if !isnothing(confidence)
        0 < confidence < 1 || throw(DomainError(confidence, "confidence must be between zero and one"))
    end
    return _grouped_totals(t -> _summary(t, confidence, credibility), rows, by, weight)
end
