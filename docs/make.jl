using PovertyAndInequalityMeasures
using Documenter

makedocs(;
    modules = [PovertyAndInequalityMeasures],
    authors = "Graham Stark",
    repo = Remotes.GitHub("grahamstark", "PovertyAndInequalityMeasures.jl"),
    sitename = "PovertyAndInequalityMeasures.jl",
    format = Documenter.HTML(;
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical = "https://grahamstark.github.io/PovertyAndInequalityMeasures.jl",
        assets = String[],
    ),
    pages = [
        "Home" => "index.md",
    ],
)

deploydocs(;
    repo = "github.com/grahamstark/PovertyAndInequalityMeasures.jl",
    devbranch = "master",
)
