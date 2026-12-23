"""Saca de tu PGN las partidas contra un usuario: python pipeline/extraer_rival.py USUARIO

Sirve para cuentas cerradas, que Lichess ya no entrega. El archivo se importa en la app, en
Rivales > (rival) > Sumar otra cuenta.
"""
import re
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
usuario = sys.argv[1]
texto = (RAIZ / "data/raw/tatancho_todas.pgn").read_text(encoding="utf-8")
partidas = [p for p in re.split(r"\n(?=\[Event )", texto)
            if re.search(rf'^\[(White|Black) "{re.escape(usuario)}"\]', p, re.M | re.I)]
destino = RAIZ / "data/salida" / f"{usuario}.pgn"
destino.write_text("\n".join(partidas), encoding="utf-8")
print(len(partidas), "partidas en", destino)
