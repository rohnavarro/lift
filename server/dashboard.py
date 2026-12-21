"""The owner's data as charts (GET /<secret>/data): query rows in, one HTML page with inline SVG out.

Nothing on the page is fetched from anywhere, not even a font: its address carries the write secret."""

import html
import math
from datetime import datetime, timezone

import commitment

WEEKS = 12
DAYS = 365  # how far back weight, strength and rep counts go
TOP_EXERCISES = 6
# A line breaks over a longer silence than this, so it never draws what wasn't measured.
WEIGHT_GAP, TRAINING_GAP = 14, 28

TEXT = {
    "en": dict(
        lang="en", title="Your data", back="Commitment", table="Table", date="Date",
        calendar="Last 12 weeks", week="Week", days=("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"),
        states={"done": "done", "missed": "missed", "rest": "rest", "vacation": "vacation", "planned": "planned",
                "none": "before the first record"}, penalty="penalty day", today="today",
        no_days="No day recorded yet.",
        weight="Weight", fat="Body fat", year="last 12 months",
        no_weight="No weighing yet.", one_weight="Only one weighing so far: {}. The line starts with the second one.",
        no_fat="No body fat reading yet.", one_fat="Only one body fat reading so far: {}.",
        volume="Volume per week", sets="Sets per week", set_unit="sets", this_week="Week of {}: {} {} so far", no_warmups="Warm-ups not counted. Weeks start on Monday.",
        no_sets="No set in the last 12 weeks.", one_sets="Only one week with training so far: {} ({}).",
        no_volume="No set with a weight in the last 12 weeks.", one_volume="Only one week with weight so far: {} ({}).",
        strength="Estimated 1RM per exercise", latest="latest",
        strength_note="Epley, best set of each workout. Warm-ups, bodyweight and assisted exercises are left out. "
                      "Shows the {} exercises with the most workouts.",
        no_strength="No set with weight and reps yet.", one_strength="Only one workout so far: {} ({}).",
        counting="How often the count was right", counting_note="Sets the sensor counted and you confirmed or corrected.",
        no_counting="No counted set confirmed yet.", right="{} of {} sets right", right_one="{} of 1 set right"),
    "pt": dict(
        lang="pt", title="Seus dados", back="Compromisso", table="Tabela", date="Data",
        calendar="Últimas 12 semanas", week="Semana", days=("seg", "ter", "qua", "qui", "sex", "sáb", "dom"),
        states={"done": "feito", "missed": "faltou", "rest": "descanso", "vacation": "férias", "planned": "planejado",
                "none": "antes do primeiro registro"}, penalty="dia de punição", today="hoje",
        no_days="Nenhum dia registrado ainda.",
        weight="Peso", fat="Gordura corporal", year="últimos 12 meses",
        no_weight="Nenhuma pesagem ainda.", one_weight="Só uma pesagem até agora: {}. A linha começa na segunda.",
        no_fat="Nenhuma medida de gordura ainda.", one_fat="Só uma medida de gordura até agora: {}.",
        volume="Volume por semana", sets="Séries por semana", set_unit="séries",
        this_week="Semana de {}: {} {} até agora", no_warmups="Sem aquecimentos. A semana começa na segunda.",
        no_sets="Nenhuma série nas últimas 12 semanas.", one_sets="Só uma semana com treino até agora: {} ({}).",
        no_volume="Nenhuma série com carga nas últimas 12 semanas.", one_volume="Só uma semana com carga até agora: {} ({}).",
        strength="1RM estimado por exercício", latest="último",
        strength_note="Epley, melhor série de cada treino. Ficam de fora aquecimentos, peso do corpo e exercícios assistidos. "
                      "Mostra os {} exercícios com mais treinos.",
        no_strength="Nenhuma série com carga e reps ainda.", one_strength="Só um treino até agora: {} ({}).",
        counting="Quantas vezes a contagem acertou", counting_note="Séries que o sensor contou e você confirmou ou corrigiu.",
        no_counting="Nenhuma série contada e confirmada ainda.", right="{} de {} séries certas", right_one="{} de 1 série certa"),
}
MONTHS = ("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")
SYMBOL = {"done": "✓", "missed": "✕", "rest": "·", "vacation": "~", "planned": "", "none": ""}

# The app's palette (Shared/Palette.swift); the light theme darkens violet and orange until they read on white.
STYLE = """
:root{color-scheme:light dark;--screen:#F6F4F0;--card:#FFF;--raised:#ECE9F1;--ink:#0F0C16;--muted:#5E586B;
--done:#7C3AED;--warn:#B45309;--on-warn:#FFF}
@media(prefers-color-scheme:dark){:root{--screen:#0F0C16;--card:#1B1726;--raised:#2A2439;--ink:#F6F4F0;--muted:#A9A3B8;
--done:#8B5CF6;--warn:#FF9F43;--on-warn:#0F0C16}}
*{box-sizing:border-box}
body{font:16px system-ui,sans-serif;background:var(--screen);color:var(--ink);margin:0 auto;padding:16px;max-width:60em}
a{color:inherit;display:inline-block;padding:12px 0}
h1{margin:0 0 8px}h2{font-size:17px;margin:0 0 4px}h3{font-size:15px;margin:12px 0 0;overflow-wrap:anywhere}
main{display:grid;gap:16px;grid-template-columns:repeat(auto-fit,minmax(min(100%,25em),1fr));align-items:start}
section{background:var(--card);border-radius:20px;padding:16px;min-width:0}
p{margin:4px 0}.note,summary,caption{color:var(--muted);font-size:13px}
summary{padding:10px 0;cursor:pointer}
svg{display:block;width:100%;height:auto;margin-top:4px}
text{fill:var(--muted);font:11px system-ui,sans-serif;font-variant-numeric:tabular-nums}
text.value{fill:var(--ink);font-weight:600}
.grid{stroke:var(--raised)}.line{fill:none;stroke:var(--done);stroke-width:2;stroke-linejoin:round}
.dot{fill:var(--done);stroke:var(--card);stroke-width:1}.bar{fill:var(--done)}.track{fill:var(--raised)}
table{border-collapse:collapse;width:100%;font-size:13px;font-variant-numeric:tabular-nums}
td,th{text-align:right;padding:3px 4px}td:first-child,th:first-child{text-align:left}th{color:var(--muted);font-weight:400}
.calendar{table-layout:fixed;border-collapse:separate;border-spacing:4px;margin:4px -4px 0;width:calc(100% + 8px)}
.calendar th{text-align:center;padding:0;font-size:12px}.calendar th:first-child{width:4.6em;text-align:left;white-space:nowrap}
.calendar td,.calendar td:first-child{height:40px;text-align:center;border-radius:8px;padding:0;line-height:1.1}
.calendar b{display:block;font-size:15px;min-height:17px}.calendar small{font-size:10px}
.done{background:var(--done);color:#FFF}.missed{background:var(--warn);color:var(--on-warn)}
.rest{background:var(--raised);color:var(--muted)}.vacation{border:2px dashed var(--muted)}
.planned{border:2px solid var(--raised)}.none{color:var(--muted)}
.penalty{outline:2px solid var(--warn);outline-offset:1px}
.today small{font-weight:800;text-decoration:underline}
.legend{display:flex;flex-wrap:wrap;gap:6px 12px;list-style:none;padding:0;margin:8px 0 0;font-size:13px}
.legend li{display:flex;align-items:center;gap:4px}
.legend b{display:flex;align-items:center;justify-content:center;width:24px;height:24px;border-radius:6px}
"""


def is_amount(x):
    """A number a chart can use; files can hold anything."""
    return isinstance(x, (int, float)) and not isinstance(x, bool) and math.isfinite(x) and x >= 0


def local_time(at, zone):
    """The views' times are UTC without saying so."""
    return datetime.fromisoformat(at).replace(tzinfo=timezone.utc).astimezone(zone)


def one_rep_max(weight, reps):
    """Same as estimatedOneRepMax in Core/Records.swift."""
    return weight if reps <= 1 else weight * (1 + reps / 30)


def num(t, x, decimals=0):
    text = f"{x:,.{decimals}f}"
    return text.translate(str.maketrans(",.", ".,")) if t["lang"] == "pt" else text


def short(t, day):
    """A date or datetime as the reader writes it, without the year."""
    return f"{day.day:02}/{day.month:02}" if t["lang"] == "pt" else f"{MONTHS[day.month - 1]} {day.day}"


def table(t, head, rows):
    cells = lambda tag, row: "<tr>" + "".join(f"<{tag}>{x}</{tag}>" for x in row) + "</tr>"
    return (f"<details><summary>{t['table']}</summary><table>{cells('th', head)}"
            f"{''.join(cells('td', r) for r in rows)}</table></details>")


def empty(text):
    return f'<p class="note">{text}</p>'


def ticks(low, high):
    """About three round steps that hold low..high."""
    raw = (high - low) / 3 or max(abs(high) / 50, 1)
    unit = 10 ** math.floor(math.log10(raw))
    step = next(m * unit for m in (1, 2, 5, 10) if m * unit >= raw)
    first, last = math.floor(low / step), math.ceil(high / step)
    if first == last:
        first, last = first - 1, last + 1
    return [i * step for i in range(first, last + 1)], step


def axis(t, values, step, unit, y, left, right):
    decimals = max(0, -math.floor(math.log10(step)))
    lines = "".join(f'<line class="grid" x1="{left}" x2="{right}" y1="{y(v):.1f}" y2="{y(v):.1f}"/>'
                    f'<text x="{left - 6}" y="{y(v) + 4:.1f}" text-anchor="end">{num(t, v, decimals)}</text>' for v in values)
    return f'<text x="0" y="10">{unit}</text>{lines}'


def line_chart(t, points, unit, gap, label, height=150):
    """`points` are (local datetime, value), oldest first, at least two."""
    width, left, right, top, bottom = 340, 48, 296, 22, height - 20
    values, step = ticks(min(v for _, v in points), max(v for _, v in points))
    low, high = values[0], values[-1]
    start, span = points[0][0], (points[-1][0] - points[0][0]).total_seconds() or 1
    x = lambda at: left + 4 + (right - left - 8) * (at - start).total_seconds() / span
    y = lambda v: bottom - (bottom - top) * (v - low) / (high - low)

    runs = [[points[0]]]
    for before, point in zip(points, points[1:]):
        if (point[0].date() - before[0].date()).days > gap:
            runs.append([])
        runs[-1].append(point)
    lines = "".join(f'<polyline class="line" points="{" ".join(f"{x(at):.1f},{y(v):.1f}" for at, v in run)}"/>'
                    for run in runs if len(run) > 1)
    radius = 4 if len(points) <= 40 else 2
    dots = "".join(f'<circle class="dot" cx="{x(at):.1f}" cy="{y(v):.1f}" r="{radius}">'
                   f"<title>{short(t, at)}: {num(t, v, 1)} {unit}</title></circle>" for at, v in points)
    at, last = points[-1]
    return (f'<svg viewBox="0 0 {width} {height}" role="img" aria-label="{label}">'
            f'{axis(t, values, step, unit, y, left, right)}{lines}{dots}'
            f'<text class="value" x="{right + 4}" y="{y(last) + 4:.1f}">{num(t, last, 1)}</text>'
            f'<text x="{left}" y="{height - 4}">{short(t, start)}</text>'
            f'<text x="{right}" y="{height - 4}" text-anchor="end">{short(t, at)}</text></svg>')


def bar_chart(t, weeks, values, unit, label):
    width, height, left, right, top, bottom = 340, 150, 48, 336, 26, 130
    marks, step = ticks(0, max(values))
    slot = (right - left) / len(values)
    y = lambda v: bottom - (bottom - top) * v / marks[-1]
    bars = []
    best = values.index(max(values))  # the only number on the bars; the table has the rest
    for i, (week, v) in enumerate(zip(weeks, values)):
        x = left + slot * i + 3
        w, high = slot - 6, y(v)
        if v:
            r = min(4, bottom - high)
            bars.append(f'<path class="bar" d="M{x:.1f} {bottom}V{high + r:.1f}q0 {-r:.1f} {r:.1f} {-r:.1f}'
                        f'h{w - 2 * r:.1f}q{r:.1f} 0 {r:.1f} {r:.1f}V{bottom}z">'
                        f"<title>{short(t, week)}: {num(t, v)} {unit}</title></path>")
        if i == best:
            bars.append(f'<text class="value" x="{x + w / 2:.1f}" y="{high - 4:.1f}" text-anchor="middle">{num(t, v)}</text>')
        if (len(values) - 1 - i) % 3 == 0:
            bars.append(f'<text x="{x + w / 2:.1f}" y="{height - 4}" text-anchor="middle">{short(t, week)}</text>')
    return (f'<svg viewBox="0 0 {width} {height}" role="img" aria-label="{label}">'
            f'{axis(t, marks, step, unit, y, left, right)}{"".join(bars)}</svg>')


def mondays(today):
    """The Mondays of the last weeks, oldest first, as strings."""
    monday = commitment.week(today)[0]
    return [commitment.add_days(-7 * i, monday) for i in reversed(range(WEEKS))]


def calendar(t, today, counted, rules):
    if not counted:
        return empty(t["no_days"])

    def state(day):
        if counted.get(day, 0) >= commitment.MINIMUM_PROOF:
            return "done"
        if commitment.is_vacation(day, rules):
            return "vacation"
        if day < min(counted):
            return "none"
        if not commitment.is_training_day(day, rules):
            return "rest"
        missed = day < today and commitment.status(commitment.add_days(1, day), counted, rules)["missedYesterday"]
        return "missed" if missed else "planned"

    rows = []
    for monday in mondays(today):
        cells = []
        for day in commitment.week(monday):
            kind, at = state(day), datetime.fromisoformat(day)
            penalty = day <= today and bool(commitment.status(day, counted, rules)["penalty"])
            said = [short(t, at), t["states"][kind]] + [t["penalty"]] * penalty + [t["today"]] * (day == today)
            classes = kind + " penalty" * penalty + " today" * (day == today)
            cells.append(f'<td class="{classes}" title="{", ".join(said)}" aria-label="{", ".join(said)}">'
                         f'<b>{SYMBOL[kind]}{"!" * penalty}</b><small>{at.day}</small></td>')
        rows.append(f'<tr><th scope="row">{short(t, datetime.fromisoformat(monday))}</th>{"".join(cells)}</tr>')
    head = "".join(f'<th scope="col">{d}</th>' for d in t["days"])
    legend = "".join(f'<li><b class="{kind}">{SYMBOL[kind]}</b>{t["states"][kind]}</li>'
                     for kind in ("done", "missed", "rest", "vacation", "planned"))
    return (f'<table class="calendar"><tr><th scope="col" aria-label="{t["week"]}"></th>{head}</tr>{"".join(rows)}</table>'
            f'<ul class="legend">{legend}<li><b class="penalty">!</b>{t["penalty"]}</li></ul>')


def body_chart(t, points, unit, label, none, one):
    if not points:
        return empty(none)
    if len(points) == 1:
        return empty(one.format(f"{num(t, points[0][1], 1)} {unit} ({short(t, points[0][0])})"))
    return (line_chart(t, points, unit, WEIGHT_GAP, label)
            + table(t, (t["date"], unit), [(short(t, at), num(t, v, 1)) for at, v in reversed(points)]))


def weekly(t, today, work):
    """(volume chart, sets chart) from working sets as (local datetime, weight, reps)."""
    weeks = mondays(today)
    sets, volume = [0] * WEEKS, [0.0] * WEEKS
    for at, weight, reps in work:
        monday = commitment.week(at.date().isoformat())[0]
        if monday in weeks:
            sets[weeks.index(monday)] += 1
            volume[weeks.index(monday)] += weight * reps
    days = [datetime.fromisoformat(w) for w in weeks]

    def chart(values, unit, label, none, one):
        used = [(day, v) for day, v in zip(days, values) if v]
        if not used:
            return empty(none)
        if len(used) == 1:
            return empty(one.format(f"{num(t, used[0][1])} {unit}", short(t, used[0][0])))
        return (f'<p class="note">{t["this_week"].format(short(t, days[-1]), num(t, values[-1]), unit)}</p>'
                + bar_chart(t, days, values, unit, label))

    charts = (chart(volume, "kg", t["volume"], t["no_volume"], t["one_volume"]),
              chart(sets, t["set_unit"], t["sets"], t["no_sets"], t["one_sets"]))
    numbers = [(short(t, day), num(t, v), n) for day, v, n in zip(days, volume, sets)]
    return charts[0], charts[1] + (table(t, (t["week"], "kg", t["set_unit"]), numbers[::-1]) if any(sets) else "")


def strength(t, work):
    """A small chart per exercise from (workout, local datetime, exercise, weight, reps)."""
    best = {}  # {exercise: {workout: (when, 1RM)}}
    for workout, at, exercise, weight, reps in work:
        # More weight makes an assisted exercise easier, so its 1RM would mean nothing (Core/Records.swift).
        if weight <= 0 or "assist" in exercise.casefold():
            continue
        done, value = best.setdefault(exercise, {}), one_rep_max(weight, reps)
        if value > done.get(workout, (at, 0))[1]:
            done[workout] = (at, value)
    top = sorted(best.items(), key=lambda item: (-len(item[1]), item[0]))[:TOP_EXERCISES]
    if not top:
        return empty(t["no_strength"])
    parts = []
    for exercise, done in top:
        name, points = html.escape(exercise), sorted(done.values())
        parts.append(f"<h3>{name}</h3>")
        at, last = points[-1]
        if len(points) == 1:
            parts.append(empty(t["one_strength"].format(f"{num(t, last, 1)} kg", short(t, at))))
            continue
        parts.append(f'<p class="note">{t["latest"]}: {num(t, last, 1)} kg ({short(t, at)})</p>')
        parts.append(line_chart(t, points, "kg", TRAINING_GAP, name, height=120))
        parts.append(table(t, (t["date"], "kg"), [(short(t, at), num(t, v, 1)) for at, v in reversed(points)]))
    return "".join(parts) + empty(t["strength_note"].format(TOP_EXERCISES))


def counting(t, checked):
    """How often the sensor's count stood, from (exercise, counted, reps)."""
    tally = {}
    for exercise, counted, reps in checked:
        right, total = tally.get(exercise, (0, 0))
        tally[exercise] = (right + (counted == reps), total + 1)
    if not tally:
        return empty(t["no_counting"])
    parts = []
    for exercise, (right, total) in sorted(tally.items(), key=lambda item: (-item[1][1], item[0])):
        share = right / total
        said = (t["right_one"].format(right) if total == 1 else t["right"].format(right, total)) + f" · {share:.0%}"
        # A share under 8 units wide can't have round corners.
        fill = f'<rect class="bar" width="{max(340 * share, 8):.1f}" height="8" rx="4"/>' if right else ""
        parts.append(f'<h3>{html.escape(exercise)}</h3><p class="note">{said}</p>'
                     f'<svg viewBox="0 0 340 8" aria-hidden="true"><rect class="track" width="340" height="8" rx="4"/>{fill}</svg>')
    return "".join(parts) + empty(t["counting_note"])


def page(lang, today, zone, counted, rules, sets, weighings):
    """`counted` is {day: proof} and `rules` the commitment.Rules each past week is judged by; `sets` rows are (workout, started_at, exercise, type, weight_kg, reps, counted, confirmed)
    and `weighings` rows (at, weight_kg, fat_percent), times in UTC and oldest first."""
    t = TEXT[lang]
    work, checked = [], []
    for workout, at, exercise, kind, weight, reps, sensed, confirmed in sets:
        if at is None or not isinstance(exercise, str) or not is_amount(reps):
            continue
        if confirmed and is_amount(sensed):
            checked.append((exercise, sensed, reps))
        # What Core/Records.swift calls a working set.
        if kind != "warmup" and reps > 0:
            work.append((workout, local_time(at, zone), exercise, weight if is_amount(weight) else 0, reps))
    weight, fat = ([(local_time(row[0], zone), row[i]) for row in weighings if row[0] and is_amount(row[i]) and row[i] > 0]
                   for i in (1, 2))
    volume, count = weekly(t, today, [(at, w, reps) for _, at, _, w, reps in work])
    sections = [
        (t["calendar"], calendar(t, today, counted, rules)),
        (f"{t['weight']} · {t['year']}", body_chart(t, weight, "kg", t["weight"], t["no_weight"], t["one_weight"])),
        (f"{t['fat']} · {t['year']}", body_chart(t, fat, "%", t["fat"], t["no_fat"], t["one_fat"])),
        (t["volume"], volume + empty(t["no_warmups"])),
        (t["sets"], count),
        (f"{t['strength']} · {t['year']}", strength(t, work)),
        (f"{t['counting']} · {t['year']}", counting(t, checked)),
    ]
    body = "".join(f"<section><h2>{title}</h2>{content}</section>" for title, content in sections)
    return f"""<!doctype html>
<html lang="{t['lang']}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>{t['title']}</title><link rel="icon" href="data:,">
<style>{STYLE}</style>
</head><body>
<a href="./">← {t['back']}</a>
<h1>{t['title']}</h1>
<main>{body}</main>
</body></html>
"""
