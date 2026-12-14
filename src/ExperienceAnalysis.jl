module ExperienceAnalysis

using Dates
import StatsFuns
import Tables

export Study, Anniversary, Calendar, Cutpoints, refine, policy_step, AnnualProbability, EventIntensity,
    exposure, exposure_table, exposure_fraction, experience_totals, experience_summary,
    LimitedFluctuation, BuhlmannStraub, credibility, transaction_summary,
    study_loglikelihood, gamma_posterior

include("exposure.jl")
include("studies.jl")
include("credibility.jl")
include("summaries.jl")
include("bayesian.jl")
include("transactions.jl")

end
