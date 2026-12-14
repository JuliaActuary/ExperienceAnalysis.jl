using Dates, ExperienceAnalysis, Random, Turing

# A policy model indexed from issue. Mortality is Gompertz in attained age with
# a select multiplier in policy years 1-2. Lapse depends on policy year (1, 2
# and 3+). Both are annual intensities. The census below is simulated from
# `truth` so the fit can be compared with known values.
const truth = (a=log(0.004), b=0.09, s=log(0.6), l=log.([0.10, 0.07, 0.04]))

mortality(p, age, policy_year) = exp(p.a + p.b * (age - 50) + p.s * (policy_year <= 2))
lapse(p, policy_year) = exp(p.l[min(policy_year, 3)])

# Exit time within one policy year, in years from the anniversary, and its
# cause. Returns `nothing` if the life survives the year. Mortality increases
# continuously with age within the year.
function exit_within_year(rng, p, issue_age, policy_year)
    c = mortality(p, issue_age + policy_year - 1, policy_year)
    λ = lapse(p, policy_year)
    H(t) = c * expm1(p.b * t) / p.b + λ * t
    e = randexp(rng)
    e >= H(1.0) && return nothing, nothing
    lo, hi = 0.0, 1.0
    for _ in 1:60                       # bisection on the cumulative hazard
        mid = (lo + hi) / 2
        H(mid) < e ? (lo = mid) : (hi = mid)
    end
    t = (lo + hi) / 2
    μ = c * exp(p.b * t)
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

# Attained age at the middle of an exposure row, in policy years from issue.
function midpoint_age(r)
    middle = r.from + Day(Dates.value(r.until - r.from) ÷ 2)
    return r.issue_age + yearfrac(r.issue_date, middle, ActualActualPolicy(r.issue_date))
end
with_age(rows) = [merge(r, (age=midpoint_age(r),)) for r in rows]

@model function policy_model(deaths, lapses)
    a ~ Normal(log(0.005), 1)             # log mortality intensity at 50, ultimate
    b ~ Normal(0.08, 0.03)                # Gompertz slope per year of age
    s ~ Normal(0, 0.5)                    # log select multiplier, policy years 1-2
    l ~ filldist(Normal(log(0.05), 1), 3) # log lapse intensity, years 1, 2 and 3+
    p = (; a, b, s, l)
    ll = study_loglikelihood(r -> mortality(p, r.age, r.policy_year), deaths) +
         study_loglikelihood(r -> lapse(p, r.policy_year), lapses)
    Turing.@addlogprob! (; loglikelihood=ll)
    return p
end

# A new policy from issue: the share in force at the start of each policy
# year, then deaths and lapses during it. Hazards are constant within a year
# at the mid-year age, as in the likelihood.
function projection(p, issue_age; years=10)
    inforce = 1.0
    return map(1:years) do k
        μ, λ = mortality(p, issue_age + k - 0.5, k), lapse(p, k)
        exits = -expm1(-(μ + λ))
        row = (policy_year=k, inforce=inforce, death=inforce * exits * μ / (μ + λ),
               lapse=inforce * exits * λ / (μ + λ))
        inforce -= row.death + row.lapse
        row
    end
end

# Posterior mean and central 90% interval.
summarize(xs) = (mean=mean(xs), lower=quantile(xs, 0.05), upper=quantile(xs, 0.95))

# Bands for checking the fit against cells.
duration(r) = r.policy_year <= 2 ? "Policy years 1–2" : r.policy_year <= 5 ? "Policy years 3–5" :
              r.policy_year <= 10 ? "Policy years 6–10" : "Policy years 11+"
age_band(r) = r.age < 45 ? "Attained age under 45" : r.age < 55 ? "Attained age 45–54" :
              r.age < 65 ? "Attained age 55–64" : "Attained age 65+"

# For each band: actual deaths, posterior mean of expected deaths, and a 90%
# range of replicated counts, which adds Poisson variation to the uncertainty
# in the parameters.
function predictive_check(rng, band, labels, deaths, draws)
    map(labels) do label
        rows = filter(r -> band(r) == label, deaths)
        expected = [sum(r -> mortality(p, r.age, r.policy_year) * r.exposure, rows) for p in draws]
        replicated = [rand(rng, Poisson(e)) for e in expected]
        lower, upper = quantile(replicated, [0.05, 0.95])
        (; label, actual=sum(r.actual for r in rows), expected=mean(expected),
           range=(floor(Int, lower), ceil(Int, upper)))
    end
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
