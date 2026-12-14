# Keep model parameters in their original numeric type, including AD numbers.
# The probability contribution uses log survival directly to avoid cancellation.
function _logterm(row, rate)
    t, y = row.exposure, row.actual
    y == 0 || y == 1 || throw(ArgumentError("expected one binary observation per interval"))
    if row.rate_basis === :probability
        0 <= rate <= 1 || return -Inf
        log_survival = t * log1p(-rate)
        return y == 0 ? log_survival : StatsFuns.log1mexp(log_survival)
    elseif row.rate_basis === :intensity
        rate >= 0 && isfinite(rate) || return -Inf
        return y == 0 ? -rate * t : log(rate) - rate * t
    end
    throw(ArgumentError("unknown rate basis $(row.rate_basis)"))
end

"""
    study_loglikelihood(rate, rows)

Log likelihood of unweighted `exposure_table` rows for a common annual rate,
a rate column name, or a function of each row. The stored `rate_basis` selects
the observation model. For `:probability`, observe a Bernoulli outcome with
probability `1 - (1 - q)^exposure`. For `:intensity`, observe time at risk
with log likelihood `actual * log(m) - m * exposure` up to a data-only constant.

Pass model parameters here after building the table once. A row function
can use covariates and automatic differentiation, including inside Turing.
"""
function study_loglikelihood(rate, rows)
    total = 0.0
    for row in Tables.namedtupleiterator(rows)
        total += _logterm(row, _lookup(row, rate))
    end
    return total
end

mutable struct _PoissonData
    events::Int
    offset::Float64
end
_PoissonData() = _PoissonData(0, 0.0)

function _add_observation!(data, row, offset)
    row.rate_basis === :intensity ||
        throw(ArgumentError("gamma_posterior requires :intensity rows with time at risk"))
    row.actual in (0, 1) || throw(ArgumentError("expected one binary observation per interval"))
    base = _nonnegative(_column(row, offset), offset)
    iszero(base) && row.actual == 1 &&
        throw(ArgumentError("an event is impossible with zero $offset"))
    data.events += row.actual
    data.offset += base
end

"""
    gamma_posterior(rows; shape, rate, offset=:exposure, by=(), level=0.95)

Update a Gamma prior independently for each group of unweighted `:intensity`
rows from `exposure_table`. Both prior and posterior use **shape and rate**.
With `offset=:exposure` estimate an annual intensity. With `offset=:expected`
estimate a common multiplier on the supplied baseline intensities (A/E).

Return totals, posterior shape, rate, mean and equal-tailed credible bounds.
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
        a = shape + data.events
        b = rate + data.offset
        return (events=data.events, offset=data.offset, shape=a, rate=b, mean=a / b,
                lower=StatsFuns.gammainvcdf(a, inv(b), tail),
                upper=StatsFuns.gammainvccdf(a, inv(b), tail))
    end
    return _aggregate((data, row) -> _add_observation!(data, row, offset),
                      finish, _PoissonData, Tables.namedtupleiterator(rows), by)
end
