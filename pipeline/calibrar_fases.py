"""Cuánto cede por jugada, en cada fase, alguien de cierto Elo de Lichess.

Mide a los dos bandos de una muestra de partidas locales con el mismo criterio que la app (errores.dart):
puntos de % de victoria perdidos por jugada, separados en apertura, medio juego y final. Imprime la tabla
que usa app/lib/perfil.dart. Uso: calibrar_fases.py <stockfish> <salida.jsonl> [partidas por grupo] [ritmos]
"""
import collections, json, math, random, re, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import chess, chess.engine

RAIZ = Path(__file__).resolve().parent.parent
NODOS = 60_000
VALOR = {chess.KNIGHT: 3, chess.BISHOP: 3, chess.ROOK: 5, chess.QUEEN: 9}
_m = None


def victoria(cp):
    return 100 / (1 + math.exp(-0.00368208 * max(-1500, min(1500, cp))))


def fase(b, ply):
    n = sum(VALOR.get(p.piece_type, 0) for p in b.piece_map().values())
    return 2 if n <= 26 else 0 if ply < 20 else 1


def abrir(ruta):
    global _m
    _m = chess.engine.SimpleEngine.popen_uci(ruta)
    _m.configure({"Threads": 1, "Hash": 32})


def medir(g):
    b, evs, info = chess.Board(), [], []
    try:
        for s in g["m"]:
            evs.append(None if b.is_game_over() else _m.analyse(b, chess.engine.Limit(nodes=NODOS))["score"].white().score(mate_score=10000))
            info.append((fase(b, len(info)), b.turn))
            b.push_san(s)
    except Exception as e:
        return {"error": str(e)}
    fin = (0 if not b.is_checkmate() else (-10000 if b.turn else 10000)) if b.is_game_over() else _m.analyse(b, chess.engine.Limit(nodes=NODOS))["score"].white().score(mate_score=10000)
    evs.append(fin)
    r = {"w": [[0, 0] for _ in range(3)], "b": [[0, 0] for _ in range(3)]}
    for i, (f, blancas) in enumerate(info):
        a, d = victoria(evs[i]), victoria(evs[i + 1])
        c = r["w" if blancas else "b"][f]
        c[0] += max(0, a - d if blancas else d - a)
        c[1] += 1
    return {"ritmo": g["ritmo"], "w": [g["b"], r["w"]], "b": [g["n"], r["b"]]}


def leer():
    h = {}
    for l in open(RAIZ / "data/raw/tatancho_todas.pgn", encoding="utf-8"):
        if m := re.match(r'\[(\w+) "(.*)"\]', l):
            if m[1] == "Event":
                h = {}
            h[m[1]] = m[2]
        elif l.startswith("1. ") and h.get("Variant") == "Standard" and h.get("WhiteElo", "").isdigit() and h.get("BlackElo", "").isdigit():
            tc = re.match(r"(\d+)\+(\d+)", h.get("TimeControl", ""))
            if not tc:
                continue
            t = int(tc[1]) + 40 * int(tc[2])
            ms = [x for x in re.sub(r"\{[^}]*\}|\d+\.+|1-0|0-1|1/2-1/2|\*|[?!]", " ", l).split() if x]
            yield {"b": int(h["WhiteElo"]), "n": int(h["BlackElo"]), "ritmo": "bullet" if t < 180 else "blitz" if t < 480 else "lenta", "m": ms}
    for l in open(RAIZ / "data/raw/halloween/jugadas.jsonl", encoding="utf-8"):
        g = json.loads(l)
        if g.get("m") and g.get("b") and g.get("n"):
            yield {"b": g["b"], "n": g["n"], "ritmo": g["ritmo"], "m": g["m"].split()}


def main():
    motor, salida, por = sys.argv[1], Path(sys.argv[2]), int(sys.argv[3]) if len(sys.argv) > 3 else 60
    ritmos = sys.argv[4].split(",") if len(sys.argv) > 4 else ["bullet", "blitz"]
    grupos = collections.defaultdict(list)
    for g in leer():
        if len(g["m"]) >= 20 and g["ritmo"] in ritmos and abs(g["b"] - g["n"]) < 200:
            grupos[g["ritmo"], (g["b"] + g["n"]) // 200 * 100].append(g)
    azar = random.Random(11)
    muestra = [g for k in sorted(grupos) for g in azar.sample(grupos[k], min(por, len(grupos[k])))]
    azar.shuffle(muestra)
    print(len(muestra), "partidas", {k: min(por, len(v)) for k, v in sorted(grupos.items())}, flush=True)
    with ProcessPoolExecutor(4, initializer=abrir, initargs=(motor,)) as ex, open(salida, "w") as f:
        for i, r in enumerate(ex.map(medir, muestra, chunksize=2)):
            f.write(json.dumps(r) + "\n")
            if i % 20 == 0:
                f.flush(); print(i, flush=True)
    print("LISTO")


if __name__ == "__main__":
    main()
