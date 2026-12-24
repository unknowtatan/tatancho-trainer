"""Elige los ejercicios de táctica y finales que viajan en la app.

Fuente: base abierta de Lichess (CC0), https://database.lichess.org/#puzzles
Lee el CSV por la entrada estándar y escribe app/assets/ejercicios.db:

    <csv descomprimido> | python pipeline/ejercicios.py

Se quedan los mejor valorados y más jugados, repartidos por tema y nivel. La elección es siempre la misma.
"""
import csv
import heapq
import sqlite3
import sys
import zlib
from collections import Counter
from pathlib import Path

import chess

SALIDA = Path(__file__).resolve().parent.parent / "app/assets/ejercicios.db"
POR_CASILLA = 150          # por tema y tramo de 100 puntos
TRAMOS = range(600, 2700, 100)

# Orden de prioridad: el primer tema que aparezca es el del ejercicio (de lo más específico a lo general).
TEMAS = [
    ("torres", "finales", ["rookEndgame", "queenRookEndgame"]),
    ("peones", "finales", ["pawnEndgame"]),
    ("damas", "finales", ["queenEndgame"]),
    ("menores", "finales", ["bishopEndgame", "knightEndgame"]),
    ("defensa", "tactica", ["defensiveMove"]),
    ("tranquila", "tactica", ["quietMove", "zugzwang", "intermezzo"]),
    ("descubierta", "tactica", ["discoveredAttack", "discoveredCheck", "doubleCheck"]),
    ("defensor", "tactica", ["capturingDefender", "deflection", "attraction", "interference", "clearance"]),
    ("mate", "tactica", ["mateIn1", "mateIn2", "mateIn3", "mateIn4", "mateIn5"]),
    ("sacrificio", "tactica", ["sacrifice"]),
    ("clavada", "tactica", ["pin", "skewer", "xRayAttack"]),
    ("horquilla", "tactica", ["fork"]),
    ("suelta", "tactica", ["hangingPiece", "trappedPiece"]),
    ("ataque", "tactica", ["kingsideAttack", "queensideAttack", "exposedKing", "attackingF2F7"]),
]


def tema_de(etiquetas):
    e = set(etiquetas)
    return next((t for t, _, claves in TEMAS if e.intersection(claves)), None)


def elegir(filas, por_casilla=POR_CASILLA):
    """De cada tema y tramo de nivel, los más jugados. A igual número decide el id, no el orden de llegada."""
    casillas, vistos = {}, 0
    for f in filas:
        vistos += 1
        rating, desv, popular, jugado = int(f[3]), int(f[4]), int(f[5]), int(f[6])
        tramo = rating // 100 * 100
        if popular < 90 or jugado < 500 or desv > 90 or tramo not in TRAMOS:
            continue
        jugadas = f[2].split()
        if len(jugadas) < 2 or len(jugadas) % 2 or len(jugadas) > 12:
            continue
        tema = tema_de(f[7].split())
        if tema is None:
            continue
        monton = casillas.setdefault((tema, tramo), [])
        dato = (jugado, zlib.crc32(f[0].encode()), f[0], f[1], f[2], rating, tema)
        (heapq.heappush if len(monton) < por_casilla else heapq.heappushpop)(monton, dato)
    return [d[2:] for c in casillas.values() for d in c], vistos


def valido(f):
    """La línea se puede jugar entera y, si es de mate, termina en mate."""
    _, fen, jugadas, _, tema = f
    b = chess.Board(fen)
    if not b.is_valid():
        return False
    for u in jugadas.split():
        m = chess.Move.from_uci(u)
        if m not in b.legal_moves:
            return False
        b.push(m)
    return tema != "mate" or b.is_checkmate()


def main():
    lector = csv.reader(line.decode("utf-8") for line in sys.stdin.buffer)
    if next(lector)[:4] != ["PuzzleId", "FEN", "Moves", "Rating"]:
        sys.exit("El CSV no tiene las columnas esperadas.")
    filas, vistos = elegir(lector)
    if vistos < 1_000_000 or not filas:
        sys.exit(f"Solo llegaron {vistos} ejercicios: la entrada está incompleta.")
    elegidos = len(filas)
    filas = [f for f in filas if valido(f)]
    if len(filas) < elegidos * 0.99:
        sys.exit(f"{elegidos - len(filas)} de {elegidos} ejercicios no son válidos: no se escribe nada.")
    print(f"{elegidos - len(filas)} descartados por no ser válidos")
    nueva = SALIDA.with_suffix(".nueva")
    nueva.unlink(missing_ok=True)
    db = sqlite3.connect(nueva)
    db.execute("CREATE TABLE exercises (id TEXT PRIMARY KEY, fen TEXT NOT NULL, moves TEXT NOT NULL, "
               "rating INTEGER NOT NULL, theme TEXT NOT NULL) WITHOUT ROWID")
    db.executemany("INSERT INTO exercises VALUES (?,?,?,?,?)", sorted(filas))
    db.execute("CREATE INDEX exercises_nivel ON exercises(theme, rating)")
    db.commit()
    db.execute("VACUUM")
    db.close()
    nueva.replace(SALIDA)
    # La app compara esta marca para saber si debe volver a copiar la colección.
    SALIDA.with_suffix(".txt").write_text(f"{zlib.crc32(SALIDA.read_bytes()):08x}\n", encoding="ascii")
    print(f"{vistos} leídos, {len(filas)} elegidos, {SALIDA.stat().st_size / 1e6:.1f} MB")
    for t, n in Counter(f[4] for f in filas).most_common():
        print(f"  {t}: {n}")


if __name__ == "__main__":
    main()
