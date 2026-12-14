# Worked examples from published sources. Each test cites its source, uses
# the published inputs and checks the published answers.

@testset "SOA Experience Study Calculations, section 4.3.1" begin
    # Atkinson and McGarry, "Experience Study Calculations", Society of
    # Actuaries, October 2016 (revised March 2024), section 4.3.1 "Individual
    # Exposure Calculation", pages 20-21:
    # https://www.soa.org/globalassets/assets/files/research/experience-study-calculations.pdf
    # A period study of ages 65 and over from 1/1/2010 to 1/1/2014, the end
    # excluded. Years of age play the role of policy years, so the 65th
    # birthday is the issue date. Section 4.3 places a death at 11:59 pm on the
    # date of death, so that day is exposed, and any other exit at 11:59 pm on
    # the day before, so a withdrawal's last exposed day is the day before it.
    lives = [(life="A", issue_date=Date(2010, 5, 10), end_date=missing, event=false),
             (life="B", issue_date=Date(2010, 9, 27), end_date=Date(2012, 2, 16), event=true),
             (life="C", issue_date=Date(2010, 7, 3), end_date=Date(2012, 10, 20), event=false),
             (life="D", issue_date=Date(2009, 2, 12), end_date=missing, event=false),
             (life="E", issue_date=Date(2009, 10, 30), end_date=Date(2013, 12, 27), event=true),
             (life="F", issue_date=Date(2009, 7, 5), end_date=Date(2010, 3, 17), event=true)]
    study = Study(Anniversary(Year(1)), AnnualProbability(); study_start=Date(2010),
                  study_end=Date(2013, 12, 31))
    rows = exposure_table(study, lives)
    of(life) = filter(r -> r.life == life, rows)
    days(rs) = [Dates.value(r.until - r.from) for r in rs]
    exposures(rs) = round.(getproperty.(rs, :exposure); digits=3)

    # Published days and exposures by age, from 65.
    published = Dict("A" => ([365, 366, 365, 236], [1, 1, 1, 0.647]),
                     "B" => ([365, 366], [1, 1]),
                     "C" => ([365, 366, 110], [1, 1, 0.301]),
                     "D" => ([42, 365, 365, 366, 323], [0.115, 1, 1, 1, 0.885]),
                     "F" => ([185], [0.507]))
    for (life, (d, e)) in published
        @test days(of(life)) == d
        @test exposures(of(life)) == e
    end
    @test getproperty.(of("B"), :actual) == [0, 1]
    @test getproperty.(of("F"), :actual) == [1]
    @test sum(r -> r.actual, of("A")) == sum(r -> r.actual, of("C")) == sum(r -> r.actual, of("D")) == 0

    # Life E dies on 12/27/2013, in its age-69 year. Its years before that
    # match the paper. The paper exposes the death to the next birthday,
    # 10/30/2014, past the study end (sections 4.3 and 17.6.4), for 365 days.
    # This package stops at the study end, for 63 days. The statistical
    # assumptions page explains the difference.
    e = of("E")
    @test days(e) == [302, 365, 366, 365, 63]
    @test exposures(e) == [0.827, 1, 1, 1, 0.173]
    @test getproperty.(e, :actual) == [0, 0, 0, 0, 1]
end

@testset "IAI CS2A November 2025, question 3" begin
    # Institute of Actuaries of India, CS2A examination, November 2025,
    # question 3, and its solution:
    # https://actuariesindia.org/sites/default/files/2025-12/CS2A_Nov%2025_QP.pdf
    # https://actuariesindia.org/sites/default/files/2026-04/CS2A_Nov%2025_Solution.pdf
    # Central exposed to risk between exact ages 55 and 56 in an investigation
    # from 1 April 2024 to 31 March 2025. The published answer is 22 months:
    # 3, 8, 1, 7 and 3. Every date is the first of a month, so the 30/360 day
    # count gives whole months. The solution ends exposure at the date of
    # death, so each death's last exposed day is the day before it. Life B
    # dies at age 56, outside this age.
    lives = [(life="B", issue_date=Date(2023, 7, 1), end_date=Date(2024, 11, 30), event=true),
             (life="D", issue_date=Date(2023, 12, 1), end_date=missing, event=false),
             (life="E", issue_date=Date(2024, 2, 1), end_date=Date(2024, 4, 30), event=true),
             (life="H", issue_date=Date(2024, 8, 1), end_date=Date(2025, 2, 28), event=true),
             (life="J", issue_date=Date(2025, 1, 1), end_date=missing, event=false)]
    study = Study(Anniversary(Year(1)), EventIntensity(); study_start=Date(2024, 4, 1),
                  study_end=Date(2025, 3, 31), daycount=Thirty360())
    age55 = filter(r -> r.policy_year == 1, exposure_table(study, lives))
    @test getproperty.(age55, :life) == ["B", "D", "E", "H", "J"]
    @test 12 .* getproperty.(age55, :exposure) ≈ [3, 8, 1, 7, 3]
    @test 12 * experience_totals(age55).exposure ≈ 22
    @test getproperty.(age55, :actual) == [0, 0, 1, 1, 0]
end

# Society of Actuaries, Exam C sample questions and solutions (last changed
# June 2016):
# https://www.soa.org/globalassets/assets/files/edu/edu-exam-c-sample-quest.pdf
# https://www.soa.org/globalassets/assets/files/edu/edu-exam-c-sample-sol.pdf

@testset "SOA Exam C sample question 292, exact exposure" begin
    # A mortality study by actual age from 1-1-2012 through 12-31-2012. The
    # solution gives exact exposures at age 82 of 6, 6, 5 and 2 months, 19 in
    # all. The 82nd birthday is the issue date. Exposure ends at the date of
    # death or surrender, so the last exposed day is the day before it.
    lives = [(issue_date=Date(2012, 4, 1), end_date=Date(2012, 9, 30), event=true),   # died 10-1-2012
             (issue_date=Date(2012, 7, 1), end_date=Date(2013, 4, 30), event=false),  # surrendered 5-1-2013
             (issue_date=Date(2012, 8, 1), end_date=missing, event=false),            # in force
             (issue_date=Date(2012, 9, 1), end_date=Date(2012, 10, 31), event=false)] # surrendered 11-1-2012
    study = Study(Anniversary(Year(1)), EventIntensity(); study_start=Date(2012),
                  study_end=Date(2012, 12, 31), daycount=Thirty360())
    rows = exposure_table(study, lives)
    @test 12 .* getproperty.(rows, :exposure) ≈ [6, 6, 5, 2]
    @test 12 * experience_totals(rows).exposure ≈ 19
    @test sum(r -> r.actual, rows) == 1
end

@testset "SOA Exam C sample questions 21 and 72, credibility" begin
    # Question 72: k = v / a = 8,000 / 40 = 200, and 1,800 exposure units give
    # Z = 0.9. With mean 20 and experience of 800 at 15, 600 at 10 and 400 at
    # 5, the credibility premium is 12.
    z = credibility(BuhlmannStraub(200), 1800)
    @test z ≈ 0.9
    @test z * (800 * 15 + 600 * 10 + 400 * 5) / 1800 + (1 - z) * 20 ≈ 12

    # Question 21: Poisson claims per insured-month with a Gamma prior of
    # shape 6 and rate 100. Months with 100, 150 and 200 insureds have 6, 8
    # and 11 claims. Then k = 100, Z = 9/11, and the estimate for 300 insureds
    # in month 4 is 16.9. For a Poisson count with a Gamma prior, the
    # Buhlmann-Straub estimate equals the posterior mean.
    z = credibility(BuhlmannStraub(100), 450)
    @test z ≈ 9 / 11
    estimate = z * 25 / 450 + (1 - z) * 6 / 100
    @test round(300 * estimate; digits=1) == 16.9
    months = [(exposure=100.0, actual=6, model=EventIntensity()),
              (exposure=150.0, actual=8, model=EventIntensity()),
              (exposure=200.0, actual=11, model=EventIntensity())]
    @test only(gamma_posterior(months; shape=6, rate=100)).mean ≈ estimate
end
