using DataFrames

@testset "Split construction" begin
    a, b = Anniversary(Year(1)), Calendar(Year(1))
    c = Cutpoints([Date(2024, 7, 1)])
    @test Split(a, Split(b, c)).schedules === (a, b, c)
    @test Split(Split(a, b), Split(c)).schedules === (a, b, c)
    @test Split(a).schedules === (a,)
    @test repr(Split(a, b)) == "Split($(repr(a)), $(repr(b)))"
    @test repr(Split(c, Split(c))) == "Split($(repr(c)), $(repr(c)))"
    @test_throws MethodError Split()
    @test_throws MethodError Split((a, b))
    @test isconcretetype(typeof(Split(a, b, c)))
end

@testset "Split schedules" begin
    a, b = Anniversary(Year(1)), Calendar(Quarter(1))
    issue, stop = Date(2020, 2, 29), Date(2025, 4, 16)
    change = Date(2024, 3, 7)
    c = Cutpoints([change, Date(2024), change, issue, Date(2024, 2, 29)])
    intervals(s) = exposure(Study(s, EventIntensity()), issue, stop; event=true)
    rows = intervals(Split(a, b, c))
    @test rows == intervals(Split(a, Split(b, c))) == intervals(Split(c, b, a))
    @test intervals(Split(a, a)) == intervals(Split(a, Cutpoints(Date[]))) == intervals(a)
    @test getproperty.(rows, :from) == sort(union([r.from for r in intervals(a)],
        [r.from for r in intervals(b)], [r.from for r in intervals(c)]))
    @test all(i -> rows[i].until == rows[i+1].from, 1:length(rows)-1)
    @test last(rows).until == stop + Day(1)
    @test sum(r -> r.actual, rows) == 1
    @test only(filter(r -> r.from == change, rows)).policy_year == 5
    @test_throws ArgumentError exposure(Study(c, AnnualProbability()), issue, stop; event=true)

    census = [(policy_id=1, issue_date=issue, end_date=stop, event=true)]
    table(s) = exposure_table(Study(s, EventIntensity()), census; expected=0.04)
    detail = table(Split(a, b, c))
    @test [NamedTuple{keys(first(rows))}(r) for r in detail] == rows
    for s in (a, b, c)
        coarse = table(s)
        @test experience_totals(detail).exposure ≈ experience_totals(coarse).exposure
        @test experience_totals(detail).expected ≈ experience_totals(coarse).expected
        @test study_loglikelihood(0.04, detail) ≈ study_loglikelihood(0.04, coarse)
        @test only(gamma_posterior(detail; shape=2, rate=3)).mean ≈
              only(gamma_posterior(coarse; shape=2, rate=3)).mean
    end
    tx = [(policy_id=1, date=change, amount=200)]
    active = only(filter(r -> r.transactions > 0, transaction_summary(detail, tx; by=:from)))
    @test active.from == change && active.amount == 200
    binary = exposure_table(Study(a, AnnualProbability()), census)
    @test_throws ArgumentError transaction_summary(binary, tx)
end

@testset "Year fractions are independent of the schedule" begin
    issue, stop = Date(2023, 7, 1), Date(2024, 6, 30)
    s = Calendar(Year(1))
    policy = exposure(Study(s, EventIntensity()), issue, stop)
    calendar = exposure(Study(s, EventIntensity(); daycount=ActualActualISDA()), issue, stop)
    @test getproperty.(policy, :exposure) ≈ [184/366, 182/366]
    @test getproperty.(calendar, :exposure) ≈ [184/365, 182/366]
    @test yearfrac(issue, issue, ActualActualPolicy(issue)) == 0
    @test experience_totals(policy).exposure ≈ 1
end

@testset "Conditional survival composes over a fixed window" begin
    census = [(issue_date=Date(2024), end_date=Date(2024, 12, 31), event=false)]
    a = Anniversary(Year(1))
    halves = Split(a, Cutpoints([Date(2024, 7, 2)]))
    observe(s) = exposure_table(Study(s, AnnualProbability()), census; expected=0.19)
    full, split = observe(a), observe(halves)
    @test 1 - prod(r -> 1 - r.expected, split) ≈ only(full).expected
    @test sum(r -> r.expected, split) ≈ 0.20
    @test study_loglikelihood(0.19, full) ≈ study_loglikelihood(0.19, split)
    @test only(exposure(Study(halves, AnnualProbability()), Date(2024), Date(2024, 3); event=true)).exposure == 0.5
end

@testset "Splitting a row changes a binary observation, not an intensity" begin
    census = [(issue_date=Date(2024), end_date=Date(2024, 3, 1), event=true),
              (issue_date=Date(2024), end_date=Date(2024, 12, 31), event=false)]
    a = Anniversary(Year(1))
    halves = Split(a, Cutpoints([Date(2024, 7, 2)]))
    likelihood(s, model) = study_loglikelihood(0.19, exposure_table(Study(s, model), census))
    @test likelihood(halves, EventIntensity()) ≈ likelihood(a, EventIntensity())
    # The death is in the year (0.19) or in its first half (1 - sqrt(0.81) = 0.1).
    @test likelihood(a, AnnualProbability()) ≈ log(0.19) + log(0.81)
    @test likelihood(halves, AnnualProbability()) ≈ log(0.10) + log(0.81)
end

@testset "Pool observations before inference" begin
    study = Study(Anniversary(Year(1)), EventIntensity())
    census = [(issue_date=Date(2024), end_date=Date(2024, i, 1), face=100i, event=isodd(i)) for i in 1:3]
    rows = exposure_table(study, census; expected=0.1)
    a, b, c = [experience_totals([r]) for r in rows]
    pooled = a + b + c
    @test zero(a) + a == a + experience_totals(rows[1:0]) == a
    @test isempty(experience_summary(zero(a)))
    @test study_loglikelihood(0.1, zero(a)) == 0
    @test pooled.exposure ≈ (a + (c + b)).exposure
    @test pooled.expected ≈ (a + (c + b)).expected
    @test pooled.events == (c + b + a).events == 2
    @test study_loglikelihood(0.1, pooled) ≈ study_loglikelihood(0.1, rows)
    options = (confidence=0.95, credibility=LimitedFluctuation())
    @test experience_summary(pooled; options...) == experience_summary(rows; options...)
    weighted = experience_totals(rows[1:2]; weight=:face) + experience_totals(rows[3:3]; weight=:face)
    @test experience_summary(weighted) == experience_summary(rows; weight=:face)
    for offset in (:expected, :exposure)
        prior = (; shape=2, rate=3, offset)
        @test gamma_posterior(pooled; prior...) == gamma_posterior(rows; prior...)
        @test only(gamma_posterior(pooled; prior...)).shape == 4
    end
    impossible = experience_totals([merge(rows[1], (expected=0,))]) + b
    @test_throws ArgumentError gamma_posterior(impossible; shape=2, rate=3, offset=:expected)
    binary = experience_totals(exposure_table(Study(study.schedule, AnnualProbability()), census; expected=0.1))
    @test_throws ArgumentError a + binary
    @test_throws ArgumentError a + weighted
    @test_throws ArgumentError a + experience_totals(exposure_table(study, census))
    @test_throws ArgumentError experience_summary(weighted; confidence=0.9)
    @test_throws ArgumentError experience_summary(pooled; by=:policy_year)
    for total in (weighted, binary)
        @test_throws ArgumentError gamma_posterior(total; shape=2, rate=3)
        @test_throws ArgumentError study_loglikelihood(0.1, total)
    end
end

@testset "A batch is checked the same way in any row order" begin
    model = EventIntensity()
    without = [(group=:A, actual=0, exposure=1.0, model=model)]
    with = [(group=:A, actual=1, exposure=1.0, model=model, expected=0.1)]
    probability = [(group=:A, actual=0, exposure=1.0, model=AnnualProbability())]
    unlabelled = [(group=:A, actual=0, exposure=1.0)]
    study = Study(Anniversary(Year(1)), EventIntensity())
    census = [(issue_date=Date(2024), end_date=Date(2024, i, 1), group=:A, event=isodd(i)) for i in 1:3]
    plain, rated = exposure_table(study, census), exposure_table(study, census; expected=0.1)
    for (x, y) in ((without, with), (without, probability), (without, unlabelled), (plain, rated)),
        rows in (vcat(x, y), vcat(y, x))
        @test_throws ArgumentError experience_totals(rows)
        @test_throws ArgumentError experience_summary(rows)
        @test_throws ArgumentError experience_summary(rows; by=:group)
        @test_throws ArgumentError gamma_posterior(rows; shape=2, rate=3, offset=:expected)
    end

    # Groups are independent, so each needs only its own rows to agree.
    other = [merge(only(with), (group=:B,))]
    for rows in (vcat(without, other), vcat(other, without))
        result = experience_summary(rows; by=:group)
        @test Set(r.group for r in result) == Set([:A, :B])
        @test only(r.expected for r in result if r.group == :B) == 0.1
        @test ismissing(only(r.expected for r in result if r.group == :A))
    end

    # Adding totals and concatenating rows agree, for every table type.
    same(a, b) = a.rows == b.rows && a.events == b.events && a.model === b.model &&
                 a.exposure ≈ b.exposure && a.expected ≈ b.expected
    parts = (rated[1:1], rated[2:end], rated[1:0])
    for table in (identity, DataFrame, ExperienceAnalysis.Tables.columntable)
        joined = table(vcat(parts...))
        @test same(experience_totals(joined), sum(experience_totals ∘ table, parts))
        @test experience_summary(joined; by=:group) == experience_summary(rated; by=:group)
    end
    @test isempty(experience_summary(rated[1:0]; by=:group))
    @test experience_totals(NamedTuple[]) == zero(experience_totals(rated))
end

@testset "Every way to name a group gives the same summary" begin
    values = [(missing, 1, 1), ("B", 2, 0), ("A", 1, 1), (missing, 2, 0), ("B", 2, 1)]
    rows = [(group=g, year=y, actual=a, exposure=0.5i, expected=0.1i, face=100i, model=EventIntensity())
            for (i, (g, y, a)) in enumerate(values)]
    for (data, order) in ((rows, [missing, "B", "A"]), (rows[[2, 1, 3, 4, 5]], ["B", missing, "A"])),
        options in ((;), (; weight=:face), (; confidence=0.9))
        by_name = experience_summary(data; by=:group, options...)
        @test isequal(getproperty.(by_name, :group), order)
        for table in (identity, DataFrame), by in (:group, (:group,), r -> (group=r.group,))
            @test isequal(experience_summary(table(data); by, options...), by_name)
        end
        whole = only(experience_summary(data; options...))
        @test sum(r -> r.exposure, by_name) ≈ whole.exposure
        @test sum(r -> r.expected, by_name) ≈ whole.expected
        pairs = experience_summary(data; by=(:group, :year), options...)
        @test length(pairs) == 4 && sum(r -> r.actual, pairs) ≈ whole.actual
    end
    @test isequal(gamma_posterior(rows; shape=2, rate=3, by=:group),
                  gamma_posterior(rows; shape=2, rate=3, by=r -> (group=r.group,)))
    @test_throws ArgumentError experience_summary(rows; by=:missing_column)
    @test_throws ArgumentError experience_summary(rows; by=r -> (events=r.year,))
end
