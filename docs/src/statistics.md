# Statistical assumptions

## Expected events

The model sets two things for each row: how much exposure counts, and how your rate becomes an expected number of events.

### Exposure of a row

If the target event, such as a death, happens in the row, the model decides where exposure stops:

- `AnnualProbability()` and `IntervalProbability()` count to the end of the interval. See [Events in a partial policy year](#Events-in-a-partial-policy-year).
- `EventIntensity()` counts through the day of the event.

Any other exit, such as a lapse, stops exposure on its recorded day. No model counts exposure after the study end.

### From a rate to expected events

You supply a rate in the `expected` argument of `exposure_table`. The `expected` column in the result is the expected number of events. Let `t` be the `exposure` of the row in years:

| Model | Rate you supply | Expected events in the row |
|:---|:---|:---|
| `AnnualProbability()` | `q`, the probability for a full year | `1 - (1 - q)^t` |
| `IntervalProbability()` | `p`, the probability for this row | `p` |
| `EventIntensity()` | `m`, the intensity per year | `m * t` |

### One death under each model

The insured dies on March 31 and the study ends on June 30. Each model gets the same assumption, a constant intensity of 0.04 per year, in the form it needs:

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

The probability models count all 181 days to the study end, although the insured died in March. The intensity model counts 90 days.

### Points to check

- **Constant force.** `AnnualProbability()` uses a constant force within each row. For uniform deaths or another assumption, calculate `p` for each row and use `IntervalProbability()`. See [Choose how deaths fall within a year](within_year.md).
- **Rates that change.** With `AnnualProbability()` and `EventIntensity()`, start a new row wherever the rate changes.
- **Observed rate.** The `rate` in a summary is `actual` divided by `exposure`. With partial intervals it need not equal a fitted annual probability.
- **Lapses.** A probability model counts the rest of the interval after a death, but the policy might have lapsed in that time. Its expected deaths and likelihood are then approximate. If you have exit dates, use `EventIntensity()`. If lapse and mortality depend on the same risk factors, include them in the model.

## Confidence intervals

For an unweighted count study, `confidence = 0.95` uses equal-tailed [Garwood limits](https://www.math.mcmaster.ca/peter/s743/poissonalpha.html) on a Poisson mean. The count bounds are divided by exposure and expected events to obtain rate and A/E bounds. Zero events give a lower limit of zero and a positive upper limit. This treats denominators as fixed and omits uncertainty in the expected basis. Check the Poisson assumption, particularly for frequent events or correlated lives. Amount-weighted studies cannot use count intervals.

## Credibility

Credibility `Z` is the weight on the observed rate. The adjusted rate is `Z * observed_rate + (1 - Z) * expected_rate`. The expected rate is total expected divided by exposure. Without expected events, `adjusted_rate` is `missing`.

- `LimitedFluctuation()` uses the square root of observed count divided by the full-credibility threshold, capped at one. A two-sided 90% normal level and 5% relative tolerance imply a threshold of about 1,082 events. Use this approximation only for unweighted Poisson counts. See the SOA's [Credibility Methods Applied to Life, Health, and Pensions](https://www.soa.org/globalassets/assets/files/resources/tables-calcs-tools/credibility-methods-life-health-pensions.pdf).
- `BuhlmannStraub(k)` uses `Z = w / (w + k)` with exposure `w`. Supply the ratio of expected process variance to variance of hypothetical means in the same units as exposure. Estimate it separately for the relevant population and weighting convention. See the [actuar credibility models](https://mirror.uned.ac.cr/cran/web/packages/actuar/refman/actuar.html).

```@example rates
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

Here the observed rate is 0.03 and the baseline rate is 0.05. At 50% credibility the adjusted rate is 0.04. For a different approach to blending data with prior information, see the [Bayesian tutorial](bayesian.md).

## Confidence or credible intervals?

The Poisson confidence interval above describes a procedure with a specified long-run coverage under repeated samples. A Bayesian credible interval assigns posterior probability to a range of parameter values conditional on the data, prior and model. For uncertainty about a future count, simulate new outcomes as in the [Turing tutorial](turing.md).

## Events in a partial policy year

`AnnualProbability()` and `IntervalProbability()` end a target event's exposure at the end of its row and never later than the study end. Industry studies use a different rule. The Society of Actuaries (SOA) describes it in [Experience Study Calculations](https://www.soa.org/globalassets/assets/files/research/experience-study-calculations.pdf) (sections 4.3 and 17.6.4). The SOA's Individual Life Experience Committee (ILEC) uses it in the [2009–13 data description](https://www.soa.org/globalassets/assets/files/research/exp-study/2009-13-indiv-life-ins-mort-exp-data-description.pdf) (section 4.1, "Balducci Method"). The rule continues a death's exposure to the next policy anniversary, even past December 31 or the study end. Expected deaths are then `q * exposure`. Under the Balducci assumption, the force of mortality falls during the year.

Exposure differs only for an event in a row that ends before the next anniversary. Expected events differ on every row shorter than a year, because the SOA and ILEC rule multiplies `q` by the exposure.

```@setup rates
include(pkgdir(ExperienceAnalysis, "docs", "figures.jl"))
```

### One life near the study end

The SOA's section 4.3.1 follows life E, who turned 65 on October 30, 2009 and died on December 27, 2013, four days before the study ended. The code uses the 65th birthday as the issue date, so each policy year is a year of age.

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

The rows before the death year match the SOA's table. In the death year, this package stops at the study end and counts 63 days. The SOA counts 365 days, to the next birthday on October 30, 2014.

### Which rule gives the right A/E?

It depends on when deaths happen within the policy year. In this section, this package's rule means `AnnualProbability()`. This package's rule is exact when the force of mortality is constant within the year. The SOA and ILEC rule is exact under the Balducci assumption, a force that falls during the year. Adult mortality usually rises during the year, so neither assumption is exactly true.

The code below divides average actual deaths by average expected deaths for many identical lives with an annual rate `q = 0.3`, under four assumptions about the timing of deaths. It looks at three ways a study can cut a policy year:

- **Cut by study start.** The study starts halfway through the policy year, so the life is observed only in the second half.
- **Cut by study end.** The study ends halfway through the policy year, so the life is observed only in the first half.
- **Split into two rows.** The whole policy year is in the study, split at its midpoint, as `Calendar(Year(1))` splits a policy year at January 1.

```@example rates
# Survival to time t, a fraction of the policy year, for an annual rate q
constant(q, t) = (1 - q)^t
balducci(q, t) = (1 - q) / (1 - (1 - t) * q)
uniform(q, t) = 1 - t * q
clustered(q, t) = 1 - q * t^(1 / 4)  # over half the deaths in the first month
nothing # hide
```

For one life alive at time `a` and observed until time `b`, calculate the actual deaths and the expected deaths under each rule:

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

Read the chart one row at a time. A marker on the line at 1 means the rule gives the right expected deaths.

- **Constant force:** the circles are on the line. This package's rule is exact.
- **Falling force:** the diamonds are on the line. The SOA and ILEC rule is exact.
- **Rising force:** neither rule is exact for a partial year.
- **Split into two rows:** the diamonds are always on the line. When a whole policy year is in the study, the SOA and ILEC rule gives it the right expected deaths whatever the timing.

The same values, as this package / SOA and ILEC:

| Timing of deaths within the year | Cut by study start | Cut by study end | Split into two rows |
|:---|:---|:---|:---|
| Constant force | 1.000 / 1.089 | 1.000 / 0.936 | 1.000 / 1.000 |
| Falling force (Balducci) | 0.918 / 1.000 | 1.080 / 1.000 | 1.007 / 1.000 |
| Rising force (uniform deaths) | 1.080 / 1.176 | 0.918 / 0.870 | 0.993 / 1.000 |
| Clustered after the anniversary | 0.391 / 0.426 | 1.544 / 1.343 | 1.051 / 1.000 |

- **Low rates.** At `q = 0.01`, the first three timings give A/E within about 0.5% of 1 under both rules. For mortality the choice of rule matters little.
- **Policy-year A/E.** Split only at anniversaries with `Anniversary(Year(1))`. A whole policy year inside the study then has the same expected events under both rules, whatever the timing.
- **Calendar splits.** `Calendar(Year(1))` cuts every policy year at January 1. The SOA and ILEC rule still gives the whole policy year the right expected events. This package's rule does so only when the force is constant.
- **Clustered events.** Lapses at the end of a level premium term are an example. Neither rule is reliable for a partial year, at any rate: with `q = 0.01` the A/E is about 0.32 in a year cut by the study start under both rules. Use `EventIntensity()` with a finer schedule, such as `Anniversary(Month(1))`, and a rate for each part of the year.

### Very few lives

A constant force has one weak point, which the SOA's section 6.2 points out. Take one life whose policy year is split at January 1 and who dies near the end of that year. Find the rate that makes the outcome most likely:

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

Both split rows have half a year of exposure. The SOA and ILEC rule divides one death by one year of exposure and gives `q = 1`. This package fits one constant force to both rows: surviving the first half and dying in the second is most likely at `q = 0.75`. With `Anniversary(Year(1))` rows only, both rules give `q = 1`. With few lives, the timing of one death can change the estimate a lot. This matters most at the oldest ages.

If the study started on January 1, 2024, only the second row would be in it. The SOA and ILEC rule would then divide one death by half a year of exposure and give `q = 2`. Broffitt (1984, pages 104–105) gives this example: one life that enters at age x + a and dies before x + 1 gets the estimate 1/(1 - a), which has no upper limit. He writes that this "must surely stem from the unreasonableness of the Balducci assumption". Gerber (1997, section 11.2) also names it as a weakness when there are few data. This package's estimate is always between 0 and 1. Here it is `q = 1`.

### Why a constant force

This package keeps its rule because it gives an exact likelihood for each row under a constant force. [`study_loglikelihood`](@ref) and the Bayesian tutorials rely on it. The actuarial literature supports this choice:

- Broffitt (1984), in the SOA's *Transactions*, derives maximum likelihood estimators for a life observed from age x + a to at most x + b. Here b is less than 1 when the study ends before the life reaches x + 1. When the data record who died but not when, his constant force likelihood (section 3, equation 3.2) gives a death the probability of dying between x + a and x + b. So a death is exposed to the end of its observation period, as in this package. When b = 1, a death is exposed to x + 1, as in the SOA and ILEC rule (he notes this after equation 3.4). He writes that the Balducci assumption "leads to some unreasonable results" (page 85). His simulations did not find a clear winner between the actuarial estimator and a constant force estimator that uses the times of death, but he chose the latter because it "is a maximum likelihood estimator, is based on assumption C, and is easy to compute" (page 142).
- Richards and Macdonald (2025), Appendix B, list likelihoods for a one-year probability when a life is observed for part of a year. Their constant hazard form, `t(1 - d) log(1 - q) + d log(1 - (1 - q)^t)`, is the one this package uses. They say the Balducci assumption "is based on flawed reasoning" (citing Hoem, 1984) and "should never be used in real work".
- Macdonald and Richards (2025), section 2.6.1, call a constant hazard "mathematically the simplest" of the usual assumptions, "fully consistent with the Poisson model, and also consistent with modelling individual lifetimes".
- Gerber (1997), section 11.2, derives the classical estimator from the Balducci assumption. It exposes each death to the end of the year of age, as the SOA and ILEC rule does. He writes that this estimator "does not work satisfactorily with sparse data": "the numerator may exceed the denominator, giving an obviously useless estimate", and "its statistical properties are hard to evaluate". In section 2.6 he writes: "More embarrassing is the fact that under the Balducci assumption the force of mortality decreases between consecutive integers."
- The SOA's Experience Study Calculations notes that the Balducci assumption implies rates that fall during the year, while actual rates generally rise (section 4.2). Its fractional rate method (section 6) exposes a death "to the end of the fractional period, not to the end of the year", as this package does. Section 17.6.3 adds that with constant rates, "the days exposed start no earlier than the start date of the study and end no later than the end date of the study."

This package does not reproduce SOA or ILEC exposure for an event in a row that ends before the next anniversary.

### Why not uniform deaths

Life contingencies usually assume a uniform distribution of deaths (UDD) for fractional ages. Broffitt (1984, page 85) writes that UDD and a constant force "seem generally acceptable", and he derives estimators under both. With `IntervalProbability()` you can use either one, or Balducci: see [Choose how deaths fall within a year](within_year.md). `AnnualProbability()` uses a constant force for three reasons.

- **A row needs only its length.** Under a constant force, the probability of surviving t years is (1 - q)^t wherever those years fall in the year of age. Under UDD, the probability of surviving from x + a to x + b is (1 - bq)/(1 - aq), so it also depends on where the row starts (Broffitt, Table 1). A constant force is the only assumption with this property. It lets the rate change at any row boundary, for example an improvement factor that changes at January 1 in the middle of a policy year. UDD spreads one rate over one whole year, so it has no form for a rate that changes during the year.
- **One model for both observation types.** `EventIntensity()` has a constant rate in each row. Under a constant force, `AnnualProbability()` describes the same lives with q = 1 - e^(-m), and survivors add the same term to both likelihoods. For `EventIntensity()` rows, events divided by exposure is then the maximum likelihood estimate of m (Gerber, section 11.4; Broffitt, equation 2.6). Under UDD the force at time s in the year is q/(1 - sq). The estimate then has no closed form and "must be solved by iteration" (Broffitt, equation 2.8).
- **The difference is small for mortality.** If deaths really are uniform, this package's A/E for a partial year is within 0.5% of 1 at q = 0.01, and 1.080 or 0.918 at q = 0.3 (the table above). The force under UDD rises during the year by the factor 1/(1 - q), which is only 1% when q = 0.01. Rates rise much faster with age: in the 2017 CSO super preferred nonsmoker male table, q rises by 3% to 15% from one age to the next between ages 40 and 85. So UDD does not model the rise with age either.

When the force changes within a year in a way that none of these assumptions describes, use shorter rows with a rate for each. Broffitt (page 89) does the same for old ages, where a constant force over the whole year is unreasonable: he splits the year into parts and fits a constant force to each.

In the discussion of Broffitt's paper, Boom (page 139) weighs the two. Broffitt labels UDD "A" and a constant force "C". Boom writes: "A has the advantage that it is the standard basis for approximations in the recommended Part 4 life contingencies text; however, other considerations could make a stronger case for C."

References:

- Broffitt, J. D. (1984). [Maximum likelihood alternatives to actuarial estimators of mortality rates](https://web.archive.org/web/20101009015750/http://www.soa.org/library/research/transactions-of-society-of-actuaries/1984/january/tsa84v367.pdf). *Transactions of the Society of Actuaries* 36, 77–142, with discussion.
- Gerber, H. U. (1997). [Life Insurance Mathematics](https://doi.org/10.1007/978-3-662-03460-6), 3rd edition. Springer.
- Hoem, J. M. (1984). [A flaw in actuarial exposed-to-risk theory](https://doi.org/10.1080/03461238.1984.10413766). *Scandinavian Actuarial Journal* 1984(3), 187–194.
- Macdonald, A. S. and Richards, S. J. (2025). [On contemporary mortality models for actuarial use II: principles](https://doi.org/10.1017/S1357321725000133). *British Actuarial Journal* 30, e19.
- Richards, S. J. and Macdonald, A. S. (2025). [On contemporary mortality models for actuarial use I: practice](https://doi.org/10.1017/S1357321725000121). *British Actuarial Journal* 30, e18.
