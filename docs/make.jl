using Documenter, ExperienceAnalysis

makedocs(;
    modules=[ExperienceAnalysis],
    format=Documenter.HTML(; canonical="https://docs.juliaactuary.org/ExperienceAnalysis/stable/"),
    pages=[
        "Overview" => "index.md",
        "Exposure conventions" => "intervals.md",
        "Migrating from 2.x" => "migration.md",
        "Statistical assumptions" => "statistics.md",
        "Bayesian studies" => "bayesian.md",
        "API Reference" => "api.md",
    ],
    repo=Documenter.Remotes.GitHub("JuliaActuary", "ExperienceAnalysis.jl"),
    sitename="ExperienceAnalysis.jl",
    authors="Alec Loudenback"
)

deploydocs(;
    repo="github.com/JuliaActuary/ExperienceAnalysis.jl",
    push_preview=true
)
