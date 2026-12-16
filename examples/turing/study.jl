using Dates, ExperienceAnalysis, Random, Turing

# The Bayesian tutorial has two deaths in each group of 75 and 25 lives.
census = map(1:100) do id
    died = id in (1, 2, 76, 77)
    return (
        group = id <= 75 ? 1 : 2,
        issue_date = Date(2024, 1, 1),
        end_date = died ? Date(2024, 7, 1) : Date(2024, 12, 31),
        event = died,
    )
end

# Time at risk through the end of the year
intensity_study = Study(Anniversary(Year(1)), EventIntensity())
at_risk = exposure_table(intensity_study, census; expected = 0.04)

# Whether each person died by September 30
binary_study = Study(Anniversary(Year(1)), AnnualProbability(); study_end = Date(2024, 9, 30))
binary = exposure_table(binary_study, census)

@model function common_intensity(rows)
    m ~ Gamma(2, 1/50)  # Turing uses shape and scale
    Turing.@addlogprob! (; loglikelihood = study_loglikelihood(m, rows))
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
    Turing.@addlogprob! (; loglikelihood = ll)
    return annual_q
end

# Each draw contains one annual probability per group.
function group_estimates(probabilities)
    return map(eachindex(first(probabilities))) do group
        draws = vec(getindex.(probabilities, group))
        lower, upper = quantile(draws, [0.025, 0.975])
        (; group, mean=mean(draws), lower, upper)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    totals = experience_totals(at_risk)
    exact = only(gamma_posterior(totals; shape=2, rate=50))
    draws = sample(Xoshiro(81), common_intensity(totals), NUTS(500, 0.9), MCMCSerial(), 2000, 4)
    println((exact_mean=exact.mean, sampled_mean=mean(draws[:m])))
    model = pooled_probability(binary, 2)
    chains = sample(Xoshiro(82), model, NUTS(1000, 0.99), MCMCSerial(), 2000, 4)
    display(Turing.summarystats(chains))
    display(group_estimates(Turing.returned(model, chains)))
end
