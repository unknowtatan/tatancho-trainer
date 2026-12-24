"""Resume las últimas partidas clasificatorias propias para el perfil de la app: sin nombres de rivales.

Salida: app/assets/partidas.txt, una por línea: id, fecha, ritmo, bando, apertura, nombre, Elo propio, Elo rival, puntos.
"""
import re
from pathlib import Path

from tatancho_pipeline import familia

RAIZ, CUANTAS, YO = Path(__file__).resolve().parent.parent, 3000, "tatancho"


def ritmo(tc: str) -> str:
    m = re.match(r"(\d+)\+(\d+)$", tc)
    if not m:
        return ""
    t = int(m[1]) + 40 * int(m[2])
    return "bullet" if 30 <= t < 180 else "blitz" if 180 <= t < 480 else "rapid" if 480 <= t < 1500 else "classical" if t >= 1500 else ""


def leer(ruta: Path):
    h = {}
    for l in open(ruta, encoding="utf-8"):
        if m := re.match(r'\[(\w+) "(.*)"\]', l):
            if m[1] == "Event":
                h = {}
            h[m[1]] = m[2]
        elif l.startswith("1. ") and h.get("Variant") == "Standard" and h["Event"].lower().startswith("rated") and h.get("GameId"):
            w, r = h["White"].lower() == YO, h["Result"]
            v = ritmo(h.get("TimeControl", ""))
            if not v or not (h["WhiteElo"].isdigit() and h["BlackElo"].isdigit()) or r == "*":
                continue
            slug, nombre, _ = familia(h.get("Opening", ""))
            mio, suyo = (h["WhiteElo"], h["BlackElo"]) if w else (h["BlackElo"], h["WhiteElo"])
            yield h["GameId"], f'{h["UTCDate"]} {h["UTCTime"]}', v, "w" if w else "b", slug, nombre, mio, suyo, "0.5" if "/" in r else "1" if (r == "1-0") == w else "0"


def main() -> None:
    fs = sorted(set(leer(RAIZ / "data/raw/tatancho_todas.pgn")), key=lambda f: f[1])[-CUANTAS:]
    d = RAIZ / "app/assets/partidas.txt"
    d.write_text("\n".join("\t".join(f) for f in fs) + "\n", encoding="utf-8", newline="\n")
    print(len(fs), "partidas,", d.stat().st_size // 1024, "KB,", fs[0][1], "a", fs[-1][1])


if __name__ == "__main__":
    main()
