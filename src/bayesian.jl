# Keep model parameters in their original numeric type, including AD numbers.
# The probability contribution uses log survival directly to avoid cancellation.
function _logterm(::AnnualProbability, y, t, q)
    0 <= q <= 1 || return -Inf
    log_survival = _logsurvival(q, t)
    return y == 0 ? log_survival : StatsFuns.log1mexp(log_survival)
end

function _logterm(::IntervalProbability, y, t, p)
    0 <= p <= 1 || return -Inf
    return y == 0 ? log1p(-p) : log(p)
end

function _logterm(::EventIntensity, y, t, m)
    m >= 0 && isfinite(m) || return -Inf
    return y == 0 ? -m * t : y * log(m) - m * t
end

"""
    study_loglikelihood(rate, rows)

Log likelihood of unweighted `exposure_table` rows for a common rate,
a rate column name, or a function of each row. The stored `model` selects
the observation model. For `AnnualProbability()`, observe a Bernoulli outcome with
probability `1 - (1 - q)^exposure`. For `IntervalProbability()`, the rate is the
Bernoulli probability itself. For `EventIntensity()`, observe time at risk
with log likelihood `actual * log(m) - m * exposure` up to a data-only constant.

For a single intensity, pass unweighted [`experience_totals`](@ref) in place
of rows to evaluate the same likelihood in constant time. Use rows for
probability models and varying rates.

Pass model parameters here after building the table once. A row function
can use covariates and automatic differentiation, including inside Turing.
"""
function study_loglikelihood(rate::F, rows) where {F}
    total = 0.0
    for row in Tables.namedtupleiterator(rows)
        row.actual in (0, 1) || throw(ArgumentError("expected one binary observation per interval"))
        total += _logterm(row.model, row.actual, row.exposure, _lookup(row, rate))
    end
    return total
end

function _require_intensity(t)
    t.model isa EventIntensity && !t.weighted ||
        throw(ArgumentError("requires unweighted EventIntensity() observations"))
end

function study_loglikelihood(rate::Real, t::ExperienceTotals)
    t.rows == 0 && return zero(rate)
    _require_intensity(t)
    return _logterm(t.model, t.events, t.exposure, rate)
end

"""
    gamma_posterior(rows; shape, rate, offset=:exposure, by=(), level=0.95)

Update a Gamma prior independently for each group of unweighted `EventIntensity()`
rows from `exposure_table` or their combined totals. Both prior and posterior use **shape and rate**.
With `offset=:exposure` estimate an annual intensity. With `offset=:expected`
estimate a common multiplier on the supplied baseline intensities (A/E).

Each result has the group columns, the totals `events` and `offset`, the posterior
`shape`, `rate` and `mean`, and equal-tailed credible bounds `lower` and `upper`.
For Distributions.jl use `Gamma(result.shape, inv(result.rate))` because its
second argument is scale. For partial pooling or probability studies use
[`study_loglikelihood`](@ref) in a custom model.
"""
function gamma_posterior(rows; shape, rate, offset::Symbol=:exposure, by=(), level=0.95)
    offset in (:exposure, :expected) || throw(ArgumentError("use :exposure or :expected"))
    isfinite(shape) && shape > 0 || throw(DomainError(shape, "positive finite shape required"))
    isfinite(rate) && rate > 0 || throw(DomainError(rate, "positive finite rate required"))
    0 < level < 1 || throw(DomainError(level, "level must lie between zero and one"))
    tail = (1 - level) / 2
    function finish(data)
        _require_intensity(data)
        base = getproperty(data, offset)
        isnothing(base) && throw(ArgumentError("supply expected rates for an A/E posterior"))
        offset === :expected && data.impossible &&
            throw(ArgumentError("an event is impossible with zero expected events"))
        a = shape + data.events
        b = rate + base
        return (events=data.events, offset=base, shape=a, rate=b, mean=a / b,
                lower=StatsFuns.gammainvcdf(a, inv(b), tail),
                upper=StatsFuns.gammainvccdf(a, inv(b), tail))
    end
    return _grouped_totals(finish, rows, by)
end
