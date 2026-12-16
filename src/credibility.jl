"""
    LimitedFluctuation(; level=0.90, tolerance=0.05)

Use square-root credibility for Poisson counts. Full credibility requires
`(z / tolerance)^2` events, where `z` is the two-sided normal critical
value for `level`.
"""
struct LimitedFluctuation
    full::Float64
    function LimitedFluctuation(; level=0.90, tolerance=0.05)
        0 < level < 1 || throw(DomainError(level, "level must lie between zero and one"))
        0 < tolerance < 1 || throw(DomainError(tolerance, "tolerance must lie between zero and one"))
        full = (StatsFuns.norminvccdf((1 - Float64(level)) / 2) / tolerance)^2
        return new(full)
    end
end

"""
    BuhlmannStraub(k)

Set `k` to the positive ratio of expected process variance to variance
of hypothetical means, expressed in the same units as exposure.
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

Return the weight on the observed rate. Use the event count as `volume`
for `LimitedFluctuation` and exposure for `BuhlmannStraub`.
"""
function credibility(method::LimitedFluctuation, events::Integer)
    events >= 0 || throw(DomainError(events, "negative event count"))
    return min(1.0, sqrt(events / method.full))
end

function credibility(method::BuhlmannStraub, exposure::Real)
    w = _nonnegative(exposure, "exposure")
    return w == 0 ? 0.0 : inv(1 + method.k / w)
end
