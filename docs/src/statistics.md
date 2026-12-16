# Statistical assumptions

## What do you want to estimate?

Suppose mortality rose after the level premium term ended. Before you choose a method, decide whose mortality you want to measure and what you'll use the answer for.

**How did this block compare with the table?** Divide deaths by [expected deaths](#Expected-events) on the same exposure. The [basic mortality study](basic.md) shows how to get both counts from `experience_summary`. For a comparison by amount, weight both sides by the benefit.

**What was mortality among lives still in force?** With `EventIntensity()`, count deaths and time at risk through death, lapse or study end. The package gives you deaths per year at risk. You can measure that rate even when [lapse depends on health](#When-lapse-depends-on-health). To use it for renewals next year, consider how the mix of lives might change.

**What would mortality have been if nobody had lapsed?** A policy record usually tells us nothing about deaths after lapse. You need a model for those missing outcomes. The [projection from issue](inception.md#A-new-policy-issued-at-age-45) calculates death probabilities without lapses by assuming mortality and lapse are independent given the characteristics in the model.

**How many death claims might we pay next year?** Start with the lives in force and project who will remain covered. For a range of possible counts, allow for uncertainty in the rates and for chance variation even at fixed rates. The [Turing example](turing.md#Annual-probabilities-and-death-counts) simulates counts for a fixed group. For your own forecast, adapt it to your block's renewal and lapse assumptions.

## Expected events

Supply a rate in the `expected` argument of `exposure_table`. The `expected` column it returns gives the expected number of events for each row. Don't multiply that column by exposure again.

### Exposure of a row

For the event you're studying, `AnnualProbability()` and `IntervalProbability()` count exposure through the end of the interval. `EventIntensity()` counts through the event day.

All three models stop at the study end or on the day of a competing exit, such as a lapse in a mortality study. See [Events in a partial policy year](#Events-in-a-partial-policy-year) for the comparison with industry rules.

### From a rate to expected events

Use the rate that matches the model. Here `t` is the row's `exposure` in years.

| Model | Rate you supply | Expected events in the row |
|:---|:---|:---|
| `AnnualProbability()` | `q`, the probability for a full year | `1 - (1 - q)^t` |
| `IntervalProbability()` | `p`, the probability for this row | `p` |
| `EventIntensity()` | `m`, the intensity per year | `m * t` |

### One death under each model

For a March 31 death in a study ending June 30, the probability models count 181 days and the intensity model counts 90. All three calculations below assume a constant intensity of 0.04 per year.

```@example rates
using Dates, DataFrames, ExperienceAnalysis

census = DataFrame(
    issue_date = [Date(2025, 1, 1)],
    end_date = [Date(2025, 3, 31)],
    event = [true],
)

m = 0.04                     # intensity per year
q = 1 - exp(-m)              # probability for a full year
p = 1 - exp(-m * 181 / 365)  # probability for January 1 to June 30

function death_row(model, rate)
    study = Study(Anniversary(Year(1)), model; study_end = Date(2025, 6, 30))
    return only(exposure_table(study, census; expected = rate))
end

deaths = [
    death_row(AnnualProbability(), q),
    death_row(IntervalProbability(), p),
    death_row(EventIntensity(), m),
]

@assert deaths[1].expected ≈ deaths[2].expected ≈ p # hide
@assert deaths[3].expected ≈ 0.04 * 90 / 365 # hide
select(DataFrame(deaths), :model, :until, :exposure, :actual, :expected)
```

### Points to check

- Split rows wherever the rate changes under `AnnualProbability()` or `EventIntensity()`. Both assume a constant force within each row. For uniform deaths or another assumption, supply `p` to `IntervalProbability()` as in [Choose how deaths fall within a year](within_year.md).
- The observed `rate` is `actual` divided by `exposure`. With partial years it can differ from the fitted annual probability.
- When deaths and lapses compete, a probability model counts time after death during which the policy might have lapsed. Expected deaths and the likelihood are then approximate. Use `EventIntensity()` if you have exit dates. See [When lapse depends on health](#When-lapse-depends-on-health) for how the mix of lives can change.

## When lapse depends on health

Suppose the premium jumps at the end of a level premium term. Healthier lives can find cheaper coverage elsewhere and are more likely to leave. Why might mortality rise among those who stay, even though the increase changed no one's health?

```@setup renewal
using ExperienceAnalysis
include(pkgdir(ExperienceAnalysis, "docs", "figures.jl"))
```

```@example renewal
lapse_figure() # hide
```

The arrows show our assumptions. Premium and health affect lapse. Health also affects mortality. A lapse ends our observation of a life. Neither lapsing nor paying the higher premium changes that person's chance of dying. But when we restrict the study to lives that renew, we also select on health.

We'll compare the years just before and after renewal. The figures are made up. For simplicity we record deaths on the last day of each year and lapses at renewal. Each life in force at the start contributes a full year.

```@example renewal
using DataFrames, ExperienceAnalysis

book = DataFrame(
    health = ["Better", "Poorer"],
    lives = [1_000, 1_000],
    deaths = [10, 30],
    lapses = [790, 170],
)
book.renewed = book.lives .- book.deaths .- book.lapses
book.lapse_rate = book.lapses ./ (book.lives .- book.deaths)
@assert book.renewed == [200, 800] && sum(book.renewed) == 1_000 # hide
@assert book.lapse_rate[1] > book.lapse_rate[2] # hide
book
```

We assume constant mortality intensities of 0.01 and 0.03 per year and choose counts so the observed rates match them exactly. The table uses 0.02 per year for everyone. We can pass these group totals directly to `experience_summary`.

```@example renewal
cells = DataFrame(
    period = ["Before", "Before", "After", "After"],
    health = vcat(book.health, book.health),
    exposure = vcat(book.lives, book.renewed),
    actual = vcat(book.deaths, [2, 24]),
)
cells.expected = 0.02 .* cells.exposure

block = DataFrame(experience_summary(cells; by = :period))
@assert block.exposure == [2_000, 1_000] # hide
@assert block.actual == [40, 26] && block.expected == [40, 20] # hide
@assert block.ae ≈ [1.00, 1.30] # hide
block
```

A/E rose from 1.00 (40 deaths against 40 expected) to 1.30 (26 against 20). Now compare each group with the same table.

```@example renewal
groups = DataFrame(experience_summary(cells; by = (:health, :period)))
sort!(groups, :health)
@assert groups.expected ≈ [20, 4, 20, 16] # hide
@assert groups.expected ≈ 0.02 .* groups.exposure # hide
@assert groups.rate ≈ [0.01, 0.01, 0.03, 0.03] # hide
@assert groups.ae ≈ [0.50, 0.50, 1.50, 1.50] # hide
groups
```

Neither group's A/E changed. Healthier lives lapsed more often, so 800 of the 1,000 renewals were lives in poorer health. The higher A/E correctly describes the remaining block and can help us project it. It can't tell us what the premium did to mortality or what mortality would have been without lapses.

If you recorded health before renewal, include it in both the lapse and mortality models. To project without lapses, apply each group's mortality rate to all its survivors at renewal. This assumes that within each group those who left had the same underlying mortality as those who stayed and that coverage itself has no effect. If nobody in a group renews, you'll need another source for its rate.

Without health information, the policy records alone can't separate a change in the mix from a change in mortality within groups. Show how your projection varies under different assumptions about those who left.

## Confidence intervals

Use `confidence = 0.95` for unweighted Poisson counts. `experience_summary` divides the equal-tailed [Garwood limits](https://www.math.mcmaster.ca/peter/s743/poissonalpha.html) for the mean count by exposure for rate limits and by expected events for A/E limits. Zero events give a lower limit of zero and a positive upper limit.

The calculation holds both denominators fixed and ignores uncertainty in the expected basis. Check the Poisson assumption for frequent events or correlated lives. Count intervals are unavailable for amount-weighted studies.

## Credibility

Credibility `Z` tells you how much weight to give the observed rate. `experience_summary` reports `Z * observed_rate + (1 - Z) * expected_rate` as `adjusted_rate`. The expected rate is total expected events divided by exposure. Without expectations, `adjusted_rate` is `missing`.

**Limited fluctuation.** How many events do we need for a given precision? For an unweighted Poisson count, `LimitedFluctuation()` uses the convention of a 90% chance that the count falls within 5% of its mean. The two-sided normal approximation gives about 1,082 events for full credibility. Divide the observed count by that threshold, take the square root and cap it at one.

Use this convention when a standard or reviewer calls for it. The threshold reflects the chosen precision and says nothing about how much underlying rates differ among lives or blocks. See the SOA's [Credibility Methods Applied to Life, Health, and Pensions](https://www.soa.org/globalassets/assets/files/resources/tables-calcs-tools/credibility-methods-life-health-pensions.pdf).

**Bühlmann–Straub.** How much of the difference between comparable blocks might be due to chance? If you can estimate the variation within and between blocks, use `BuhlmannStraub(k)`. It gives `Z = w / (w + k)` for exposure `w`. Estimate `k`, the ratio of expected process variance to variance of hypothetical means, for your population and weighting convention. Use the same units as exposure. See the [actuar credibility models](https://mirror.uned.ac.cr/cran/web/packages/actuar/refman/actuar.html).

With a common mean as the expected rate, this is partial pooling. Less exposure gives the mean more weight. Here you supply `k`. In [Partial pooling with Turing](turing.md#How-the-groups-share-experience), we estimate the spread between groups along with their rates.

At 50% credibility, an observed rate of 0.03 and an expected rate of 0.05 give an adjusted rate of 0.04.

```@example rates
standard = LimitedFluctuation(level = 0.90, tolerance = 0.05) # hide
@assert standard == LimitedFluctuation() # hide
@assert round(1 / credibility(standard, 1)^2) == 1_082 # hide
cell = DataFrame(exposure = [100.0], actual = [3], expected = [5.0])
result = experience_summary(
    cell;
    confidence = 0.95,
    credibility = BuhlmannStraub(100),
)

@assert only(result).credibility == 0.5 && only(result).adjusted_rate ≈ 0.04 # hide
select(
    DataFrame(result),
    :events, :rate, :rate_lower, :rate_upper, :credibility, :adjusted_rate,
)
```

## Confidence or credible intervals?

A confidence level describes how often intervals calculated from repeated samples cover the true parameter. A credible interval gives a range with a specified posterior probability given the data, model and prior. See the [Bayesian tutorial](bayesian.md).

## Events in a partial policy year

If a row ends before the next policy anniversary, both probability models stop a death's exposure at the row end. The SOA and ILEC rule continues it to the anniversary, even past December 31 or study end. On short rows, the SOA and ILEC formula for expected deaths, `q * exposure`, can give a different result even when exposure agrees.

The Society of Actuaries (SOA) describes this rule in [Experience Study Calculations](https://www.soa.org/globalassets/assets/files/research/experience-study-calculations.pdf) (sections 4.3 and 17.6.4). Its Individual Life Experience Committee (ILEC) uses it in the [2009–13 data description](https://www.soa.org/globalassets/assets/files/research/exp-study/2009-13-indiv-life-ins-mort-exp-data-description.pdf) (section 4.1, "Balducci Method").

```@setup rates
include(pkgdir(ExperienceAnalysis, "docs", "figures.jl"))
```

### One life near the study end

For life E in the SOA's section 4.3.1, the package counts 63 days in the year of death. The SOA counts 365 days to the next birthday on October 30, 2014. Earlier rows agree.

Life E turned 65 on October 30, 2009 and died on December 27, 2013, four days before study end. Using the 65th birthday as the issue date makes each policy year a year of age.

```@example rates
study = Study(
    Anniversary(Year(1)),
    AnnualProbability();
    study_start = Date(2010, 1, 1),
    study_end = Date(2013, 12, 31),
)
birthday = Date(2009, 10, 30)
death = Date(2013, 12, 27)
life_e = exposure(study, birthday, death; event = true)

@assert Dates.value(last(life_e).until - last(life_e).from) == 63 # hide
select(DataFrame(life_e), :from, :until, :exposure, :actual)
```

```@example rates
timeline_figure(life_e; birthday=Date(2009, 10, 30), study_start=Date(2010), # hide
                study_end=Date(2013, 12, 31), death=Date(2013, 12, 27), # hide
                soa_until=Date(2014, 10, 30)) # hide
```

### Which rule gives the right A/E?

`AnnualProbability()` is exact under a constant force. The SOA and ILEC rule is exact under Balducci, where the force falls during the year. Adult mortality generally rises, so neither assumption fits exactly.

For identical lives with `q = 0.3`, we divide average actual deaths by average expected deaths under each rule. The four survival functions describe different patterns of deaths within the year.

```@example rates
# Survival to time t, a fraction of the policy year, for an annual rate q
constant(q, t) = (1 - q)^t
balducci(q, t) = (1 - q) / (1 - (1 - t) * q)
uniform(q, t) = 1 - t * q
clustered(q, t) = 1 - q * t^(1 / 4)  # over half the deaths in the first month
nothing # hide
```

In `one_observation`, `actual` is the average number of deaths per life, or the probability of dying by `b` given survival to `a`. Only survivors contribute a second row when we split the year at its midpoint.

```@example rates
function one_observation(survival, q, a, b)
    actual = 1 - survival(q, b) / survival(q, a)

    # This package stops the exposure at b.
    package = 1 - (1 - q)^(b - a)

    # The SOA and ILEC rule exposes a death to the next anniversary.
    years = (b - a) * (1 - actual) + (1 - a) * actual
    soa = q * years

    return [actual, package, soa]
end
nothing # hide
```

```@example rates
ae(x) = (x[1] / x[2], x[1] / x[3]) # hide
cases(S, q) = (cut_by_study_start=ae(one_observation(S, q, 0.5, 1)), # hide
               cut_by_study_end=ae(one_observation(S, q, 0, 0.5)), # hide
               split_at_midyear=ae(one_observation(S, q, 0, 0.5) + S(q, 0.5) * one_observation(S, q, 0.5, 1))) # hide
timing = (; constant, balducci, uniform, clustered) # hide
results = map(S -> cases(S, 0.3), timing) # hide
@assert all(k -> all(x -> abs(x - 1) < 0.0051, Iterators.flatten(cases(timing[k], 0.01))), (:constant, :balducci, :uniform)) # hide
@assert map(r -> map(p -> round.(p; digits=3), Tuple(r)), results) == (constant=((1.0, 1.089), (1.0, 0.936), (1.0, 1.0)), balducci=((0.918, 1.0), (1.08, 1.0), (1.007, 1.0)), uniform=((1.08, 1.176), (0.918, 0.87), (0.993, 1.0)), clustered=((0.391, 0.426), (1.544, 1.343), (1.051, 1.0))) # hide
@assert round.(cases(timing.clustered, 0.01).cut_by_study_start; digits=2) == (0.32, 0.32) # hide
ae_figure(results) # hide
```

An A/E of 1 means average actual and expected deaths agree. Each pair shows `AnnualProbability()` (circle) first, then the SOA and ILEC rule (diamond). A midyear study start leaves the second half of the policy year. A midyear study end leaves the first half. The split includes both.

| Timing of deaths within the year | Cut by study start | Cut by study end | Split into two rows |
|:---|:---|:---|:---|
| Constant force | 1.000 / 1.089 | 1.000 / 0.936 | 1.000 / 1.000 |
| Falling force (Balducci) | 0.918 / 1.000 | 1.080 / 1.000 | 1.007 / 1.000 |
| Rising force (uniform deaths) | 1.080 / 1.176 | 0.918 / 0.870 | 0.993 / 1.000 |
| Clustered after the anniversary | 0.391 / 0.426 | 1.544 / 1.343 | 1.051 / 1.000 |

With `Anniversary(Year(1))` alone, both rules agree for a complete policy year regardless of timing. If `Calendar(Year(1))` splits it at January 1, the SOA and ILEC rule still gives the correct full-year total. Of the four cases shown, `AnnualProbability()` does so only under a constant force. Neither rule is exact for a half year under uniform deaths.

At `q = 0.01`, both rules give A/E within about 0.5% of 1 for the first three patterns. When deaths cluster after the anniversary, a midyear study start gives about 0.32 under both rules at `q = 0.01`. For events such as lapses at the end of a level premium term, use `EventIntensity()` with shorter periods such as `Anniversary(Month(1))` and a rate for each.

### Very few lives

With few lives, especially at the oldest ages, the timing of one death can change the fitted annual probability considerably. The SOA's section 6.2 discusses this sensitivity under a constant force.

For one life dying late in the year, `Anniversary(Year(1))` gives `q = 1` under both rules. Split at January 1 into two equal halves and the SOA and ILEC estimate remains `q = 1`, one death per year of exposure. Under a constant force, surviving the first half and dying in the second is most likely at `q = 0.75`.

```@example rates
one_life = DataFrame(
    issue_date = [Date(2023, 7, 2)],
    end_date = [Date(2024, 6, 30)],
    event = [true],
)

function most_likely_q(schedule)
    life_rows = exposure_table(Study(schedule, AnnualProbability()), one_life)
    return argmax(q -> study_loglikelihood(q, life_rows), 0:0.001:1)
end

anniversaries = Anniversary(Year(1))
with_january = Split(anniversaries, Calendar(Year(1)))

split_rows = exposure_table(Study(with_january, AnnualProbability()), one_life) # hide
@assert getproperty.(split_rows, :exposure) == [0.5, 0.5] # hide
@assert most_likely_q(with_january) == 0.75 && most_likely_q(anniversaries) == 1 # hide
late_rows = exposure_table(Study(anniversaries, AnnualProbability(); study_start=Date(2024)), one_life) # hide
@assert getproperty.(late_rows, :exposure) == [0.5] && argmax(q -> study_loglikelihood(q, late_rows), 0:0.001:1) == 1 # hide
DataFrame(
    schedule = ["Split at January 1", "Anniversaries only"],
    most_likely_q = [most_likely_q(with_january), most_likely_q(anniversaries)],
)
```

If observation begins January 1, 2024, only the second half counts. The package estimate stays between 0 and 1 and here gives `q = 1`. The SOA and ILEC rule gives `q = 2`, one death divided by half a year.

For entry at age x + a and death before x + 1, Broffitt (1984, pages 104–105) gives the unbounded estimate 1/(1 - a). He writes that this "must surely stem from the unreasonableness of the Balducci assumption". Gerber (1997, section 11.2) identifies the same problem with sparse data.

### Why a constant force

Under a constant force, intervals of equal length have the same probability of death wherever they fall in the policy year. For `AnnualProbability()`, [`study_loglikelihood`](@ref) uses the exact log likelihood from Richards and Macdonald (2025), Appendix B, `t(1 - d) log(1 - q) + d log(1 - (1 - q)^t)`. Here `t` is exposure in years and `d` indicates death. See [Points to check](#Points-to-check) if lapses compete with deaths.

Macdonald and Richards (2025), section 2.6.1, call a constant hazard "mathematically the simplest" of the usual assumptions, "fully consistent with the Poisson model, and also consistent with modelling individual lifetimes".

Broffitt (1984), in the SOA's *Transactions*, considers a life observed from age x + a to at most x + b. When only the occurrence of death is known, his constant force likelihood (section 3, equation 3.2) uses the probability of death between x + a and x + b. Exposure ends at x + b even when b is less than 1, as in this package. When b = 1, both rules expose a death to x + 1 (after equation 3.4).

The SOA's Experience Study Calculations also gives a fractional rate method (section 6) that exposes a death "to the end of the fractional period, not to the end of the year", as the package does. Section 17.6.3 says that with constant rates, "the days exposed start no earlier than the start date of the study and end no later than the end date of the study."

#### Limits of the Balducci assumption

Gerber (1997), section 11.2, derives the classical estimator from the Balducci assumption. Each death gets exposure through the end of the year of age. Gerber writes that the estimator "does not work satisfactorily with sparse data" because "the numerator may exceed the denominator, giving an obviously useless estimate". He adds that "its statistical properties are hard to evaluate".

In section 2.6 he writes, "More embarrassing is the fact that under the Balducci assumption the force of mortality decreases between consecutive integers." The SOA contrasts this decline with the usual rise in actual rates (section 4.2).

Broffitt (1984) finds that Balducci "leads to some unreasonable results" (page 85). His simulations showed no clear winner between the actuarial estimator and the constant force estimator using death times. He preferred the latter because it "is a maximum likelihood estimator, is based on assumption C, and is easy to compute" (page 142). Richards and Macdonald (2025), Appendix B, say the Balducci assumption "is based on flawed reasoning" (citing Hoem, 1984) and "should never be used in real work".

### Why not uniform deaths

Use `IntervalProbability()` for a uniform distribution of deaths (UDD), common in life contingencies. [Choose how deaths fall within a year](within_year.md) also covers Balducci and constant force. Broffitt (1984, page 85) says UDD and a constant force "seem generally acceptable". He derives estimators under both.

**Position in the year.** Under a constant force, survival over t years is (1 - q)^t wherever the period falls. Under UDD, survival from x + a to x + b is (1 - bq)/(1 - aq) (Broffitt, Table 1). UDD distributes one annual rate over the year. A constant force per row allows a rate change at any boundary, including a January 1 improvement.

**Timing of death.** With q = 1 - e^(-m), survivors contribute the same term to the `AnnualProbability()` and `EventIntensity()` likelihoods. For `EventIntensity()` with one constant intensity, the maximum likelihood estimate of m is events divided by time at risk (Gerber, section 11.4; Broffitt, equation 2.6). Under UDD the force at time s is q/(1 - sq). The estimate has no closed form and "must be solved by iteration" (Broffitt, equation 2.8).

**Size of the difference.** Under uniform deaths, `AnnualProbability()` gives half-year A/E within 0.5% of 1 at q = 0.01 and 1.080 or 0.918 at q = 0.3. The UDD force increases by a factor of 1/(1 - q), only 1% at q = 0.01. In the 2017 CSO super preferred nonsmoker male table, q rises by 3% to 15% between successive ages from 40 to 85. UDD alone cannot account for that increase.

If none of these assumptions fits, use shorter periods with a separate rate for each. Broffitt (page 89) fits a constant force to each part of a year at older ages.

In the discussion of Broffitt's paper, Boom (page 139) compares UDD ("A") with constant force ("C"). He writes, "A has the advantage that it is the standard basis for approximations in the recommended Part 4 life contingencies text; however, other considerations could make a stronger case for C."

## References

- Broffitt, J. D. (1984). [Maximum likelihood alternatives to actuarial estimators of mortality rates](https://web.archive.org/web/20101009015750/http://www.soa.org/library/research/transactions-of-society-of-actuaries/1984/january/tsa84v367.pdf). *Transactions of the Society of Actuaries* 36, 77–142, with discussion.
- Gerber, H. U. (1997). [Life Insurance Mathematics](https://doi.org/10.1007/978-3-662-03460-6), 3rd edition. Springer.
- Hoem, J. M. (1984). [A flaw in actuarial exposed-to-risk theory](https://doi.org/10.1080/03461238.1984.10413766). *Scandinavian Actuarial Journal* 1984(3), 187–194.
- Macdonald, A. S. and Richards, S. J. (2025). [On contemporary mortality models for actuarial use II: principles](https://doi.org/10.1017/S1357321725000133). *British Actuarial Journal* 30, e19.
- Richards, S. J. and Macdonald, A. S. (2025). [On contemporary mortality models for actuarial use I: practice](https://doi.org/10.1017/S1357321725000121). *British Actuarial Journal* 30, e18.
