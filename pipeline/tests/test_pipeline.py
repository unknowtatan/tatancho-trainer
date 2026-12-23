import sqlite3
import sys
from pathlib import Path

import chess
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import estilo  # noqa: E402
import tatancho_pipeline as tp  # noqa: E402


def pgn(jugadas, **h):
    base = {"Event": "x", "Site": "https://lichess.org/abc", "White": "Tatancho", "Black": "otro",
            "Result": "1-0", "Variant": "Standard", "Opening": "King's Gambit"}
    base.update(h)
    return "\n".join(f'[{k} "{v}"]' for k, v in base.items()) + "\n\n" + jugadas + " " + base["Result"] + "\n"


LARGA = ("1. e4 e5 2. f4 exf4 3. Nf3 g5 4. h4 g4 5. Ne5 Nf6 6. Bc4 d5 7. exd5 Bd6 8. d4 Nh5 "
         "9. O-O Qxh4 10. Qe1 Qxe1 11. Rxe1 O-O 12. Bb3 Bf5")


def tablero(*ucis):
    b = chess.Board()
    for u in ucis:
        b.push_uci(u)
    return b


def test_lee_y_corta():
    p = tp.leer_partida(("tatancho", pgn(LARGA)))
    assert p.blancas and p.puntos == 1 and p.pasos[2][1] == "f2f4"
    assert len(p.pasos) == 24
    assert max(n.ply for n in tp.cruzar([p]).values()) == tp.PLIES - 1


@pytest.mark.parametrize("jug,h,motivo", [
    (LARGA, {"Termination": "Abandoned"}, "abandonada"),
    (LARGA, {"Variant": "Atomic"}, "variante"),
])
def test_descarta(jug, h, motivo):
    assert motivo in tp.leer_partida(("tatancho", pgn(jug, **h)))


def test_mate_corto_se_conserva():
    p = tp.leer_partida(("tatancho", pgn("1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7#")))
    assert len(p.pasos) == 7


def test_comentarios_y_variantes():
    p = tp.leer_partida(("tatancho", pgn(LARGA.replace("2. f4", "2. f4 {gambito} (2. Nf3 (2. d4) Nc6) $1"))))
    assert p.pasos[2][1] == "f2f4"


def test_hermano_de_morphy_no_cuenta():
    t = pgn(LARGA, White="Morphy, Alonzo", Black="Otro, X")
    assert tp.leer_partida(("morphy", t)) == "no es del ídolo"


def test_transposicion_y_puente():
    a = tp.leer_partida(("tatancho", pgn(LARGA)))
    otra = LARGA.replace("3. Nf3 g5 4. h4 g4", "3. h4 g5 4. Nf3 g4")
    b = tp.leer_partida(("tal", pgn(otra, White="Tal, Mihail", Black="Rival, N", Date="1960.01.01")))
    nodos = tp.cruzar([a, b])
    n = nodos[a.pasos[8][0]]
    assert n.ply == 8 and tp.es_puente(n) and n.victorias == {"tatancho": 1, "tal": 1}


def test_derrota_no_suma_victoria():
    p = tp.leer_partida(("tatancho", pgn(LARGA, Result="0-1")))
    j = tp.cruzar([p])[p.pasos[2][0]].jugadas[("tatancho", "f2f4")]
    assert j[:3] == [0, 1, 0.0]


def test_familias():
    assert tp.familia("Four Knights Game: Halloween Gambit")[0] == "halloween"
    assert tp.familia("King's Gambit Accepted: Kieseritzky")[0] == "gambito-de-rey"


def test_sacrificio_halloween():
    b = tablero("e2e4", "e7e5", "g1f3", "b8c6", "b1c3", "g8f6")
    r = estilo.rasgos(b, chess.Move.from_uci("f3e5"))
    assert r["sacrificio"] == 2  # caballo por peón
    assert estilo.indice_ataque(b, chess.Move.from_uci("f3e5")) > estilo.indice_ataque(b, chess.Move.from_uci("a2a3"))


def test_peon_ya_ofrecido_no_es_sacrificio():
    b = tablero("d2d4", "d7d5", "c2c4", "e7e6")
    assert estilo.rasgos(b, chess.Move.from_uci("b1c3"))["sacrificio"] == 0
    b = tablero("d2d4", "d7d5")
    assert estilo.rasgos(b, chess.Move.from_uci("c2c4"))["sacrificio"] == 1


def test_captura_defendida_igual_no_es_sacrificio():
    b = tablero("e2e4", "d7d5")
    assert estilo.rasgos(b, chess.Move.from_uci("e4d5"))["sacrificio"] == 0


def test_victoria_simetrica():
    assert tp.victoria(0) == 50
    assert abs(tp.victoria(120) + tp.victoria(-120) - 100) < 1e-9


def test_esquema_valido():
    db = sqlite3.connect(":memory:")
    db.executescript((Path(tp.__file__).parent / "esquema.sql").read_text(encoding="utf-8"))
    t = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    assert {"positions", "lessons", "srs_progress", "stats", "rivals"} <= t


def _partida(puntos, jugadas):
    b, p = chess.Board(), tp.Partida("tatancho", "https://lichess.org/x", True, puntos, "")
    for u in jugadas.split():
        p.pasos.append((b.epd(), u))
        b.push_uci(u)
    return p


def test_ramas_reconocen_su_firma():
    hallo = "e2e4 e7e5 g1f3 b8c6 b1c3 g8f6 f3e5 c6e5 d2d4 e5g6 e4e5 f6g8"
    chig = "e2e4 e7e6 d1e2 d7d5 e4d5 d8d5"
    gp = "e2e4 c7c5 b1c3 b8c6 f2f4 g7g6"
    no = "e2e4 c7c5 g1f3 d7d6 d2d4 c5d4"
    bdg = "e2e4 d7d5 d2d4 d5e4 b1c3 g8f6 f2f3"  # por el orden de la Escandinava
    ps = [_partida(1, x) for x in (hallo, chig, gp, bdg, no)]
    for r in tp.RAMAS:
        assert tp.arbol_rama(ps, r)[1] == 1, r.slug


def test_rama_juzga_relativo_y_muestra_el_riesgo():
    """A -2,0 una jugada que cede 0,4 sigue siendo buena, y las dos verdades quedan a la vista."""
    r = tp.RAMAS[0]
    linea = " ".join(r.previas) + " f3e5 c6e5 d2d4 e5g6 e4e5 f6g8 f1c4"
    arbol, n, media, raiz = tp.arbol_rama([_partida(1, linea)] * 6 + [_partida(0, linea)] * 4, r)
    assert (n, media) == (10, .6)
    b = chess.Board()
    for u in linea.split()[:-1]:
        b.push_uci(u)
    lin = lambda u, cp: dict(uci=u, cp=cp, pv=u, attack=30)
    analisis = {b.epd(): {"lineas": [lin("h2h4", -200), lin("f1c4", -240), lin("a2a3", -420)]}}
    (l,) = tp.lecciones_rama(r, arbol, media, raiz, analisis)
    assert l["solution_uci"] == "f1c4" and set(l["accepted"]) == {"h2h4", "f1c4"}
    assert "60% en 10 partidas" in l["explanation"] and "riesgo alto" in l["explanation"]
    assert "en frío prefiere h4" in l["explanation"]
    assert [tp.riesgo(c) for c in (0, -100, -200, -300)] == ["sano", "calculado", "alto", "extremo"]


def test_corta_solo_cuenta_para_el_elo():
    """Una rendición temprana no enseña apertura, pero sí es un resultado real."""
    h = {"Termination": "Time forfeit", "Event": "rated bullet game", "WhiteElo": "1500", "BlackElo": "1600"}
    p = tp.leer_partida(("tatancho", pgn("1. e4 e5 2. f4", **h)))
    assert p.corta and p.elo[:3] in (("bullet", 1500, 1600), ("bullet", 1600, 1500))
    h["Event"] = "casual bullet game"
    assert tp.leer_partida(("tatancho", pgn("1. e4 e5 2. f4", **h))).elo is None
