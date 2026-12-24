import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import 'ajedrez.dart';
import 'base.dart';
import 'ejercicios.dart';

/// Cuántas jugadas propias seguidas se calculan sin mover las piezas, y cómo va la racha en esa profundidad.
class Hondura {
  const Hondura([this.jugadas = minimo, this.racha = 0]);
  factory Hondura.de(String? s) {
    final v = (s ?? '').split(':').map(int.tryParse).toList();
    return v.length == 2 && v[0] != null && v[1] != null ? Hondura(v[0]!.clamp(minimo, maximo), v[1]!.clamp(-1, 3)) : const Hondura();
  }
  static const minimo = 2, maximo = 4;
  final int jugadas, racha; // racha: aciertos seguidos, o -1 tras un fallo

  /// Cuatro aciertos seguidos piden una jugada más; dos fallos seguidos, una menos.
  Hondura tras(bool acierto) => acierto
      ? racha >= 3 && jugadas < maximo ? Hondura(jugadas + 1) : Hondura(jugadas, math.min(3, math.max(0, racha) + 1))
      : racha < 0 && jugadas > minimo ? Hondura(jugadas - 1) : Hondura(jugadas, -1);

  @override
  String toString() => '$jugadas:$racha';
}

/// [correcta] y hasta tres jugadas legales más, revueltas. Las falsas se parecen a la buena: primero las que dan
/// jaque o capturan, y luego las de la misma pieza. Ninguna otra que dé mate, porque también valdría.
List<String> opciones(Position p, String correcta, math.Random azar) {
  final buena = NormalMove.fromUci(correcta);
  int parecido(String u) {
    final m = NormalMove.fromUci(u);
    return (jugar(p, u).isCheck ? 2 : 0) + (p.board.occupied.has(m.to) ? 2 : 0) + (m.to == buena.to ? 2 : 0) + (m.from == buena.from ? 1 : 0);
  }

  final otras = <String>{
    for (final MapEntry(:key, :value) in p.legalMoves.entries)
      for (final a in value.squares) uciDe(p, NormalMove(from: key, to: a, promotion: _corona(p, key, a) ? Role.queen : null)),
  }.where((u) => u != correcta && !jugar(p, u).isCheckmate).toList()
    ..shuffle(azar)
    ..sort((a, b) => parecido(b).compareTo(parecido(a)));
  return [correcta, ...otras.take(3)]..shuffle(azar);
}

bool _corona(Position p, Square de, Square a) =>
    p.board.roleAt(de) == Role.pawn && (a.rank == Rank.first || a.rank == Rank.eighth);

extension Calculo on Base {
  Future<Hondura> hondura() async => Hondura.de(await meta('calculo'));

  /// Anota el resultado. No mueve el nivel del tema: calcular sin ver las piezas es otra habilidad.
  Future<Hondura> anotarCalculo(Ejercicio e, {required bool acierto}) async {
    await anotarEjercicio(e, acierto: acierto, mueveNivel: false);
    final h = (await hondura()).tras(acierto);
    await ponerMeta('calculo', '$h');
    return h;
  }

  /// Uno sin ver, de cualquier tema de táctica, algo más fácil que tu nivel: aquí lo difícil es sostener la línea.
  Future<Ejercicio?> paraCalcular(Coleccion c, {math.Random? azar}) async {
    final r = azar ?? math.Random(), niv = await niveles(), vistos = await ejerciciosVistos(), h = await hondura();
    final temas = Motivo.values.where((m) => m.grupo == Grupo.tactica).toList()..shuffle(r);
    for (final t in temas) {
      final e = await c.cerca(t, (niv[t]?.rating ?? 1500) - 150, vistos, r, propias: h.jugadas);
      if (e != null) return e;
    }
    return null;
  }
}
