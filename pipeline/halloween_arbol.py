"""Árbol de respuestas humanas en el Halloween: posición -> jugada -> (partidas, puntos de las blancas)."""
import collections
import json
import multiprocessing as mp
from pathlib import Path

import chess

D = Path(__file__).resolve().parent.parent / "data" / "raw" / "halloween"
HASTA = 26  # medias jugadas: el gambito entra en la 7 y el libro llega a la 22
PUERTA = "r1bqkb1r/pppp1ppp/2n2n2/4N3/4P3/2N5/PPPP1PPP/R1BQKB1R b KQkq -"


def trozo(lineas):
    r = collections.defaultdict(lambda: [0, 0.0])
    n = 0
    for x in lineas:
        g = json.loads(x)
        t, dentro = chess.Board(), False
        for san in g["m"].split()[:HASTA]:
            epd = t.epd()
            dentro = dentro or epd == PUERTA
            try:
                m = t.parse_san(san)
            except ValueError:
                break
            if dentro:
                c = r[epd, m.uci()]
                c[0] += 1
                c[1] += g["p"]
            t.push(m)
        n += dentro
    return dict(r), n


def arbol():
    ls = (D / "jugadas.jsonl").read_text(encoding="utf-8").splitlines()
    total, n = collections.defaultdict(lambda: [0, 0.0]), 0
    with mp.Pool(4) as p:
        for r, k in p.imap_unordered(trozo, [ls[i:i + 1500] for i in range(0, len(ls), 1500)]):
            n += k
            for c, (a, b) in r.items():
                total[c][0] += a
                total[c][1] += b
    a = collections.defaultdict(dict)
    for (epd, u), (x, y) in total.items():
        a[epd][u] = (x, y)
    return dict(a), n


if __name__ == "__main__":
    import pickle
    a, n = arbol()
    (D / "arbol.pickle").write_bytes(pickle.dumps(a))
    # Al paquete solo van conteos: ni usuarios ni partidas. Una posición por línea: epd|jugada:partidas:puntos ...
    asset = Path(__file__).resolve().parent.parent / "app" / "assets" / "gente.txt"
    filas = []
    for epd, v in sorted(a.items()):
        if sum(x for x, _ in v.values()) >= 20:
            js = sorted(((u, x, y) for u, (x, y) in v.items() if x >= 5), key=lambda z: (-z[1], z[0]))
            if js:
                filas.append(epd + "|" + " ".join(f"{u}:{x}:{y:g}" for u, x, y in js))
    asset.write_text("\n".join(filas) + "\n", encoding="ascii", newline="\n")
    print(n, "partidas,", len(a), "posiciones;", sum(sum(x for x, _ in v.values()) >= 20 for v in a.values()), "con 20 o más")
