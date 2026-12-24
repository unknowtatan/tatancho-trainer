"""Ajusta la recta «lo que se cede por jugada» contra Elo con la salida de calibrar_fases.py."""
import json, math, sys

FASES = ["apertura", "medio", "finales"]
rs = [json.loads(l) for l in {l for a in sys.argv[1:] for l in open(a) if l.endswith("\n")}]
rs = [r for r in rs if "error" not in r]
print(len(rs), "partidas")
for ritmo in ("bullet", "blitz"):
    for f in range(3):
        # Cada jugador de cada partida es una observación, con el peso de sus jugadas en esa fase.
        xs = [(e, c / n, n) for r in rs if r["ritmo"] == ritmo for e, fs in (r["w"], r["b"]) for c, n in [fs[f]] if n >= 3]
        w = sum(n for *_, n in xs)
        mx, my = sum((e - 1800) / 100 * n for e, _, n in xs) / w, sum(y * n for _, y, n in xs) / w
        sxx = sum(n * ((e - 1800) / 100 - mx) ** 2 for e, _, n in xs)
        b = sum(n * ((e - 1800) / 100 - mx) * (y - my) for e, y, n in xs) / sxx
        a = my - b * mx
        res = [(y - a - b * (e - 1800) / 100, n) for e, y, n in xs]
        sd = math.sqrt(sum(n * r * r for r, n in res) / w)
        eb = math.sqrt(sum((n * ((e - 1800) / 100 - mx) * r) ** 2 for (e, _, n), (r, _) in zip(xs, res))) / sxx
        grupos = {}
        for e, y, n in xs:
            g = grupos.setdefault(e // 300 * 300, [0, 0, 0]); g[0] += y * n; g[1] += n; g[2] += 1
        print(f"{ritmo:6} {FASES[f]:8} a={a:.2f} b={b:.3f} ±{1.96*eb:.3f} sd={sd:.2f} n={len(xs)}", {k: (round(s / m, 2), c) for k, (s, m, c) in sorted(grupos.items())})
