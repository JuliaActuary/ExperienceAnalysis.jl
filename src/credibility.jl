"""
    LimitedFluctuation(; level=0.90, tolerance=0.05)

Square-root credibility for Poisson event counts. Full credibility requires
`(z / tolerance)^2` events with two-sided normal critical value `z`.
"""
struct LimitedFluctuation
    full::Float64
    function LimitedFluctuation(; level=0.90, tolerance=0.05)
        0 < level < 1 || throw(DomainError(level, "level must lie between zero and one"))
        0 < tolerance < 1 || throw(DomainError(tolerance, "tolerance must lie between zero and one"))
        full = (StatsFuns.norminvccdf((1 - Float64(level)) / 2) / tolerance)^2
        isfinite(full) && full > 0 || throw(ArgumentError("unrepresentable full credibility threshold"))
        return new(full)
    end
end

"""
    BuhlmannStraub(k)

Use a supplied positive ratio of expected process variance to variance of
hypothetical means. Its units must match the exposure used for credibility.
"""
struct BuhlmannStraub
    k::Float64
    function BuhlmannStraub(k)
        value = _nonnegative(k, "k")
        value > 0 || throw(DomainError(k, "k must be positive"))
        return new(value)
    end
end

"""
    credibility(method, volume)

Return the weight on observed experience. Supply actual counts for
`LimitedFluctuation` and exposure for `BuhlmannStraub`.
"""
function credibility(method::LimitedFluctuation, events::Integer)
    events >= 0 || throw(DomainError(events, "negative event count"))
    return min(1.0, sqrt(events / method.full))
end

function credibility(method::BuhlmannStraub, exposure::Real)
    w = _nonnegative(exposure, "exposure")
    return w == 0 ? 0.0 : inv(1 + method.k / w)
end
