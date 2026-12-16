using Dates, ExperienceAnalysis, Random, Turing

# A policy model indexed from issue. Mortality is Gompertz in attained age with
# a select multiplier in policy years 1-2. Lapse depends on policy year (1, 2
# and 3+). Both are annual intensities. The census below is simulated from
# `truth` so the fit can be compared with known values.
const truth = (a=log(0.004), b=0.09, s=log(0.6), l=log.([0.10, 0.07, 0.04]))

log_mortality(p, age, policy_year) = p.a + p.b * (age - 50) + p.s * (policy_year <= 2)
mortality(p, age, policy_year) = exp(log_mortality(p, age, policy_year))
lapse(p, policy_year) = exp(p.l[min(policy_year, 3)])

# (e^z - 1) / z. The series near zero keeps it and its derivative finite when
# the age slope is zero.
exprel(z) = abs(z) < 1e-5 ? 1 + z / 2 + z^2 / 6 + z^3 / 24 : expm1(z) / z

# Mortality rises with age during a policy year. This is its average over the
# t years after `age`, so the integrated mortality is this average times t.
average_mortality(p, age, policy_year, t) = mortality(p, age, policy_year) * exprel(p.b * t)

# Exit time within one policy year, in years from the anniversary, and its
# cause. Returns `nothing` if the life survives the year. Mortality increases
# continuously with age within the year.
function exit_within_year(rng, p, issue_age, policy_year)
    age = issue_age + policy_year - 1
    λ = lapse(p, policy_year)
    H(t) = (average_mortality(p, age, policy_year, t) + λ) * t
    e = randexp(rng)
    e >= H(1.0) && return nothing, nothing
    lo, hi = 0.0, 1.0
    for _ in 1:60                       # bisection on the cumulative hazard
        mid = (lo + hi) / 2
        H(mid) < e ? (lo = mid) : (hi = mid)
    end
    t = (lo + hi) / 2
    μ = mortality(p, age + t, policy_year)
    return t, rand(rng) < μ / (μ + λ) ? :death : :lapse
end

# Follow each policy from issue to exit. Keep what an insurer holds on
# December 31, 2024: policies in force on January 1, 2020, plus later issues.
# Earlier exits are absent from the extract. Returns columns, as a DataFrame
# or CSV file would.
function simulate_census(rng, n; p=truth, first_day=Date(2020), extract=Date(2024, 12, 31))
    census = (policy_id=Int[], issue_date=Date[], issue_age=Int[],
              end_date=Union{Missing,Date}[], status=Symbol[])
    for id in 1:n
        issue = Date(2000) + Day(rand(rng, 0:Dates.value(Date(2024, 6, 30) - Date(2000))))
        issue_age = rand(rng, 30:65)
        stop, status = missing, :active
        policy_year = 1
        while issue + Year(policy_year - 1) <= extract
            t, cause = exit_within_year(rng, p, issue_age, policy_year)
            if t !== nothing
                anniversary = issue + Year(policy_year - 1)
                days = Dates.value(issue + Year(policy_year) - anniversary)
                day = anniversary + Day(floor(Int, t * days))
                day <= extract && ((stop, status) = (day, cause))
                break
            end
            policy_year += 1
        end
        ismissing(stop) || stop >= first_day || continue
        foreach(push!, census, (id, issue, issue_age, stop, status))
    end
    return census
end

census = simulate_census(Xoshiro(2026), 40_000)

# Attained age at the start of an exposure row, counted in policy years.
entry_age(r) = r.issue_age + yearfrac(r.issue_date, r.from, ActualActualPolicy(r.issue_date))
with_age(rows) = [merge(r, (age=entry_age(r),)) for r in rows]

# Mortality changes during a row, so no single rate per row describes it. Each
# row subtracts the integrated mortality over its time at risk. A death adds
# the log mortality at the moment of death, taken as the end of its last day.
function mortality_loglikelihood(p, deaths)
    return sum(deaths) do r
        # Every row subtracts the mortality integrated over its time at risk.
        average = average_mortality(p, r.age, r.policy_year, r.exposure)
        integrated = average * r.exposure

        # A death adds the log mortality at the end of the row.
        at_end = log_mortality(p, r.age + r.exposure, r.policy_year)
        r.actual * at_end - integrated
    end
end

@model function policy_model(deaths, lapses)
    # Log mortality intensity at age 50, after the select period
    a ~ Normal(log(0.005), 1)

    # Gompertz slope per year of age
    b ~ Normal(0.08, 0.03)

    # Log select multiplier, policy years 1 and 2
    s ~ Normal(0, 0.5)

    # Log lapse intensity, policy years 1, 2 and 3+
    l ~ filldist(Normal(log(0.05), 1), 3)

    p = (; a, b, s, l)
    lapse_rate(r) = lapse(p, r.policy_year)

    ll_deaths = mortality_loglikelihood(p, deaths)
    ll_lapses = study_loglikelihood(lapse_rate, lapses)
    Turing.@addlogprob! (; loglikelihood = ll_deaths + ll_lapses)

    return p
end

# A new policy from issue: the share in force at the start of each policy
# year, then deaths and lapses during it. Deaths integrate mortality times the
# share still in force, with a three-point Gauss–Legendre rule. Lapses are the
# other exits.
function projection(p, issue_age; years=10)
    inforce = 1.0
    return map(1:years) do k
        age, λ = issue_age + k - 1, lapse(p, k)
        alive(t) = exp(-(average_mortality(p, age, k, t) + λ) * t)
        deaths(t) = alive(t) * mortality(p, age + t, k)
        h = sqrt(3 / 5) / 2
        death = inforce * (5 * deaths(1/2 - h) + 8 * deaths(1/2) + 5 * deaths(1/2 + h)) / 18
        survive = inforce * alive(1)
        row = (policy_year=k, inforce=inforce, death=death, lapse=inforce - survive - death)
        inforce = survive
        row
    end
end

# Posterior mean and central 90% interval.
summarize(xs) = (mean=mean(xs), lower=quantile(xs, 0.05), upper=quantile(xs, 0.95))

# Bands for checking the fit against cells.
function duration(r)
    r.policy_year <= 2 && return "Policy years 1–2"
    r.policy_year <= 5 && return "Policy years 3–5"
    r.policy_year <= 10 && return "Policy years 6–10"
    return "Policy years 11+"
end

middle_age(r) = r.age + r.exposure / 2

function age_band(r)
    middle_age(r) < 45 && return "Attained age under 45"
    middle_age(r) < 55 && return "Attained age 45–54"
    middle_age(r) < 65 && return "Attained age 55–64"
    return "Attained age 65+"
end

# For one band: actual deaths, posterior mean of expected deaths, and a 90%
# range of replicated counts, which adds Poisson variation to the uncertainty
# in the parameters.
function predictive_check(rng, band, label, deaths, draws)
    rows = filter(r -> band(r) == label, deaths)

    # Expected deaths in the band, for each posterior draw
    expected = map(draws) do p
        sum(rows) do r
            average_mortality(p, r.age, r.policy_year, r.exposure) * r.exposure
        end
    end

    replicated = [rand(rng, Poisson(e)) for e in expected]
    lower, upper = quantile(replicated, [0.05, 0.95])
    return (;
        label,
        actual = sum(r.actual for r in rows),
        expected = mean(expected),
        lower = floor(Int, lower),
        upper = ceil(Int, upper),
    )
end

if abspath(PROGRAM_FILE) == @__FILE__
    study = Study(Anniversary(Year(1)), EventIntensity();
                  study_start=Date(2020), study_end=Date(2024, 12, 31))
    deaths = with_age(exposure_table(study, census; event=r -> r.status == :death))
    lapses = with_age(exposure_table(study, census; event=r -> r.status == :lapse))
    model = policy_model(deaths, lapses)
    chains = sample(Xoshiro(2027), model, NUTS(1000, 0.8), MCMCThreads(), 1000, 4;
                    initial_params=fill(InitFromPrior(), 4))
    display(Turing.summarystats(chains))
    draws = vec(Turing.returned(model, chains))
    for name in (:a, :b, :s)
        println((parameter=name, truth=getproperty(truth, name),
                 summarize(getproperty.(draws, name))...))
    end
    projections = [projection(p, 45) for p in draws]
    println((in_force_after_10=summarize([last(x).inforce - last(x).death - last(x).lapse for x in projections]),
             death_within_10=summarize([sum(r.death for r in x) for x in projections])))
end
