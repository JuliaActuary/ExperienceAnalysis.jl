using Documenter, DocumenterCodeBlocks, ExperienceAnalysis

makedocs(;
    modules=[ExperienceAnalysis],
    plugins=[CodeBlocks()],
    format=Documenter.HTML(; canonical="https://docs.juliaactuary.org/ExperienceAnalysis/stable/",
                           collapselevel=1, assets=["assets/tables.css"]),
    pages=[
        "Overview" => "index.md",
        "Tutorials" => [
            "Basic mortality study" => "basic.md",
            "Bayesian mortality study" => "bayesian.md",
            "Choose how deaths fall within a year" => "within_year.md",
            "Partial pooling with Turing" => "turing.md",
            "Model each policy from issue" => "inception.md",
        ],
        "Exposure conventions" => "intervals.md",
        "Statistical assumptions" => "statistics.md",
        "Migrating from 2.x" => "migration.md",
        "API Reference" => "api.md",
        "Design and internals" => "design.md",
    ],
    repo=Documenter.Remotes.GitHub("JuliaActuary", "ExperienceAnalysis.jl"),
    sitename="ExperienceAnalysis.jl",
    authors="Alec Loudenback"
)

deploydocs(;
    repo="github.com/JuliaActuary/ExperienceAnalysis.jl",
    push_preview=true
)
