"""Pide a Lichess las jugadas de las partidas Halloween de la muestra. De a una petición, como pide su API.

Solo negras entre --min y --max de Elo: son las respuestas que sirven para preparar el libro. Retoma donde iba.
"""
import argparse
import json
import time
import urllib.error
import urllib.request
from pathlib import Path

D = Path(__file__).resolve().parent.parent / "data" / "raw" / "halloween"


def ids(minimo, maximo):
    r = {}
    for linea in (D / "muestra.jsonl").open(encoding="utf-8"):
        for x in json.loads(linea)["halloween"]:
            # Partidas de bala corta no: ahí la respuesta es un reflejo, no una elección.
            base = str(x["TimeControl"]).split("+")[0]
            if "Four Knights" in x["Opening"] and minimo <= (x["BlackElo"] or 0) <= maximo and base.isdigit() and int(base) >= 60:
                r[x["Site"].rsplit("/", 1)[-1]] = 1
    return list(r)


def pedir(lote):
    for i in range(8):
        q = urllib.request.Request(
            "https://lichess.org/api/games/export/_ids?clocks=false&evals=false&opening=false", data=",".join(lote).encode(),
            headers={"Accept": "application/x-ndjson", "Content-Type": "text/plain", "User-Agent": "python-urllib"})
        try:
            with urllib.request.urlopen(q, timeout=120) as r:
                return [json.loads(x) for x in r.read().decode().splitlines() if x]
        except urllib.error.HTTPError as e:
            if e.code != 429 and e.code < 500:
                raise
            time.sleep(65)
        except OSError:
            time.sleep(10)
    raise OSError("Lichess no respondió")


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--min", type=int, default=1600)
    a.add_argument("--max", type=int, default=2500)
    a.add_argument("--lotes", type=int)
    a = a.parse_args()
    salida = D / "jugadas.jsonl"
    hechos = set()
    if salida.exists():
        buenas = []
        for x in salida.read_text(encoding="utf-8").splitlines():
            try:
                hechos.add(json.loads(x)["id"])
                buenas.append(x + "\n")
            except ValueError:
                pass
        salida.write_text("".join(buenas), encoding="utf-8")
    todos = ids(a.min, a.max)
    faltan = [x for x in todos if x not in hechos]
    print(f"{len(todos)} partidas, {len(faltan)} por pedir", flush=True)
    lotes = [faltan[i:i + 300] for i in range(0, len(faltan), 300)][:a.lotes]
    t0 = time.time()
    with salida.open("a", encoding="utf-8") as f:
        for i, lote in enumerate(lotes, 1):
            for g in pedir(lote):
                p = g["players"]
                gana = g.get("winner")
                f.write(json.dumps({"id": g["id"], "b": p["white"].get("rating"), "n": p["black"].get("rating"), "ritmo": g["speed"],
                                    "p": 1 if gana == "white" else 0 if gana == "black" else .5, "m": g["moves"]}) + "\n")
            f.flush()
            if i <= 2 or i % 10 == 0 or i == len(lotes):
                s = time.time() - t0
                print(f"{i}/{len(lotes)} · {s:.0f} s · faltan ~{s / i * (len(lotes) - i) / 60:.0f} min", flush=True)
    print("FIN")


if __name__ == "__main__":
    main()
