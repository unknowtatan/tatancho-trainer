import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from ejercicios import elegir, tema_de  # noqa: E402


def fila(i, rating=1500, popular=95, jugado=1000, temas="fork short", jugadas="e2e4 e7e5"):
    return [i, "fen", jugadas, str(rating), "75", str(popular), str(jugado), temas, "url", ""]


def test_el_final_manda_sobre_la_tactica():
    assert tema_de("endgame rookEndgame fork".split()) == "torres"
    assert tema_de("sacrifice mateIn2 kingsideAttack".split()) == "mate"
    assert tema_de("advantage opening".split()) is None


def test_filtra_y_se_queda_con_los_mas_jugados_en_cualquier_orden():
    fs = [fila(f"a{i}", jugado=1000 + i) for i in range(5)]
    fs += [fila("mal", popular=50), fila("poco", jugado=10), fila("impar", jugadas="e2e4"), fila("otro", rating=1650)]
    r, n = elegir(fs, 2)
    assert n == 9
    assert {x[0] for x in r} == {"a3", "a4", "otro"}
    assert sorted(r) == sorted(elegir(fs[::-1], 2)[0])
