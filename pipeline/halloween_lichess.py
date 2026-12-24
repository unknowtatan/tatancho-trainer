"""Saca las partidas Halloween del histórico público de Lichess sin bajarlo entero.

Lee por rangos solo las columnas necesarias de huggingface.co/datasets/Lichess/standard-chess-games (CC0) y guarda
únicamente las filas del Halloween en data/raw/halloween/. Si se corta, retoma donde iba. Los usuarios que salen
son públicos en Lichess, pero el resultado se queda en este equipo: data/raw no se sube al repositorio.

Uso: python pipeline/halloween_lichess.py [--cada 20] [--desde 7] [--max N]
"""
import argparse
import concurrent.futures as cf
import http.client
import io
import json
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

import pyarrow.compute as pc
import pyarrow.parquet as pq

SITIO = "https://huggingface.co/"
DATOS = "Lichess/standard-chess-games"
SALIDA = Path(__file__).resolve().parent.parent / "data" / "raw" / "halloween"
COLUMNAS = ["White", "Black", "Site", "Result", "WhiteElo", "BlackElo", "UTCDate", "TimeControl", "Event", "Opening"]
leidos = 0
candado = threading.Lock()


def pedir(url, rango=None, intentos=6):
    """GET con espera creciente. Devuelve (bytes, url final, cabeceras)."""
    global leidos
    for i in range(intentos):
        h = {"User-Agent": "python-urllib"}
        if rango:
            h["Range"] = f"bytes={rango[0]}-{rango[1]}"
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=60) as r:
                b = r.read()
                if rango and (r.status != 206 or len(b) != rango[1] - rango[0] + 1):
                    raise OSError("rango incompleto")
                with candado:
                    leidos += len(b)
                return b, r.geturl(), r.headers
        except urllib.error.HTTPError as e:
            if e.code in (401, 403, 404) or i == intentos - 1:
                raise
            time.sleep(max(int(e.headers.get("Retry-After") or 0), 2 ** i * (10 if e.code == 429 else 1)))
        except OSError:
            if i == intentos - 1:
                raise
            time.sleep(2 ** i)


local = threading.local()


def tramo(url, a, b, intentos=6):
    """Bytes [a, b) de una dirección final, reutilizando la conexión de cada hilo."""
    global leidos
    u = urllib.parse.urlsplit(url)
    for i in range(intentos):
        espera = 2 ** i
        try:
            c = getattr(local, "c", None)
            if c is None or c.host != u.hostname:
                c = local.c = http.client.HTTPSConnection(u.hostname, timeout=40)
            c.request("GET", f"{u.path}?{u.query}", headers={"Range": f"bytes={a}-{b - 1}", "User-Agent": "python"})
            r = c.getresponse()
            d = r.read()
            if r.status == 206 and len(d) == b - a:
                with candado:
                    leidos += len(d)
                return d
            if r.status in (401, 403):
                raise PermissionError("la dirección venció")
            if r.status == 429:
                espera = max(10 * espera, int(r.getheader("Retry-After") or 0))
        except (OSError, http.client.HTTPException) as e:
            if isinstance(e, PermissionError):
                raise
            local.c = None
        if i < intentos - 1:
            time.sleep(espera)
    raise OSError("no se pudo leer el tramo")


class Pedazos(io.RawIOBase):
    """Un archivo del que solo se tienen algunos tramos. Leer fuera de ellos es un error, no una descarga."""

    def __init__(self, tam):
        self.tam, self.p, self.t = tam, 0, {}

    def readable(self): return True
    def seekable(self): return True
    def tell(self): return self.p

    def seek(self, d, desde=0):
        self.p = d + (0 if desde == 0 else self.p if desde == 1 else self.tam)
        return self.p

    def read(self, n=-1):
        n = self.tam - self.p if n is None or n < 0 else min(n, self.tam - self.p)
        for a, b in self.t.items():
            if a <= self.p and self.p + n <= a + len(b):
                r = b[self.p - a:self.p - a + n]
                self.p += n
                return r
        raise OSError(f"tramo no pedido: {self.p}+{n}")


def listar():
    archivo = SALIDA / "archivos.json"
    if archivo.exists():
        return json.loads(archivo.read_text())
    r, url = [], f"{SITIO}api/datasets/{DATOS}/tree/main/data?recursive=true&limit=1000"
    while url:
        b, _, h = pedir(url)
        r += [(f["path"], f["size"]) for f in json.loads(b) if f["path"].endswith(".parquet")]
        sig = h.get("Link") or ""
        url = sig.split("<")[1].split(">")[0] if 'rel="next"' in sig else None
    r.sort()
    archivo.write_text(json.dumps(r))
    return r


def leer(ruta, tam, red):
    """Primero la apertura; las demás columnas solo de los bloques donde aparece."""
    b, url, _ = pedir(f"{SITIO}datasets/{DATOS}/resolve/main/{ruta}", (tam - 400_000, tam - 1))
    p = Pedazos(tam)
    p.t[tam - 400_000] = b
    n = int.from_bytes(b[-8:-4], "little") + 8
    if n > len(b):
        p.t[tam - n] = tramo(url, tam - n, tam)
    meta = pq.read_metadata(p)
    col = {meta.row_group(0).column(i).path_in_schema: i for i in range(meta.num_columns)}

    def zona(g, nombres):
        cs = [meta.row_group(g).column(col[x]) for x in nombres]
        a = min(c.dictionary_page_offset or c.data_page_offset for c in cs)
        return a, max((c.dictionary_page_offset or c.data_page_offset) + c.total_compressed_size for c in cs)

    def traer(gs, nombres):
        zs = [zona(g, nombres) for g in gs]
        for (a, _), d in zip(zs, red.map(lambda z: tramo(url, *z), zs)):
            p.t = {**p.t, a: d}

    def tabla(g, nombres):
        return pq.ParquetFile(p, metadata=meta, pre_buffer=False).read_row_group(g, columns=nombres, use_threads=False)

    fin = {k: v for k, v in p.t.items()}
    grupos = range(meta.num_row_groups)
    traer(grupos, ["Opening"])
    donde = {}
    for g in grupos:
        a, z = zona(g, ["Opening"])
        q = p.t
        p.t = {a: q[a]}
        si = pc.fill_null(pc.match_substring(tabla(g, ["Opening"]).column("Opening"), "Halloween"), False)
        p.t = q
        if ix := pc.indices_nonzero(si.combine_chunks()).to_pylist():
            donde[g] = ix
    p.t = fin
    r = []
    # De Event a TimeControl van seguidas y pesan poco: un solo tramo por bloque.
    traer(donde, COLUMNAS)
    for g, ix in donde.items():
        r += tabla(g, COLUMNAS).take(ix).to_pylist()
    return {"archivo": ruta, "partidas": meta.num_rows, "bloques": [len(donde), len(grupos)], "halloween": r}


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--cada", type=int, default=20)
    a.add_argument("--desde", type=int, default=7)
    a.add_argument("--max", type=int)
    a.add_argument("--hilos", type=int, default=4, help="archivos a la vez")
    a.add_argument("--conexiones", type=int, default=32)
    a = a.parse_args()
    SALIDA.mkdir(parents=True, exist_ok=True)
    salida = SALIDA / "muestra.jsonl"
    hechos = set()
    if salida.exists():
        buenas = []
        for linea in salida.read_text(encoding="utf-8").splitlines():
            try:
                hechos.add(json.loads(linea)["archivo"])
                buenas.append(linea + "\n")
            except ValueError:
                pass  # línea cortada: ese archivo se repite
        salida.write_text("".join(buenas), encoding="utf-8")
    todos = listar()
    faltan = [x for x in todos[a.desde % a.cada::a.cada] if x[0] not in hechos][:a.max]
    print(f"{len(todos)} archivos, {len(hechos)} hechos, {len(faltan)} por leer", flush=True)
    t0, fallos = time.time(), 0
    with cf.ThreadPoolExecutor(a.conexiones) as red, cf.ThreadPoolExecutor(a.hilos) as ex, salida.open("a", encoding="utf-8") as f:
        tareas = {ex.submit(leer, *x, red): x[0] for x in faltan}
        for i, t in enumerate(cf.as_completed(tareas), 1):
            try:
                r = t.result()
                f.write(json.dumps(r, ensure_ascii=False, default=str) + "\n")
                f.flush()
            except Exception as e:  # un archivo que falla se reporta y se puede repetir
                fallos += 1
                print("FALLO", tareas[t], repr(e)[:200], flush=True)
            if i % 25 == 0 or i <= 3 or i == len(faltan):
                s = time.time() - t0
                print(f"{i}/{len(faltan)} · {leidos / 1e9:.2f} GB · {s:.0f} s · faltan ~{s / i * (len(faltan) - i) / 60:.0f} min", flush=True)
    print("FIN, fallos:", fallos)


if __name__ == "__main__":
    main()
