using Dates, ExperienceAnalysis, Random, Turing

# 100 lives, four deaths halfway through a leap year, unequal group sizes.
census = [(issue_date=Date(2024), end_date=i <= 4 ? Date(2024, 7, 1) : Date(2024, 12, 31),
           event=i <= 4, group=i % 4 == 0 ? 2 : 1) for i in 1:100]
basis = ExperienceAnalysis.Anniversary(Year(1))
at_risk = exposure_table(Study(basis, EventIntensity()), census)
binary = exposure_table(Study(basis, AnnualProbability(); study_end=Date(2024, 9, 30)), census)

@model function common_intensity(rows)
    m ~ Gamma(2, 1/50)  # Turing uses shape and scale
    Turing.@addlogprob! (; loglikelihood=study_loglikelihood(m, rows))
end

# Non-centered partial pooling of annual probabilities on the log-odds scale.
@model function pooled_probability(rows, n_groups)
    center ~ Normal(-3, 1)
    spread ~ Exponential(0.5)
    z ~ filldist(Normal(), n_groups)
    annual_q = @. inv(1 + exp(-(center + spread * z)))
    ll = study_loglikelihood(rows) do row
        annual_q[row.group]
    end
    Turing.@addlogprob! (; loglikelihood=ll)
    return annual_q
end

if abspath(PROGRAM_FILE) == @__FILE__
    exact = only(gamma_posterior(at_risk; shape=2, rate=50))
    draws = sample(Xoshiro(81), common_intensity(experience_totals(at_risk)), NUTS(500, 0.8), 2000)
    println((exact_mean=exact.mean, sampled_mean=mean(draws[:m])))
    pooled = sample(Xoshiro(82), pooled_probability(binary, 2), NUTS(1000, 0.95), 2000)
    display(pooled)
end
