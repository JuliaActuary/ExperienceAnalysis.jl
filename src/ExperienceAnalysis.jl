module ExperienceAnalysis

using Dates
import StatsFuns
import Tables

export exposure, exposure_table, exposure_fraction, experience_summary,
    LimitedFluctuation, BuhlmannStraub, credibility, transaction_summary

include("exposure.jl")
include("studies.jl")
include("credibility.jl")
include("summaries.jl")
include("transactions.jl")

end
