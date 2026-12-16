mutable struct _Transactions
    intervals::Int
    active::Int
    count::Int
    amount::Float64
    exposure::Float64
end
_Transactions() = _Transactions(0, 0, 0, 0.0, 0.0)

function _transaction_result(t)
    return (intervals=t.intervals, active_intervals=t.active, transactions=t.count,
            amount=t.amount, exposure=t.exposure, frequency=t.count / t.exposure,
            utilization=t.active / t.intervals, average_amount=_ratio(t.amount, t.count),
            amount_per_exposure=t.amount / t.exposure)
end

"""
    transaction_summary(rows, transactions; id=:policy_id, date=:date,
                        amount=:amount, by=(), unmatched=:error)

Match each transaction to a half-open exposure interval for its policy.
Use `EventIntensity()` for actual time at risk. Intervals must be disjoint within each ID.
An unmatched transaction raises an error unless `unmatched=:ignore`.

Report signed totals, frequency per exposure year, utilization (share of
intervals with activity), average transaction amount and amount per year.
Grouping uses exposure columns, including intervals with no transactions.

Each result has the group columns and `intervals`, `active_intervals`,
`transactions`, `amount`, `exposure`, `frequency`, `utilization`,
`average_amount` and `amount_per_exposure`.
"""
function transaction_summary(rows, transactions; id::Symbol=:policy_id, date::Symbol=:date,
                             amount::Symbol=:amount, by=(), unmatched::Symbol=:error)
    unmatched in (:ignore, :error) || throw(ArgumentError("use :ignore or :error for unmatched"))
    records = rows isa Vector{<:NamedTuple} ? rows : Tables.rowtable(rows)
    index = Dict{Any,Vector{Int}}()
    for (i, row) in enumerate(records)
        key = _column(row, id)
        ismissing(key) && throw(ArgumentError("missing policy ID"))
        if hasproperty(row, :model) && !(row.model isa EventIntensity)
            throw(ArgumentError("transaction studies need EventIntensity() exposure"))
        end
        row.from isa Date && row.until isa Date && row.from < row.until ||
            throw(ArgumentError("invalid interval for $key"))
        push!(get!(Vector{Int}, index, key), i)
    end
    for indices in values(index)
        sort!(indices; by=i -> records[i].from)
        for j in 2:length(indices)
            records[indices[j-1]].until <= records[indices[j]].from ||
                throw(ArgumentError("overlapping exposure intervals for the same policy"))
        end
    end
    counts = zeros(Int, length(records))
    amounts = zeros(length(records))
    for tx in Tables.namedtupleiterator(transactions)
        key, day = _column(tx, id), _column(tx, date)
        ismissing(key) && throw(ArgumentError("missing transaction policy ID"))
        day::Date
        indices = get(index, key, nothing)
        j = isnothing(indices) ? 0 : searchsortedlast(indices, day;
            by=x -> x isa Date ? x : records[x].from)
        if j == 0 || records[indices[j]].until <= day
            unmatched === :ignore && continue
            throw(ArgumentError("no exposure for policy $key on $day"))
        end
        i = indices[j]
        value = _column(tx, amount)
        value isa Real && isfinite(value) || throw(ArgumentError("invalid transaction amount"))
        amounts[i] += value
        counts[i] += 1
    end
    function update!(t, pair)
        i, row = pair
        years = _nonnegative(row.exposure, "exposure")
        years > 0 || throw(DomainError(years, "exposure must be positive"))
        t.intervals += 1
        t.active += counts[i] > 0
        t.count += counts[i]
        t.amount += amounts[i]
        t.exposure += years
        return t
    end
    group = _groupby(by)
    return _aggregate(update!, _transaction_result, _Transactions, enumerate(records), pair -> group(last(pair)))
end
