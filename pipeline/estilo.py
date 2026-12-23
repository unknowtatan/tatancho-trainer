"""Índice de ataque: mide qué tan "ultraataque" es una jugada, de 0 a 100.

Stockfish dice si una jugada es sana; este índice dice si es de tu estilo. La app tiene la misma
función en Dart (app/lib/estilo.dart) y una prueba compara ambas con los mismos casos.
"""
import chess

VALOR = {chess.PAWN: 1, chess.KNIGHT: 3, chess.BISHOP: 3, chess.ROOK: 5, chess.QUEEN: 9, chess.KING: 100}


def ganancia_captura(board: chess.Board, casilla: int, bando: bool) -> int:
    """Material neto que gana `bando` si empieza a capturar en `casilla` (cambio estático)."""
    pieza = board.piece_type_at(casilla)
    if pieza is None:
        return 0
    ocupadas = board.occupied
    en_juego, ganancias, turno = VALOR[pieza], [], bando
    while True:
        mejor = None
        for s in chess.scan_forward(board.attackers_mask(turno, casilla, ocupadas) & ocupadas):
            v = VALOR[board.piece_type_at(s)]
            if mejor is None or v < mejor[0]:
                mejor = (v, s)
        if mejor is None:
            break
        ganancias.append(en_juego)
        en_juego = mejor[0]
        ocupadas &= ~chess.BB_SQUARES[mejor[1]]
        turno = not turno
    total = 0
    for g in reversed(ganancias):  # cada bando puede dejar de capturar cuando no le conviene
        total = max(0, g - total)
    return total


def en_riesgo(b: chess.Board, bando: bool) -> int:
    """Lo más caro que el rival de `bando` podría ganar capturando."""
    return max((ganancia_captura(b, s, not bando)
                for s in chess.scan_forward(b.occupied_co[bando] & ~b.kings)), default=0)


def material_ofrecido(board: chess.Board, move: chess.Move) -> int:
    """Peones de material que la jugada deja al alcance del rival, descontando lo que captura.

    Un peón que ya estaba ofrecido (c4 en el Gambito de Dama) no cuenta: el gambito fue antes. Una
    pieza amenazada que se ignora para seguir atacando, sí.
    """
    yo = board.turn
    if board.is_en_passant(move):
        capturado = 1
    else:
        t = board.piece_type_at(move.to_square) if board.is_capture(move) else None
        capturado = VALOR[t] if t else 0
    b = board.copy(stack=False)
    b.push(move)
    ofrecido = en_riesgo(b, yo) - capturado
    return 0 if ofrecido == 1 and en_riesgo(board, yo) >= 1 else ofrecido


def presion_rey(board: chess.Board, bando: bool) -> int:
    """Ataques de `bando` sobre las casillas que rodean al rey rival."""
    rey = board.king(not bando)
    if rey is None:
        return 0
    zona = chess.BB_KING_ATTACKS[rey] | chess.BB_SQUARES[rey]
    return sum(bin(board.attacks_mask(s) & zona).count("1")
               for s in chess.scan_forward(board.occupied_co[bando] & ~board.kings))


def rasgos(board: chess.Board, move: chess.Move) -> dict:
    yo = board.turn
    pieza = board.piece_type_at(move.from_square)
    fila = lambda s: chess.square_rank(s) if yo else 7 - chess.square_rank(s)
    b = board.copy(stack=False)
    b.push(move)
    return {
        "sacrificio": max(0, material_ofrecido(board, move)),
        "jaque": b.is_check(),
        "mate": b.is_checkmate(),
        "presion": presion_rey(b, yo) - presion_rey(board, yo),
        "desarrollo": pieza in (chess.KNIGHT, chess.BISHOP) and fila(move.from_square) == 0
        and fila(move.to_square) > 0,
        "enroque": board.is_castling(move),
        "captura": board.is_capture(move),
        "avance": pieza == chess.PAWN and fila(move.to_square) >= 3
        and chess.square_file(move.to_square) >= 3,
        "retirada": pieza not in (chess.PAWN, chess.KING) and fila(move.to_square) < fila(move.from_square),
    }


def indice(r: dict) -> int:
    if r["mate"]:
        return 100
    p = 0
    p += 40 if r["sacrificio"] >= 2 else 20 if r["sacrificio"] >= 1 else 0
    p += 15 if r["jaque"] else 0
    p += max(-10, min(25, 5 * r["presion"]))
    p += 12 if r["desarrollo"] else 0
    p += 8 if r["enroque"] else 0
    p += 5 if r["captura"] else 0
    p += 8 if r["avance"] else 0
    p -= 10 if r["retirada"] else 0
    return max(0, min(100, p))


def indice_ataque(board: chess.Board, move: chess.Move) -> int:
    return indice(rasgos(board, move))
