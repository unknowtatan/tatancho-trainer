"""Fase A de Tatancho Trainer: de los PGN a la base SQLite que va dentro de la app.

    python pipeline/tatancho_pipeline.py            # corrida completa
    python pipeline/tatancho_pipeline.py --max 500  # prueba rápida con pocas partidas

Pasos: leer y limpiar -> cruzar posiciones por EPD -> auditar con Stockfish -> clasificar -> exportar.
Los análisis quedan en data/cache_motor.sqlite: si se corta, la siguiente corrida sigue donde iba.
"""
from __future__ import annotations

import argparse
import collections
import hashlib
import json
import math
import multiprocessing as mp
import os
import re
import sqlite3
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

import chess
import chess.engine
import chess.polyglot
from dotenv import load_dotenv

sys.path.insert(0, str(Path(__file__).parent))
import estilo  # noqa: E402

RAIZ = Path(__file__).resolve().parent.parent
PLIES = 20            # 10 jugadas completas
PLIES_LECTURA = 30    # se leen 15: la continuación que se muestra y el árbol Halloween
MAESTROS = {"tal": "Tal, M", "marshall": "Marshall, Frank", "morphy": "Morphy, Paul"}
NOMBRE = {"tal": "Tal", "marshall": "Marshall", "morphy": "Morphy", "tatancho": "Tatancho"}

# Umbrales de clasificación, en puntos de probabilidad de victoria (0-100) y no en centipeones:
# perder 1 peón estando igualado importa mucho más que perderlo con +8.
SANA = 5.0            # hasta aquí la jugada es prácticamente tan buena como la mejor
ALERTA = 10.0         # desde aquí es un error objetivo
VIABLE_IDOLO = 9.0    # margen que se le concede a la iniciativa de un ídolo
PERDIDA = -600        # por debajo no hay compensación que entrenar
ATAQUE_IDOLO = 25     # índice mínimo para llamar "ultraataque" a una jugada


# ---------------------------------------------------------------- 1. lectura y limpieza

@dataclass
class Partida:
    source: str
    ref: str
    blancas: bool            # color del dueño del dataset
    puntos: float            # 1, 0.5 o 0 para el dueño
    opening: str
    pasos: list = field(default_factory=list)  # [(epd, uci)]
    corta: bool = False      # menos de 10 jugadas sin mate: solo cuenta para el Elo de rendimiento
    elo: tuple | None = None  # (ritmo, mi elo, elo del rival, fecha) si fue clasificatoria


CABECERA = re.compile(r'^\[(\w+) "(.*)"\]', re.M)
BASURA = re.compile(r"\{[^}]*\}|\$\d+|\d+\.(?:\.\.)?")


def trocear(ruta: Path) -> list[str]:
    datos = ruta.read_bytes()
    try:
        texto = datos.decode("utf-8-sig")
    except UnicodeDecodeError:
        texto = datos.decode("latin-1")
    return [t for t in re.split(r"(?:\A|\n)(?=\[Event )", texto.replace("\r", "")) if t.strip()]


def quitar_variantes(t: str) -> str:
    while True:
        n = re.sub(r"\([^()]*\)", " ", t)
        if n == t:
            return t
        t = n


CORTA = "corta sin mate (desconexión, reloj o abandono temprano)"


def elo_de(h: dict, blancas: bool):
    evento = h.get("Event", "").lower()
    ritmo = next((r for r in ("ultrabullet", "bullet", "blitz", "rapid", "classical") if r in evento), None)
    mio, rival = h.get("WhiteElo", ""), h.get("BlackElo", "")
    if "rated" not in evento or ritmo in (None, "ultrabullet") or not (mio.isdigit() and rival.isdigit()):
        return None
    if not blancas:
        mio, rival = rival, mio
    return ritmo, int(mio), int(rival), f"{h.get('UTCDate', '')} {h.get('UTCTime', '')}"


def leer_partida(arg: tuple[str, str]) -> Partida | str:
    """Devuelve la partida cortada, o el motivo por el que se descarta."""
    source, texto = arg
    h = dict(CABECERA.findall(texto))
    if h.get("Variant", "Standard") != "Standard" or "FEN" in h:
        return "variante o posición inicial distinta"
    if source == "tatancho":
        blancas = h.get("White", "").lower() == "tatancho"
        if not blancas and h.get("Black", "").lower() != "tatancho":
            return "no es de Tatancho"
        ref = h.get("Site", "")
    else:
        prefijo = MAESTROS[source]
        blancas = h.get("White", "").startswith(prefijo)
        if not blancas and not h.get("Black", "").startswith(prefijo):
            return "no es del ídolo"
        apellido = lambda n: n.split(",")[0].strip() or "NN"
        anio = h.get("Date", "????")[:4]
        ref = f"{apellido(h['White'])} – {apellido(h['Black'])}, {h.get('Site', '').strip()} {anio}"
    puntos = {"1-0": 1.0, "0-1": 0.0, "1/2-1/2": 0.5}.get(h.get("Result", "*"))
    if puntos is None:
        return "sin resultado"
    if not blancas:
        puntos = 1 - puntos
    fin = h.get("Termination", "Normal")
    if fin in ("Abandoned", "Unterminated", "Rules infraction"):
        return "abandonada o abortada"
    if source != "tatancho" and puntos < 1:
        return "el ídolo no ganó"

    cuerpo = texto[[m.end() for m in CABECERA.finditer(texto)][-1]:]
    sans = [s for s in BASURA.sub(" ", quitar_variantes(cuerpo)).split()
            if s not in ("1-0", "0-1", "1/2-1/2", "*", "...")]
    # Menos de 10 jugadas de cada lado solo vale si hubo mate: lo demás es desconexión o reloj.
    if not sans:
        return "sin jugadas"
    p = Partida(source, ref, blancas, puntos, h.get("Opening", ""))
    if len(sans) < PLIES and not sans[-1].endswith("#"):
        if source != "tatancho":
            return CORTA
        p.corta = True
    if source == "tatancho":
        p.elo = elo_de(h, blancas)
    b = chess.Board()
    for s in sans[:PLIES_LECTURA]:
        try:
            m = b.parse_san(s)
        except ValueError:
            return "jugada ilegible"
        p.pasos.append((b.epd(), m.uci()))
        b.push(m)
    return p


# ---------------------------------------------------------------- 2. cruce por posición

@dataclass
class Nodo:
    ply: int
    ruta: tuple
    victorias: collections.Counter = field(default_factory=collections.Counter)  # source -> n
    turno_propio: set = field(default_factory=set)   # orígenes a los que les toca mover aquí
    aperturas: collections.Counter = field(default_factory=collections.Counter)
    # (source, uci) -> [victorias, partidas, puntos, referencia, continuación]
    jugadas: dict = field(default_factory=dict)


def cruzar(partidas: list[Partida]) -> dict[str, Nodo]:
    nodos: dict[str, Nodo] = {}
    for p in partidas:
        vistos, ruta = set(), ()
        for ply, (epd, uci) in enumerate(p.pasos[:PLIES]):
            n = nodos.get(epd)
            if n is None or (ply, len(ruta)) < (n.ply, len(n.ruta)):
                if n is None:
                    n = nodos[epd] = Nodo(ply, ruta)
                else:
                    n.ply, n.ruta = ply, ruta
            gano = p.puntos == 1
            if epd not in vistos:
                vistos.add(epd)
                if gano:
                    n.victorias[p.source] += 1
                if p.opening:
                    n.aperturas[familia(p.opening)] += 1
            propio = (ply % 2 == 0) == p.blancas
            origen = p.source if propio else ("rival" if p.source == "tatancho" else None)
            if origen:
                if propio and gano:
                    n.turno_propio.add(p.source)
                j = n.jugadas.setdefault((origen, uci), [0, 0, 0.0, "", ""])
                j[0] += gano
                j[1] += 1
                j[2] += p.puntos
                if gano:  # referencia: la victoria más reciente con esta jugada
                    j[3] = p.ref
                    j[4] = " ".join(u for _, u in p.pasos[ply + 1:ply + 5])
            ruta += (uci,)
    return nodos


NUCLEO = [  # (texto en el nombre de Lichess, slug, nombre visible)
    ("Halloween", "halloween", "Gambito Halloween"),
    ("French Defense: Chigorin", "chigorin", "Chigorin (Francesa)"),
    ("King's Gambit", "gambito-de-rey", "Gambito de Rey"),
    ("Blackmar", "blackmar-diemer", "Blackmar-Diemer"),
    ("Grand Prix", "grand-prix", "Grand Prix"),
    ("McDonnell Attack", "grand-prix", "Grand Prix"),
]


# Nombres en español. Mantener igual que _espanol en app/lib/ajedrez.dart.
ESPANOL = {
    "French Defense": "Defensa Francesa",
    "Sicilian Defense": "Defensa Siciliana",
    "Three Knights Opening": "Tres Caballos",
    "Four Knights Game": "Cuatro Caballos",
    "Queen's Gambit": "Gambito de Dama",
    "Caro-Kann Defense": "Caro-Kann",
    "Indian Defense": "Defensa India",
    "Ruy Lopez": "Ruy López",
    "Philidor Defense": "Defensa Philidor",
    "English Opening": "Apertura Inglesa",
    "Petrov's Defense": "Defensa Petrov",
    "Italian Game": "Italiana",
    "Grünfeld Defense": "Grünfeld",
    "Scotch Game": "Escocesa",
    "Modern Defense": "Defensa Moderna",
    "Slav Defense": "Defensa Eslava",
    "King's Indian Defense": "India de Rey",
    "Owen Defense": "Defensa Owen",
    "Nimzo-Indian Defense": "Nimzoindia",
    "Queen's Pawn Game": "Peón de Dama",
    "Pirc Defense": "Defensa Pirc",
    "King's Pawn Game": "Peón de Rey",
    "Scandinavian Defense": "Escandinava",
    "Queen's Indian Defense": "India de Dama",
    "Dutch Defense": "Defensa Holandesa",
    "Benoni Defense": "Benoni",
    "Alekhine Defense": "Defensa Alekhine",
    "Vienna Game": "Vienesa",
    "Bishop's Opening": "Apertura de Alfil",
    "Zukertort Opening": "Apertura Zukertort",
    "King's Knight Opening": "Caballo de Rey",
    "Nimzowitsch Defense": "Defensa Nimzowitsch",
    "Semi-Slav Defense": "Semieslava",
    "Tarrasch Defense": "Defensa Tarrasch",
    "King's Indian Attack": "Ataque Indio de Rey",
    "Réti Opening": "Apertura Réti",
    "Bird Opening": "Apertura Bird",
    "Evans Gambit": "Gambito Evans",
    "Danish Gambit": "Gambito Danés",
    "Hungarian Opening": "Apertura Húngara",
    "Nimzo-Larsen Attack": "Ataque Nimzo-Larsen",
    "Ponziani Opening": "Ponziani",
    "Bogo-Indian Defense": "Bogoindia",
    "Englund Gambit": "Gambito Englund",
    "Benko Gambit": "Gambito Benko",
    "Catalan Opening": "Catalana",
    "London System": "Sistema Londres",
    "Trompowsky Attack": "Trompowsky",
    "Center Game": "Apertura del Centro",
    "Latvian Gambit": "Gambito Letón",
    "Elephant Gambit": "Gambito Elefante",
    "Rapport-Jobava System": "Rapport-Jobava",
    "Van't Kruijs Opening": "Van't Kruijs",
    "Polish Opening": "Apertura Polaca",
}


def familia(nombre: str) -> tuple[str, str, int]:
    for clave, slug, visible in NUCLEO:
        if clave in nombre:
            return slug, visible, 1
    base = re.split(r"[:,]", nombre)[0].replace(" Accepted", "").replace(" Declined", "").strip()
    return re.sub(r"[^a-z0-9]+", "-", base.lower()).strip("-") or "otras", ESPANOL.get(base, base) or "Otras", 0


def apertura_de(nodos: dict[str, Nodo], ruta: tuple) -> tuple[str, str, int]:
    """Familia de una posición: la suya, o la de la última posición conocida del camino.

    Los PGN históricos no traen nombre de apertura; heredan el de las partidas de Lichess.
    """
    b, mejor = chess.Board(), ("otras", "Otras", 0)
    for u in ("",) + ruta:
        if u:
            b.push_uci(u)
        n = nodos.get(b.epd())
        if n and n.aperturas:
            mejor = n.aperturas.most_common(1)[0][0]
    return mejor


# ---------------------------------------------------------------- 3. Stockfish

_motor = None
_cfg: dict = {}


def _abrir_motor(cfg: dict) -> None:
    global _motor, _cfg
    _cfg = cfg
    _motor = chess.engine.SimpleEngine.popen_uci(cfg["ruta"])
    _motor.configure({"Threads": 1, "Hash": 64})


def _analizar(tarea: tuple[str, tuple]) -> tuple[str, tuple, dict]:
    """MultiPV de la posición, más una pasada sobre las jugadas históricas que no salieron en él."""
    epd, extras = tarea
    b = chess.Board(epd + " 0 1")
    lim = chess.engine.Limit(nodes=_cfg["nodos"], depth=_cfg["profundidad"], time=_cfg["segundos"])

    def pasada(**kw):
        lineas = _motor.analyse(b, lim, game=object(), **kw)
        return [{"uci": i["pv"][0].uci(), "cp": i["score"].relative.score(mate_score=10000),
                 "pv": " ".join(m.uci() for m in i["pv"][:8]), "depth": i.get("depth", 0)} for i in lineas if i.get("pv")]

    lineas = pasada(multipv=_cfg["multipv"])
    faltan = [chess.Move.from_uci(u) for u in extras if u not in {x["uci"] for x in lineas}]
    if faltan:
        lineas += pasada(multipv=len(faltan), root_moves=faltan)
    return epd, extras, {"lineas": lineas, "depth": lineas[0]["depth"] if lineas else 0}


def _nombre_motor() -> str:
    return _motor.id.get("name", "desconocido")


class Auditor:
    def __init__(self, cfg: dict, cache: Path):
        self.cfg = cfg
        self.db = sqlite3.connect(cache)
        self.db.execute("CREATE TABLE IF NOT EXISTS cache (k TEXT PRIMARY KEY, v TEXT)")
        self.pool = mp.Pool(cfg["procesos"], _abrir_motor, (cfg,))
        self.motor = Path(cfg["ruta"]).stem

    def clave(self, epd, extras):
        c = self.cfg
        return "|".join(map(str, (self.motor, c["multipv"], c["nodos"], c["profundidad"], c["segundos"],
                                  epd, " ".join(extras))))

    def correr(self, tareas: dict[str, set]) -> dict[str, dict]:
        res, faltan = {}, []
        for epd, ex in tareas.items():
            t = (epd, tuple(sorted(ex)))
            f = self.db.execute("SELECT v FROM cache WHERE k=?", (self.clave(*t),)).fetchone()
            if f:
                res[epd] = json.loads(f[0])
            else:
                faltan.append(t)
        print(f"  Stockfish: {len(tareas)} posiciones, {len(res)} en caché, {len(faltan)} por analizar",
              flush=True)
        t0 = time.time()
        for i, (epd, ex, r) in enumerate(self.pool.imap_unordered(_analizar, faltan), 1):
            res[epd] = r
            self.db.execute("INSERT OR REPLACE INTO cache VALUES (?,?)", (self.clave(epd, ex), json.dumps(r)))
            if i % 250 == 0 or i == len(faltan):
                self.db.commit()
                v = i / (time.time() - t0)
                print(f"    {i}/{len(faltan)}  {v:.1f} pos/s  faltan {(len(faltan)-i)/v/60:.1f} min", flush=True)
        self.db.commit()
        # El índice de ataque se calcula aquí y no se guarda en caché: así se puede ajustar sin
        # volver a gastar minutos de Stockfish.
        for epd, r in res.items():
            b = chess.Board(epd + " 0 1")
            for x in r["lineas"]:
                x["attack"] = estilo.indice_ataque(b, chess.Move.from_uci(x["uci"]))
        return res

    def nombre(self) -> str:
        return self.pool.apply(_nombre_motor)

    def cerrar(self):
        # python-chess deja vivo el hilo de cada motor y join() no volvería nunca. Al terminar los
        # procesos se les cierra la entrada a los Stockfish, y ellos salen solos.
        self.pool.terminate()
        self.pool.join()
        self.db.close()


def victoria(cp: int) -> float:
    """Centipeones -> % de victoria esperado (fórmula pública de Lichess)."""
    return 50 + 50 * (2 / (1 + math.exp(-0.00368208 * max(-1500, min(1500, cp)))) - 1)


# ---------------------------------------------------------------- 4. clasificación y textos

def san(b: chess.Board, uci: str) -> str:
    return b.san(chess.Move.from_uci(uci)).translate(str.maketrans("KQRBN", "RDTAC"))


def eval_txt(cp: int) -> str:
    if abs(cp) > 9000:
        n = 10000 - abs(cp)  # UCI ya cuenta jugadas completas
        return f"mate en {max(1, n)}" if cp > 0 else f"recibe mate en {max(1, n)}"
    return f"{cp/100:+.1f}".replace(".", ",")


def idea(b: chess.Board, uci: str) -> str:
    """Una frase corta con la idea, sacada de lo que la jugada hace en el tablero."""
    m = chess.Move.from_uci(uci)
    r = estilo.rasgos(b, m)
    if r["mate"]:
        return "es mate"
    partes = []
    if r["sacrificio"] >= 2:
        partes.append("ofrece material a cambio de iniciativa")
    elif r["sacrificio"] >= 1:
        partes.append("ofrece un peón por tiempo y líneas abiertas")
    if r["jaque"]:
        partes.append("da jaque y no suelta la iniciativa")
    if r["presion"] >= 2:
        partes.append("suma atacantes contra el rey")
    if r["desarrollo"]:
        partes.append("desarrolla una pieza nueva")
    if r["enroque"]:
        partes.append("pone el rey a salvo y activa la torre")
    if r["avance"] and not r["captura"] and not r["sacrificio"]:
        partes.append("gana espacio para el ataque")
    if r["captura"] and not partes:
        partes.append("captura y abre líneas")
    return " y ".join(partes[:2]) or "mejora la coordinación antes de atacar"


def ident(*partes) -> str:
    return hashlib.sha1("|".join(partes).encode()).hexdigest()[:16]


def clasificar(nodos, analisis, frec_min):
    """Primera vuelta: doradas, alertas e ídolos. Las refutaciones salen después, de las alertas."""
    lecciones, alertas = [], []
    for epd, a in analisis.items():
        n, b = nodos[epd], chess.Board(epd + " 0 1")
        lin = {x["uci"]: x for x in a["lineas"]}
        orden = a["lineas"]
        mejor = max(orden, key=lambda x: x["cp"])
        v0 = victoria(mejor["cp"])
        perdida = lambda u: max(0.0, v0 - victoria(lin[u]["cp"]))
        sanas = [u for u in lin if perdida(u) <= SANA]
        # La jugada que se enseña: entre las sanas, la de más ataque descontando lo que cede.
        de_ataque = max(sanas, key=lambda u: lin[u]["attack"] - 4 * perdida(u))
        nucleo = apertura_de(nodos, n.ruta)[2]
        base = dict(epd=epd, engine_uci=mejor["uci"], is_bridge=int(es_puente(n)))

        mias = [(u, j) for (s, u), j in n.jugadas.items() if s == "tatancho" and j[0] >= frec_min and u in lin]
        for u, j in mias:
            cp, per = lin[u]["cp"], perdida(u)
            rend = f"{100*j[2]/j[1]:.0f}%"
            com = dict(base, source="tatancho", master_ref=j[3], played_uci=u, cp_played=cp, win_loss=per,
                       frequency=j[0], score=j[2] / j[1])
            cede = estilo.rasgos(b, chess.Move.from_uci(u))["sacrificio"]
            compensada = cede >= 1 and per <= ALERTA and cp >= -100
            # Dentro de tus gambitos la posición ya parte en desventaja: ahí se juzga la jugada, no la
            # evaluación, porque lo que hay que aprender es la mejor forma de seguir atacando.
            if (per <= SANA and cp >= (PERDIDA if nucleo else -60)) or compensada:
                if n.ply < 6:
                    continue  # las primeras jugadas de memoria no enseñan nada
                lecciones.append(dict(
                    com, mode="mejorar", kind="dorada", solution_uci=u, cp_solution=cp,
                    attack=lin[u]["attack"], accepted=sorted(set(sanas) | {u}),
                    continuation=" ".join(lin[u]["pv"].split()[1:5]),
                    explanation=f"{san(b, u)} {idea(b, u)}. Tu línea: {j[0]} victorias, rinde {rend}; "
                                f"Stockfish la ve {eval_txt(cp)}.",
                    priority=math.log2(1 + j[0]) * 5 + lin[u]["attack"] * .6 + nucleo * 25
                    + base["is_bridge"] * 10))
            elif per >= ALERTA:
                s = de_ataque
                l = dict(
                    com, mode="mejorar", kind="alerta", solution_uci=s, cp_solution=lin[s]["cp"],
                    attack=lin[s]["attack"], accepted=sanas,
                    continuation=" ".join(lin[s]["pv"].split()[1:5]),
                    explanation=f"{san(b, s)} {idea(b, s)} ({eval_txt(lin[s]['cp'])}, Stockfish). Sueles jugar "
                                f"{san(b, u)}: te rinde {rend} en {j[1]} partidas, pero queda en {eval_txt(cp)}."
                                + (" Guárdala como sorpresa." if cede and nucleo and j[2] / j[1] >= .5 else ""),
                    priority=math.log2(1 + j[1]) * 8 + per + nucleo * 10)
                lecciones.append(l)
                alertas.append(l)

        for s in MAESTROS:
            for (o, u), j in n.jugadas.items():
                if o != s or u not in lin or n.ply < 4:
                    continue
                cp, per, atq = lin[u]["cp"], perdida(u), lin[u]["attack"]
                if per > VIABLE_IDOLO or atq < ATAQUE_IDOLO:
                    continue
                distinta = u != mejor["uci"]
                txt = f"{san(b, u)} {idea(b, u)}: así ganó {NOMBRE[s]} ({eval_txt(cp)} según Stockfish)."
                propia = max(((v, k[1]) for k, v in n.jugadas.items() if k[0] == "tatancho" and v[0]),
                             default=None, key=lambda t: t[0][0])
                if base["is_bridge"] and propia:
                    txt += (" Tú también la juegas." if propia[1] == u
                            else f" Tú sueles jugar {san(b, propia[1])}.")
                elif distinta:
                    txt += f" Stockfish prefiere {san(b, mejor['uci'])}."
                lecciones.append(dict(
                    base, mode="idolos", kind="idolo", source=s, master_ref=j[3], played_uci=u, solution_uci=u,
                    cp_solution=cp, cp_played=cp, win_loss=per, attack=atq, accepted=[u],
                    continuation=j[4], frequency=j[0], score=None, explanation=txt,
                    priority=atq * .8 + distinta * 12 + base["is_bridge"] * 20 + nucleo * 15
                    + 3 * math.log2(1 + j[0]) - (20 if propia and propia[1] == u else 0)))
    return lecciones, alertas


def es_puente(n: Nodo) -> bool:
    return n.ply >= 4 and n.victorias["tatancho"] > 0 and any(n.victorias[s] for s in MAESTROS)


def refutaciones(nodos, alertas, analisis):
    """Le toca al rival: hay que castigar la trampa que Tatancho suele jugar."""
    out, hechas = [], set()
    for al in alertas:
        b = chess.Board(al["epd"] + " 0 1")
        trampa = san(b, al["played_uci"])
        b.push_uci(al["played_uci"])
        epd = b.epd()
        a = analisis.get(epd)
        if epd in hechas or not a or not a["lineas"]:
            continue
        hechas.add(epd)
        lin = {x["uci"]: x for x in a["lineas"]}
        mejor = max(a["lineas"], key=lambda x: x["cp"])
        buenas = [u for u in lin if victoria(mejor["cp"]) - victoria(lin[u]["cp"]) <= 3]
        if len(buenas) == len(lin) and len(lin) >= 3:
            continue  # si cualquier respuesta sirve, no hay nada que encontrar
        s, n = mejor["uci"], nodos.get(epd)
        rivales = {u: j for (o, u), j in (n.jugadas.items() if n else ()) if o == "rival"}
        total = sum(j[1] for j in rivales.values())
        vieron = sum(rivales[u][1] for u in buenas if u in rivales)
        out.append(dict(
            al, epd=epd, mode="refutacion", kind="refutacion", solution_uci=s, accepted=buenas,
            engine_uci=s, cp_solution=mejor["cp"], attack=lin[s]["attack"], is_bridge=0,
            continuation=" ".join(mejor["pv"].split()[1:5]), extra_ruta=al["played_uci"], previa=al["epd"],
            explanation=f"Contra tu {trampa}, {san(b, s)} {idea(b, s)} ({eval_txt(mejor['cp'])} para el rival)."
                        + (f" La encontró el {100*vieron/total:.0f}% de tus {total} rivales." if total else ""),
            # Enseña más la defensa que tus rivales no encuentran.
            priority=al["priority"] + (30 * (1 - vieron / total) if total else 0)))
    return out


# ---------------------------------------------------------------- 4b. ramas maestras

@dataclass(frozen=True)
class Rama:
    slug: str
    nombre: str
    previas: tuple        # jugadas hasta donde empieza la rama
    firma: str            # la jugada que la define
    hasta: int            # media jugada máxima en la que puede aparecer la firma


# Las líneas de blancas que Tatancho quiere dominar. Para sumar otra basta una fila más.
RAMAS = [
    Rama("halloween", "Gambito Halloween", ("e2e4", "e7e5", "g1f3", "b8c6", "b1c3", "g8f6"), "f3e5", 6),
    Rama("chigorin", "Chigorin (Francesa)", ("e2e4", "e7e6"), "d1e2", 2),
    Rama("grand-prix", "Grand Prix", ("e2e4", "c7c5"), "f2f4", 8),  # 2.f4 o 2.Cc3 y f4 después
    # También llega por 1.e4 d5 2.d4: la raíz se busca por posición, no por orden de jugadas.
    Rama("blackmar-diemer", "Blackmar-Diemer", ("d2d4", "d7d5", "e2e4"), "f2f3", 8),
]
CEDE_RAMA = 70        # centipeones que puede ceder una jugada frente a la mejor de su misma posición
MIN_MIAS, MIN_RIVAL = 4, 6


def riesgo(cp: int) -> str:
    """Etiqueta objetiva, siempre visible. Mantener igual que riesgo() en app/lib/ajedrez.dart."""
    return "sano" if cp >= -60 else "calculado" if cp >= -150 else "alto" if cp >= -250 else "extremo"


def en_rama(p, r: Rama) -> int | None:
    """Media jugada donde la partida entra en la rama, o None."""
    if p.source != "tatancho" or not p.blancas:
        return None
    b = chess.Board()
    for u in r.previas:
        b.push_uci(u)
    raiz = b.epd()
    i = next((i for i, (e, _) in enumerate(p.pasos[:r.hasta + 3]) if e == raiz), None)
    return None if i is None or r.firma not in [u for _, u in p.pasos[i + i % 2:r.hasta + 3:2]] else i


def arbol_rama(partidas, r: Rama):
    """Árbol de 15 jugadas de tus partidas con blancas en la rama, ganadas o no."""
    b = chess.Board()
    for u in r.previas:
        b.push_uci(u)
    raiz, arbol, suyas = b.epd(), {}, []
    for p in partidas:
        i = en_rama(p, r)
        if i is None:
            continue
        suyas.append(p)
        ruta, vistos = tuple(u for _, u in p.pasos[:i]), set()
        for ply, (epd, uci) in enumerate(p.pasos[i:], i):
            n = arbol.setdefault(epd, Nodo(ply, ruta))
            if epd not in vistos:
                vistos.add(epd)
                n.victorias["tatancho"] += p.puntos == 1
                n.aperturas[(r.slug, r.nombre, 1)] += 1
            j = n.jugadas.setdefault(("tatancho" if ply % 2 == 0 else "rival", uci), [0, 0, 0.0, "", ""])
            j[0] += p.puntos == 1
            j[1] += 1
            j[2] += p.puntos
            if p.puntos == 1:
                j[3] = p.ref
            ruta += (uci,)
    return arbol, len(suyas), sum(p.puntos for p in suyas) / max(1, len(suyas)), raiz


def tareas_rama(arbol):
    t = {}
    for epd, n in arbol.items():
        minimo = MIN_MIAS if n.ply % 2 == 0 else MIN_RIVAL
        if n.ply >= 3 and sum(j[1] for j in n.jugadas.values()) >= minimo:
            t[epd] = {u for (_, u), j in n.jugadas.items() if j[1] >= minimo}
    return t


def lecciones_rama(r: Rama, rama, media, antes, analisis):
    """Dos verdades por posición: la jugada práctica (tu rendimiento) y la fría (Stockfish).

    Una jugada es buena si cede poco frente a la mejor de su propia posición: un gambito puede partir
    cerca de -2 y un corte absoluto borraría justo lo que hay que aprender.
    """
    out = []
    ajustado = lambda j: (j[2] + 10 * media) / (j[1] + 10)
    for epd, a in analisis.items():
        n, b, lin = rama[epd], chess.Board(epd + " 0 1"), {x["uci"]: x for x in a["lineas"]}
        if not lin:
            continue
        mejor = max(a["lineas"], key=lambda x: x["cp"])
        per = lambda u: max(0.0, victoria(mejor["cp"]) - victoria(lin[u]["cp"]))
        buenas = [u for u in lin if mejor["cp"] - lin[u]["cp"] <= CEDE_RAMA or per(u) <= SANA]
        jug = {u: j for (_, u), j in n.jugadas.items()}
        total = sum(j[1] for j in jug.values())
        base = dict(epd=epd, kind="maestro", source="tatancho", engine_uci=mejor["uci"], is_bridge=0,
                    accepted=buenas, frequency=total, apertura=r.slug, apertura_nombre=r.nombre)
        if n.ply % 2 == 0:
            if mejor["cp"] < PERDIDA:
                continue
            mias = {u: j for u, j in jug.items() if u in lin and j[1] >= MIN_MIAS}
            usual = max(jug, key=lambda u: jug[u][1])
            rinde = sum(j[2] for j in jug.values()) / total
            if epd == antes:
                s = r.firma
                base["accepted"] = [s]
            else:
                # Una jugada que ya te va mal no se enseña como «práctica» si hay otra igual de buena.
                practicas = [u for u in buenas if u in mias and (len(buenas) == 1 or ajustado(mias[u]) >= media - .12)]
                s = (max(practicas, key=lambda u: ajustado(mias[u])) if practicas
                     else max(buenas, key=lambda u: lin[u]["attack"] - 4 * per(u)))
                # Si cualquier jugada sirve y ya te va bien, no hay nada que entrenar.
                if len(buenas) == len(lin) and len(lin) >= 4 and rinde >= media:
                    continue
            cp = lin[s]["cp"]
            txt = f"{san(b, s)} {idea(b, s)}. "
            txt += (f"Práctica: rindes {100*mias[s][2]/mias[s][1]:.0f}% en {mias[s][1]} partidas. "
                    if s in mias else f"Aún no la juegas; aquí rindes {100*rinde:.0f}%. ")
            txt += f"Stockfish: {eval_txt(cp)}, riesgo {riesgo(cp)}"
            txt += "." if s == mejor["uci"] else f"; en frío prefiere {san(b, mejor['uci'])} ({eval_txt(mejor['cp'])})."
            tira = usual in lin and usual not in buenas and per(usual) >= ALERTA and epd != antes
            if tira:
                txt += f" {san(b, usual)}, tu habitual, " + (
                    "suelta la compensación" if lin[usual]["cp"] < -150 else "cede demasiado") + f" ({eval_txt(lin[usual]['cp'])})."
            jugada = usual if usual in lin else None
            # Primero lo que más se repite y menos rinde.
            debil = max(0.0, media - (rinde * total + 10 * media) / (total + 10))
            out.append(dict(
                base, mode="mejorar", master_ref=jug[s][3] if s in jug else "", played_uci=jugada,
                solution_uci=s, cp_solution=cp, cp_played=lin[jugada]["cp"] if jugada else None,
                win_loss=per(jugada) if jugada else 0, attack=lin[s]["attack"], score=rinde,
                continuation=" ".join(lin[s]["pv"].split()[1:5]), explanation=txt,
                priority=60 + 6 * math.log2(total) + 300 * debil + (20 if tira else 0)))
        else:
            frias = [u for u in lin if per(u) <= 3]
            if len(frias) == len(lin):
                continue
            s = mejor["uci"]
            vieron = sum(jug[u][1] for u in frias if u in jug)
            contra = sum(jug[u][2] for u in frias if u in jug)
            txt = (f"Refutación fría: {san(b, s)} {idea(b, s)} ({eval_txt(mejor['cp'])} para el rival). "
                   f"La encontró el {100*vieron/total:.0f}% en {total} partidas"
                   + (f"; ahí rindes {100*contra/vieron:.0f}%." if vieron else "."))
            out.append(dict(
                base, mode="refutacion", accepted=frias, master_ref="", played_uci=None, solution_uci=s,
                cp_solution=mejor["cp"], cp_played=None, win_loss=0, attack=lin[s]["attack"], score=None,
                continuation=" ".join(mejor["pv"].split()[1:5]), explanation=txt,
                priority=45 + 6 * math.log2(total)))
    return out


# ---------------------------------------------------------------- 5. exportación

def exportar(destino: Path, nodos, analisis, lecciones, cfg):
    tmp = destino.with_suffix(".tmp")
    tmp.unlink(missing_ok=True)
    db = sqlite3.connect(tmp)
    db.executescript((Path(__file__).parent / "esquema.sql").read_text(encoding="utf-8"))
    pid = lambda epd: ident("pos", epd)
    aperturas = {}

    def abrir(ruta):
        slug, nombre, nucleo = apertura_de(nodos, ruta)
        if slug not in aperturas:
            aperturas[slug] = 1
            db.execute("INSERT INTO openings VALUES (?,?,?)", (slug, nombre, nucleo))
        return slug

    def abrir_slug(l, ruta):
        if "apertura" not in l:
            return abrir(ruta)
        db.execute("INSERT OR IGNORE INTO openings VALUES (?,?,1)", (l["apertura"], l["apertura_nombre"]))
        aperturas[l["apertura"]] = 1
        return l["apertura"]

    # Se exportan las posiciones analizadas y las que ya jugaste 3+ veces: de estas últimas saca la
    # app las respuestas típicas de tus rivales cuando profundiza una línea.
    ultimas = {}
    for l in lecciones:
        ultimas[l["epd"]] = l
    exportadas = [e for e in set(analisis) | set(nodos) | set(ultimas)
                  if e in analisis or e in ultimas or sum(j[1] for (s, _), j in nodos[e].jugadas.items()
                                                          if s in ("tatancho", "rival")) >= 3]
    for epd in exportadas:
        n, a, b = nodos.get(epd), analisis.get(epd), chess.Board(epd + " 0 1")
        if n is None:
            l = ultimas.get(epd)
            if l is None:
                continue
            ruta = nodos[l["previa"]].ruta + (l["extra_ruta"],)
            n = Nodo(len(ruta), ruta)
        db.execute("INSERT INTO positions VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", (
            pid(epd), epd, f"{chess.polyglot.zobrist_hash(b):016x}", "w" if b.turn else "b", n.ply,
            abrir(n.ruta), n.victorias["tatancho"], sum(n.victorias[s] for s in MAESTROS), int(es_puente(n)),
            cfg["motor"] if a else None, cfg["nodos"] if a else None, a["depth"] if a else None))
        for i, x in enumerate(sorted(a["lineas"], key=lambda x: -x["cp"]) if a else (), 1):
            db.execute("INSERT OR IGNORE INTO engine_lines VALUES (?,?,?,?,?,?)",
                       (pid(epd), i, x["uci"], x["cp"], x["attack"], x["pv"]))
        for (s, u), j in n.jugadas.items():
            mio = s in ("tatancho", "rival")
            db.execute("INSERT INTO moves VALUES (?,?,?,?,?,?,?)",
                       (pid(epd), s, u, j[0], j[1], round(j[2] / j[1], 4) if mio else None, j[3]))
    for l in lecciones:
        n = nodos.get(l["epd"])
        ruta = n.ruta if n else nodos[l["previa"]].ruta + (l["extra_ruta"],)
        db.execute(
            "INSERT OR IGNORE INTO lessons (id,mode,kind,source,master_ref,position_id,opening_id,lead,"
            "played_uci,solution_uci,accepted,engine_uci,cp_solution,cp_played,win_loss,attack,frequency,score,"
            "is_bridge,continuation,explanation,priority) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
            (ident(l["kind"], l["source"], l["epd"], l["played_uci"] or l["solution_uci"]), l["mode"], l["kind"], l["source"],
             l["master_ref"], pid(l["epd"]), abrir_slug(l, ruta), " ".join(ruta), l["played_uci"], l["solution_uci"],
             " ".join(l["accepted"]), l["engine_uci"], l["cp_solution"], l["cp_played"], round(l["win_loss"], 1),
             l["attack"], l["frequency"], l["score"], l["is_bridge"], l["continuation"], l["explanation"],
             round(l["priority"], 2)))
    cfg["version"] = str(int(time.time()))
    ultima = max(cfg["fechas"], default="")
    db.executemany("INSERT INTO meta VALUES (?,?)", [
        ("content_version", cfg["version"]), ("engine", cfg["motor"]), ("nodes", str(cfg["nodos"])),
        ("last_game_utc", ultima), ("lichess_user", "Tatancho")])
    db.executemany("INSERT OR IGNORE INTO course_games VALUES (?,?,?,?,?,?,?)", cfg.get("elo", []))
    db.commit()
    mal = db.execute("PRAGMA foreign_key_check").fetchall()
    assert not mal, mal[:3]
    db.execute("VACUUM")
    db.close()
    os.replace(tmp, destino)
    # La app compara este número con el suyo para saber si debe mezclar contenido nuevo.
    (destino.parent / "version.txt").write_text(cfg["version"], encoding="ascii")


# ---------------------------------------------------------------- principal

def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    load_dotenv(RAIZ / ".env")
    ent = lambda k, d=None: int(os.environ[k]) if os.environ.get(k) else d
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--mio", type=Path, default=RAIZ / "data/raw/tatancho_todas.pgn")
    ap.add_argument("--maestros", type=Path, default=RAIZ / "data/raw/maestros")
    ap.add_argument("--salida", type=Path, default=RAIZ / "app/assets/tatancho.db")
    ap.add_argument("--nodos", type=int, default=ent("NODOS", 300000))
    ap.add_argument("--nodos-ramas", type=int, default=ent("NODOS_RAMAS", 800000))
    ap.add_argument("--profundidad", type=int, default=ent("PROFUNDIDAD"))
    ap.add_argument("--segundos", type=float, default=float(os.environ.get("SEGUNDOS") or 0) or None)
    ap.add_argument("--multipv", type=int, default=ent("MULTIPV", 3))
    ap.add_argument("--procesos", type=int, default=ent("PROCESOS", 4))
    ap.add_argument("--frec-min", type=int, default=ent("FREC_MIN", 4))
    ap.add_argument("--max", type=int, help="máximo de partidas por archivo, para probar")
    ap.add_argument("--solo-contar", action="store_true", help="no abre Stockfish; muestra el volumen")
    a = ap.parse_args()
    ruta = os.environ.get("STOCKFISH_PATH", "")
    if not a.solo_contar and not Path(ruta).is_file():
        sys.exit("STOCKFISH_PATH no apunta a un archivo: revisa .env")

    t0 = time.time()
    trabajos, fechas = [], []
    for t in trocear(a.mio)[:a.max]:
        trabajos.append(("tatancho", t))
        h = dict(CABECERA.findall(t))
        fechas.append(f"{h.get('UTCDate', '')} {h.get('UTCTime', '')}")
    for s in MAESTROS:
        for f in sorted(a.maestros.glob(f"{s.capitalize()}/*.pgn")):
            trabajos += [(s, t) for t in trocear(f)[:a.max]]
    partidas, fuera = [], collections.Counter()
    with mp.Pool(a.procesos) as pool:
        for (s, _), r in zip(trabajos, pool.imap(leer_partida, trabajos, chunksize=200)):
            if isinstance(r, str):
                fuera[(s, r)] += 1
            else:
                partidas.append(r)
    # La misma partida histórica puede venir repetida: se deja una por origen y jugadas completas.
    unicas, vistas = [], set()
    for p in partidas:
        k = p.ref if p.source == "tatancho" else (p.source, p.blancas, tuple(u for _, u in p.pasos), p.ref[-4:])
        if k in vistas:
            fuera[(p.source, "duplicada")] += 1
        else:
            vistas.add(k)
            unicas.append(p)
    con_elo = [p for p in unicas if p.elo]
    partidas = [p for p in unicas if not p.corta]
    fuera[("tatancho", CORTA)] += len(unicas) - len(partidas)
    print(f"[1] {len(partidas)} partidas útiles en {time.time()-t0:.0f} s")
    for s in ("tatancho", *MAESTROS):
        ps = [p for p in partidas if p.source == s]
        print(f"    {s}: {len(ps)} partidas, {sum(p.puntos == 1 for p in ps)} victorias")
    for (s, r), n in sorted(fuera.items()):
        print(f"    descartadas {s}: {n} por {r}")

    nodos = cruzar(partidas)
    puentes = [n for n in nodos.values() if es_puente(n)]
    tareas: dict[str, set] = {}
    for epd, n in nodos.items():
        b = None
        for (s, u), j in n.jugadas.items():
            if s == "tatancho" and j[0] >= a.frec_min and n.ply >= 2:
                tareas.setdefault(epd, set()).add(u)
            elif s in MAESTROS and j[0] and n.ply >= 4:
                b = b or chess.Board(epd + " 0 1")
                # Filtro barato antes del motor: solo jugadas con carácter de ataque.
                if estilo.indice_ataque(b, chess.Move.from_uci(u)) >= ATAQUE_IDOLO:
                    tareas.setdefault(epd, set()).add(u)
    print(f"[2] {len(nodos)} posiciones únicas, {len(puentes)} puente; {len(tareas)} pasan a Stockfish")
    if a.solo_contar:
        return

    cfg = dict(ruta=ruta, nodos=a.nodos, profundidad=a.profundidad, segundos=a.segundos, multipv=a.multipv,
               procesos=a.procesos, fechas=fechas)
    if a.profundidad or a.segundos:
        cfg["nodos"] = None
    print("[3] Auditoría")
    aud = Auditor(cfg, RAIZ / "data/cache_motor.sqlite")
    analisis = aud.correr(tareas)
    lecciones, alertas = clasificar(nodos, analisis, a.frec_min)
    tras = {}
    for al in alertas:
        b = chess.Board(al["epd"] + " 0 1")
        b.push_uci(al["played_uci"])
        if not b.is_game_over():
            tras.setdefault(b.epd(), set())
    extra = aud.correr({e: x for e, x in tras.items() if e not in analisis})
    motor_nombre = aud.nombre()
    aud.cerrar()
    # Las ramas maestras se miran aparte: 15 jugadas, más nodos por posición y juicio relativo.
    aud = Auditor(dict(cfg, nodos=a.nodos_ramas if cfg["nodos"] else None, multipv=max(4, a.multipv)),
                  RAIZ / "data/cache_motor.sqlite")
    fondo, maestras = {}, []
    for r in RAMAS:
        arbol, n_partidas, media, raiz = arbol_rama(partidas, r)
        print(f"[3b] {r.nombre}: {n_partidas} partidas, rinde {100*media:.0f}%")
        res = aud.correr(tareas_rama(arbol))
        cfg.setdefault("elo", []).extend(
            (p.ref.rsplit("/", 1)[-1], r.slug, p.elo[3], *p.elo[:3], p.puntos) for p in con_elo if en_rama(p, r) is not None)
        maestras += lecciones_rama(r, arbol, media, raiz, res)
        fondo.update(res)
        for epd, n in arbol.items():
            nodos.setdefault(epd, n)
    aud.cerrar()
    lecciones += refutaciones(nodos, alertas, {**analisis, **extra})
    analisis.update({e: r for e, r in extra.items() if e in nodos or any(l["epd"] == e for l in lecciones)})
    # En esas ramas manda el análisis profundo: sus lecciones reemplazan a las generales.
    lecciones = [l for l in lecciones if l["epd"] not in fondo or l["source"] != "tatancho"] + maestras
    analisis.update(fondo)
    cfg["motor"] = motor_nombre
    a.salida.parent.mkdir(parents=True, exist_ok=True)
    exportar(a.salida, nodos, analisis, lecciones, cfg)
    print(f"[4] Lecciones: {dict(collections.Counter(l['kind'] for l in lecciones))}")
    print(f"[5] {a.salida} ({a.salida.stat().st_size/1e6:.1f} MB) en {(time.time()-t0)/60:.1f} min")


if __name__ == "__main__":
    main()
