module ExperienceAnalysis

using Dates
using DayCounts: DayCounts, DayCount, yearfrac, Actual365Fixed, Actual360, ActualActualISDA,
    ActualActualICMA, Thirty360, ThirtyE360, ThirtyE360ISDA
import StatsFuns
import Tables

export Study, Anniversary, Calendar, Cutpoints, Split, policy_step,
    AnnualProbability, IntervalProbability, EventIntensity,
    exposure, exposure_table, experience_totals, experience_summary,
    LimitedFluctuation, BuhlmannStraub, credibility, transaction_summary,
    study_loglikelihood, gamma_posterior

# Day count conventions: DayCounts.jl's, re-exported so a study can name one
# without adding DayCounts.jl, and the policy-year convention defined here.
export DayCount, yearfrac, ActualActualPolicy, Actual365Fixed, Actual360, ActualActualISDA,
    ActualActualICMA, Thirty360, ThirtyE360, ThirtyE360ISDA

include("exposure.jl")
include("studies.jl")
include("credibility.jl")
include("summaries.jl")
include("bayesian.jl")
include("transactions.jl")

end
