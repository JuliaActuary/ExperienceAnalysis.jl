# Inline SVG figures for the overview, the statistical assumptions and the design page. Each function returns
# `HTML`, which Documenter places in the page, so the figures follow the light
# and dark themes and are computed from the same values the page shows.

using Dates

const FIGURE_STYLE = """
<style>
.ea-fig{--ink:#191919;--ink2:#666;--axis:#c2c2c2;--grid:#e7e7e7;--band:rgba(11,11,11,.05);
--row:#dcdcdc;--s1:#257de0;--s2:#f47230;--surface:#fff;display:block;width:100%;max-width:720px;
height:auto;margin:1em 0;font:12px system-ui,-apple-system,"Segoe UI",sans-serif}
html.theme--documenter-dark .ea-fig,html.theme--catppuccin-frappe .ea-fig,
html.theme--catppuccin-macchiato .ea-fig,html.theme--catppuccin-mocha .ea-fig{--ink:#efefef;
--ink2:#9c9c9c;--axis:#474747;--grid:#303030;--band:rgba(255,255,255,.06);--row:#4a4f4f;
--s1:#338ced;--s2:#e76624;--surface:#1f2424}
.ea-fig text{fill:var(--ink)}.ea-fig .t2{fill:var(--ink2)}.ea-fig .m{text-anchor:middle}
.ea-fig .e{text-anchor:end}.ea-fig .ax{stroke:var(--axis)}.ea-fig .gr{stroke:var(--grid)}
.ea-fig .row{fill:var(--row)}.ea-fig .s1{fill:var(--s1)}.ea-fig .s2{fill:var(--s2)}
.ea-fig .ring{stroke:var(--surface);stroke-width:2}
</style>
"""

f1(x) = string(round(x; digits=1))
days(a, b) = Dates.value(b - a)

"""How a premium increase can change the mix of lives that renew."""
function lapse_figure()
    return HTML(FIGURE_STYLE * """
        <svg class="ea-fig" viewBox="0 0 720 64" role="img"
             aria-labelledby="ea-lapse-title">
          <title id="ea-lapse-title">
            Premium and health affect lapse. Health also affects death.
          </title>
          <defs>
            <marker id="ea-lapse-arrow" viewBox="0 0 8 8" refX="7" refY="4"
                    markerWidth="7" markerHeight="7" orient="auto">
              <path d="M0 0L8 4L0 8z" fill="var(--ink2)"/>
            </marker>
          </defs>
          <g fill="var(--band)" stroke="var(--axis)">
            <rect x="8" y="10" width="140" height="44" rx="4"/>
            <rect x="196" y="10" width="140" height="44" rx="4"
                  stroke="var(--s1)" stroke-width="2"/>
            <rect x="384" y="10" width="140" height="44" rx="4"/>
            <rect x="572" y="10" width="140" height="44" rx="4"/>
          </g>
          <g stroke="var(--ink2)" stroke-width="1.5"
             marker-end="url(#ea-lapse-arrow)">
            <path d="M148 32H193"/>
            <path d="M384 32H339"/>
            <path d="M524 32H569"/>
          </g>
          <g class="m" font-size="15" font-weight="600">
            <text x="78" y="37">Premium</text>
            <text x="266" y="37">Lapse</text>
            <text x="454" y="37">Health</text>
            <text x="642" y="37">Death</text>
          </g>
        </svg>
        """)
end

"""
Timeline of one life's rows near the study end: the rows both rules share in
gray, then the death year as this package and as the SOA and ILEC expose it.
"""
function timeline_figure(rows; birthday, study_start, study_end, death, soa_until)
    lo, hi = Date(year(birthday), 10, 1), soa_until + Month(5)
    x(d) = 120 + 580 * days(lo, d) / days(lo, hi)
    io = IOBuffer()
    print(io, FIGURE_STYLE, """<svg class="ea-fig" viewBox="0 0 720 176" role="img" \
        aria-labelledby="ea-tl-t"><title id="ea-tl-t">Rows for a life that dies four days before \
        the study ends. This package stops its last row at the study end; the SOA and ILEC rule \
        runs it to the next birthday.</title>""")
    # Study period and birthdays.
    a, b = x(study_start), x(study_end + Day(1))
    print(io, """<rect x="$(f1(a))" y="28" width="$(f1(b - a))" height="104" fill="var(--band)"/>""",
          """<text class="t2" x="$(f1(a + 6))" y="42">Study period</text>""")
    k = 0
    while birthday + Year(k) <= soa_until
        d = birthday + Year(k)
        print(io, """<line class="gr" x1="$(f1(x(d)))" x2="$(f1(x(d)))" y1="28" y2="132"/>""")
        mid = x(d) + (x(d + Year(1)) - x(d)) / 2
        d + Year(1) <= soa_until &&
            print(io, """<text class="t2 m" x="$(f1(mid))" y="20">age $(65 + k)</text>""")
        k += 1
    end
    # Rows: shared ones in gray, the death year in each rule's color.
    for (lane, y, label) in ((1, 50, "This package"), (2, 94, "SOA and ILEC"))
        print(io, """<text x="8" y="$(y + 13)">$label</text>""")
        for (i, r) in enumerate(rows)
            last_row = i == length(rows)
            until = last_row && lane == 2 ? soa_until : r.until
            cls = last_row ? "s$lane" : "row"
            print(io, """<rect class="$cls" x="$(f1(x(r.from) + 1))" y="$y" \
                width="$(f1(x(until) - x(r.from) - 2))" height="18" rx="3"/>""")
            n = days(r.from, until)
            if last_row
                print(io, """<text x="$(f1(x(until) + 6))" y="$(y + 13)" font-weight="600">$n days</text>""")
            else
                print(io, """<text class="m" x="$(f1((x(r.from) + x(until)) / 2))" y="$(y + 13)">$n</text>""")
            end
        end
    end
    # Death, and a year axis.
    xd = x(death)
    print(io, """<line x1="$(f1(xd))" x2="$(f1(xd))" y1="46" y2="116" stroke="var(--ink)" \
        stroke-width="1.5" stroke-dasharray="3 2"/><text x="$(f1(xd + 6))" y="86">\
        death, $(monthname(death)) $(day(death)), $(year(death))</text>""",
          """<line class="ax" x1="120" x2="700" y1="132" y2="132"/>""")
    for yr in year(lo)+1:year(hi)
        print(io, """<text class="t2 m" x="$(f1(x(Date(yr))))" y="148">$yr</text>""")
    end
    print(io, """<text class="t2" x="8" y="170">Gray rows are the same under both rules. \
        Numbers are days of exposure.</text></svg>""")
    return HTML(String(take!(io)))
end

"""
Timeline of one policy's rows under several schedules. `lanes` pairs a
schedule's name with its rows and one label per row. `marks` pairs each date
where a row can start or end with what happens on it.
"""
function schedule_figure(lanes, marks)
    lo, hi = first(first(marks)), first(last(marks))
    x(d) = 150 + 530 * days(lo, d) / days(lo, hi)
    bottom = 42 + 34 * length(lanes)
    io = IOBuffer()
    print(io, FIGURE_STYLE, """<svg class="ea-fig" viewBox="0 0 720 $(bottom + 26)" role="img" \
        aria-labelledby="ea-sc-t"><title id="ea-sc-t">Rows of one policy under each schedule. \
        A new row starts wherever the schedule has a date.</title>""")
    for (date, what) in marks
        # The study end is an inclusive date, so label the day before the boundary.
        shown = date == hi ? date - Day(1) : date
        print(io, """<text class="m" x="$(f1(x(date)))" y="18">$what</text>""",
              """<line class="gr" x1="$(f1(x(date)))" x2="$(f1(x(date)))" y1="26" y2="$bottom"/>""",
              """<text class="t2 m" x="$(f1(x(date)))" y="$(bottom + 18)">\
              $(monthabbr(shown)) $(day(shown)), $(year(shown))</text>""")
    end
    for (i, (name, (rows, labels))) in enumerate(lanes)
        y = 36 + 34 * (i - 1)
        print(io, """<text x="8" y="$(y + 16)" style="font-family:ui-monospace,Menlo,Consolas,monospace">$name</text>""")
        for (r, label) in zip(rows, labels)
            a, b = x(r.from), x(r.until)
            print(io, """<rect class="row" x="$(f1(a + 1))" y="$y" width="$(f1(b - a - 2))" height="24" rx="3"/>""",
                  """<text class="m" x="$(f1((a + b) / 2))" y="$(y + 16)">$label</text>""")
        end
    end
    print(io, "</svg>")
    return HTML(String(take!(io)))
end

const TIMING_LABELS = (constant="Constant force", balducci="Falling force (Balducci)",
                       uniform="Rising force (uniform deaths)",
                       clustered="Clustered after anniversary")
const CASE_LABELS = (cut_by_study_start="Cut by study start",
                     cut_by_study_end="Cut by study end",
                     split_at_midyear="Split into two rows")
# The part of the policy year each case observes, as (from, to) pairs.
const CASE_PARTS = (cut_by_study_start=((0.5, 1.0),), cut_by_study_end=((0.0, 0.5),),
                    split_at_midyear=((0.0, 0.5), (0.5, 1.0)))

"""
Dumbbell chart of A/E for one life: a row per timing assumption, a panel per
case, a circle for this package and a diamond for the SOA and ILEC rule.
"""
function ae_figure(results)
    left, width, gap, lo, hi = 196, 164, 10, 0.25, 1.75
    io = IOBuffer()
    print(io, FIGURE_STYLE, """<svg class="ea-fig" viewBox="0 0 720 258" role="img" \
        aria-labelledby="ea-ae-t"><title id="ea-ae-t">A/E for one life under each rule, by the \
        timing of deaths within the policy year and by how the study cuts the year. \
        Values are in the table below.</title>""")
    rowy(i) = 78 + 38 * (i - 1)
    print(io, """<text class="t2" x="8" y="34">Observed part of</text>""",
          """<text class="t2" x="8" y="48">the policy year</text>""")
    for (i, key) in enumerate(keys(results))
        print(io, """<text x="8" y="$(rowy(i) + 4)">$(TIMING_LABELS[key])</text>""")
    end
    for (j, case) in enumerate(keys(CASE_LABELS))
        x0 = left + (j - 1) * (width + gap)
        x(v) = x0 + width * (v - lo) / (hi - lo)
        # Panel title and a sketch of the observed part of the policy year.
        print(io, """<text class="m" x="$(f1(x0 + width / 2))" y="16">$(CASE_LABELS[case])</text>""",
              """<line class="ax" x1="$x0" x2="$(x0 + width)" y1="36" y2="36" stroke-dasharray="2 3"/>""")
        for (a, b) in CASE_PARTS[case]
            print(io, """<rect class="row" x="$(f1(x0 + width * a + 1))" y="30" \
                width="$(f1(width * (b - a) - 2))" height="12" rx="3"/>""")
        end
        # Grid, the A/E = 1 line, and the axis labels.
        for v in (0.5, 1.0, 1.5)
            print(io, """<line class="$(v == 1 ? "ax" : "gr")" x1="$(f1(x(v)))" x2="$(f1(x(v)))" \
                y1="64" y2="$(rowy(4) + 14)"$(v == 1 ? " stroke-width=\"1.5\"" : "")/>""",
                  """<text class="t2 m" x="$(f1(x(v)))" y="$(rowy(4) + 30)">$(v == 1 ? "1" : string(v))</text>""")
        end
        for (i, key) in enumerate(keys(results))
            p, s = getproperty(results[key], case)
            y = rowy(i)
            print(io, """<g><title>$(TIMING_LABELS[key]), $(lowercase(CASE_LABELS[case])): \
                this package $(round(p; digits=3)), SOA and ILEC $(round(s; digits=3))</title>""",
                  """<circle class="s1 ring" cx="$(f1(x(p)))" cy="$(y - 6)" r="5.5"/>""",
                  """<rect class="s2 ring" x="$(f1(x(s) - 5))" y="$(y + 1)" width="10" height="10" \
                transform="rotate(45 $(f1(x(s))) $(y + 6))"/></g>""")
        end
    end
    ly = rowy(4) + 54
    print(io, """<circle class="s1" cx="$(left + 6)" cy="$(ly - 4)" r="5.5"/>""",
          """<text x="$(left + 16)" y="$ly">This package</text>""",
          """<rect class="s2" x="$(left + 125)" y="$(ly - 9)" width="10" height="10" \
        transform="rotate(45 $(left + 130) $(ly - 4))"/>""",
          """<text x="$(left + 142)" y="$ly">SOA and ILEC</text>""",
          """<text class="t2" x="8" y="$(rowy(4) + 30)">A/E at q = 0.3</text></svg>""")
    return HTML(String(take!(io)))
end

"""
Data flow of a study: the choices that make a `Study`, the rows that
`exposure_table` returns and the functions that read those rows.
"""
function architecture_figure()
    boxes = [(x=8, y=8, w=160, name="Schedule", note="where rows start"),
             (x=188, y=8, w=160, name="ObservationModel", note="how an event counts"),
             (x=368, y=8, w=160, name="DayCount", note="how days become years"),
             (x=188, y=98, w=160, name="Study", note="adds the study dates"),
             (x=552, y=98, w=160, name="Census", note="one row per policy"),
             (x=280, y=188, w=160, name="exposure_table", note="splits, counts, adds rates"),
             (x=240, y=278, w=240, name="Observation rows", note="one row per policy and interval"),
             (x=8, y=368, w=210, name="experience_totals", note="sums that can be added"),
             (x=255, y=368, w=210, name="study_loglikelihood", note="any rate model"),
             (x=502, y=368, w=210, name="transaction_summary", note="withdrawals and loans"),
             (x=8, y=458, w=160, name="experience_summary", note="A/E, intervals, credibility"),
             (x=188, y=458, w=160, name="gamma_posterior", note="exact update")]
    arrows = ["M88 52V75H258V98", "M268 52V98", "M448 52V75H278V98", "M268 142V165H350V188",
              "M632 142V165H370V188", "M360 232V278", "M300 322V345H113V368", "M360 322V368",
              "M420 322V345H607V368", "M88 412V458", "M138 412V435H268V458"]
    io = IOBuffer()
    print(io, FIGURE_STYLE, """<svg class="ea-fig" viewBox="0 0 720 510" role="img" \
        aria-labelledby="ea-ar-t"><title id="ea-ar-t">A schedule, an observation model and a day \
        count make a study. The study and the census go into exposure_table, which returns \
        observation rows. Totals, the likelihood and the transaction summary read the rows. The \
        experience summary and the Gamma posterior read the totals.</title>\
        <defs><marker id="ea-ar-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" \
        markerHeight="7" orient="auto"><path d="M0 0L8 4L0 8z" fill="var(--ink2)"/></marker></defs>""")
    for d in arrows
        print(io, """<path d="$d" fill="none" stroke="var(--ink2)" marker-end="url(#ea-ar-m)"/>""")
    end
    for b in boxes
        rows = b.name == "Observation rows"
        print(io, """<rect x="$(b.x)" y="$(b.y)" width="$(b.w)" height="44" rx="4" \
            fill="var(--surface)"/><rect x="$(b.x)" y="$(b.y)" width="$(b.w)" height="44" rx="4" \
            fill="var(--band)" stroke="var($(rows ? "--s1" : "--axis"))" \
            stroke-width="$(rows ? 2 : 1)"/>""",
              """<text class="m" x="$(b.x + b.w ÷ 2)" y="$(b.y + 19)" font-weight="600" \
            font-size="13">$(b.name)</text>""",
              """<text class="t2 m" x="$(b.x + b.w ÷ 2)" y="$(b.y + 35)" font-size="11">$(b.note)</text>""")
    end
    print(io, "</svg>")
    return HTML(String(take!(io)))
end
