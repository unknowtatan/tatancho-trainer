import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import 'ajedrez.dart';
import 'motor.dart';

/// Índice de ataque, 0 a 100. Es la misma función de pipeline/estilo.py: si cambias una, cambia la
/// otra. test/paridad_test.dart compara las dos contra la base generada.

int _valor(Role r) => switch (r) {
      Role.pawn => 1,
      Role.knight || Role.bishop => 3,
      Role.rook => 5,
      Role.queen => 9,
      Role.king => 100,
    };

int gananciaCaptura(Board b, Square casilla, Side bando) {
  final pieza = b.roleAt(casilla);
  if (pieza == null) return 0;
  var ocupadas = b.occupied;
  var enJuego = _valor(pieza);
  var turno = bando;
  final ganancias = <int>[];
  while (true) {
    int? mejor;
    Square? desde;
    for (final s in b.attacksTo(casilla, turno, occupied: ocupadas).intersect(ocupadas).squares) {
      final v = _valor(b.roleAt(s)!);
      if (mejor == null || v < mejor) {
        mejor = v;
        desde = s;
      }
    }
    if (mejor == null) break;
    ganancias.add(enJuego);
    enJuego = mejor;
    ocupadas = ocupadas.withoutSquare(desde!);
    turno = turno.opposite;
  }
  var total = 0;
  for (final g in ganancias.reversed) {
    total = math.max(0, g - total);
  }
  return total;
}

int _enRiesgo(Board b, Side bando) {
  var peor = 0;
  for (final s in b.bySide(bando).squares) {
    if (b.roleAt(s) != Role.king) peor = math.max(peor, gananciaCaptura(b, s, bando.opposite));
  }
  return peor;
}

int _presionRey(Board b, Side bando) {
  final rey = b.kingOf(bando.opposite);
  if (rey == null) return 0;
  final zona = kingAttacks(rey).withSquare(rey);
  var n = 0;
  for (final s in b.bySide(bando).squares) {
    final p = b.pieceAt(s)!;
    if (p.role != Role.king) n += attacks(p, s, b.occupied).intersect(zona).size;
  }
  return n;
}

/// ¿Recupera en la misma casilla donde el rival acaba de ganar material? Sin historial, se aproxima:
/// la pieza capturada vale lo mismo o más que la que captura y estaba en tu campo.
bool esRecaptura(Position p, String uci) {
  final m = NormalMove.fromUci(uci), x = p.board.roleAt(m.to), y = p.board.roleAt(m.from);
  final fila = p.turn == Side.white ? m.to.rank : 7 - m.to.rank;
  return x != null && y != null && fila < 4 && _valor(x) >= _valor(y);
}

class Rasgos {
  final int sacrificio, presion;
  final bool jaque, mate, desarrollo, enroque, captura, avance, retirada;
  const Rasgos(this.sacrificio, this.presion, this.jaque, this.mate, this.desarrollo, this.enroque,
      this.captura, this.avance, this.retirada);

  factory Rasgos.de(Position p, String uci) {
    final m = NormalMove.fromUci(uci);
    final yo = p.turn;
    final rol = p.board.roleAt(m.from)!;
    int fila(Square s) => yo == Side.white ? s.rank : 7 - s.rank;
    final enroque = rol == Role.king && (m.from.file - m.to.file).abs() > 1;
    final alPaso = rol == Role.pawn && m.from.file != m.to.file && p.board.roleAt(m.to) == null;
    final capturada = enroque ? null : p.board.roleAt(m.to);
    final d = p.playUnchecked(m);
    final gana = alPaso ? 1 : (capturada == null ? 0 : _valor(capturada));
    var ofrecido = _enRiesgo(d.board, yo) - gana;
    // Un peón que ya estaba ofrecido no es un sacrificio nuevo (ver estilo.py).
    if (ofrecido == 1 && _enRiesgo(p.board, yo) >= 1) ofrecido = 0;
    return Rasgos(
      math.max(0, ofrecido),
      _presionRey(d.board, yo) - _presionRey(p.board, yo),
      d.isCheck,
      d.isCheckmate,
      (rol == Role.knight || rol == Role.bishop) && fila(m.from) == 0 && fila(m.to) > 0,
      enroque,
      alPaso || capturada != null,
      rol == Role.pawn && fila(m.to) >= 3 && m.to.file >= 3,
      rol != Role.pawn && rol != Role.king && fila(m.to) < fila(m.from),
    );
  }

  int get indice {
    if (mate) return 100;
    var p = sacrificio >= 2 ? 40 : (sacrificio >= 1 ? 20 : 0);
    if (jaque) p += 15;
    p += (5 * presion).clamp(-10, 25);
    if (desarrollo) p += 12;
    if (enroque) p += 8;
    if (captura) p += 5;
    if (avance) p += 8;
    if (retirada) p -= 10;
    return p.clamp(0, 100);
  }

  /// La idea de la jugada en una frase corta.
  String get idea {
    if (mate) return 'es mate';
    final partes = [
      if (sacrificio >= 2)
        'ofrece material a cambio de iniciativa'
      else if (sacrificio >= 1)
        'ofrece un peón por tiempo y líneas abiertas',
      if (jaque) 'da jaque y no suelta la iniciativa',
      if (presion >= 2) 'suma atacantes contra el rey',
      if (desarrollo) 'desarrolla una pieza nueva',
      if (enroque) 'pone el rey a salvo y activa la torre',
      if (avance && !captura && sacrificio == 0) 'gana espacio para el ataque',
    ];
    if (partes.isEmpty) {
      return captura ? 'captura y abre líneas' : 'mejora la coordinación antes de atacar';
    }
    return partes.take(2).join(' y ');
  }
}

/// Puntos de % de victoria que cede cada jugada frente a la mejor.
const sana = 5.0, alerta = 10.0;

double perdida(List<Linea> ls, Linea l) =>
    math.max(0, victoria(ls.map((x) => x.cp).reduce(math.max)) - victoria(l.cp));

List<Linea> sanas(List<Linea> ls) => ls.where((l) => perdida(ls, l) <= sana).toList();

/// Entre las jugadas sanas, la de más ataque descontando lo que cede: tu estilo, sin regalar.
Linea eleccionDeAtaque(Position p, List<Linea> ls) {
  double nota(Linea l) => Rasgos.de(p, l.uci).indice - 4 * perdida(ls, l);
  return sanas(ls).reduce((a, b) => nota(b) > nota(a) ? b : a);
}
