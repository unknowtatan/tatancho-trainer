import 'dart:math';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/evolucion.dart';
import 'package:tatancho_trainer/lichess.dart';

import 'ayudas.dart';

void main() {
  Rama rama(String s) => ramas.firstWhere((r) => r.slug == s);

  test('cada línea se reconoce, también por transposición', () {
    for (final r in ramas) {
      expect(r.contiene([...r.inicio, if (!r.inicio.contains(r.firma)) r.firma]), isTrue, reason: r.slug);
      expect(r.contiene(['e2e4', 'c7c5', 'g1f3', 'd7d6']), isFalse);
    }
    expect(rama('blackmar-diemer').contiene(partir('e2e4 d7d5 d2d4 d5e4 b1c3 g8f6 f2f3')), isTrue);
  });

  test('la jugada que define un curso nunca se corrige', () async {
    expect(cursoDe(partir('e2e4 e7e5 g1f3 b8c6 b1c3 g8f6'), 'f3e5')?.slug, 'halloween');
    expect(cursoDe(partir('e2e4 e7e6'), 'd1e2')?.slug, 'chigorin');
    expect(cursoDe(partir('e2e4 c7c5'), 'f2f4')?.slug, 'grand-prix');
    expect(cursoDe(partir('d2d4 d7d5'), 'e2e4')?.slug, 'blackmar-diemer');
    expect(cursoDe(partir('d2d4 d7d5 e2e4 d5e4 b1c3 g8f6'), 'f2f3')?.slug, 'blackmar-diemer');
    expect(cursoDe(partir('e2e4 e7e5 g1f3 b8c6'), 'f3e5'), isNull);
    // Tampoco en la base: ninguna lección tuya activa la rechaza.
    final b = await baseDePrueba();
    for (final l in await b.db.rawQuery("SELECT * FROM lessons WHERE active=1 AND source='tatancho' AND mode='mejorar'")) {
      final u = l['played_uci'] as String?;
      if (u == null || cursoDe(partir(l['lead'] as String), u) == null) continue;
      expect(partir(l['accepted'] as String), contains(u), reason: '${l['explanation']}');
    }
    await b.db.close();
  });

  test('cada curso tiene material, avanza por unidades y muestra el riesgo', () async {
    final b = await baseDePrueba();
    for (final r in ramas) {
      final s = await b.sesion(apertura: r.slug, azar: Random(1));
      expect(s.length, 8, reason: r.slug);
      expect(s.every((l) => l.aperturaId == r.slug), isTrue);
      final av = await b.avanceCurso(r.slug);
      final primera = av.indexWhere((x) => x.$1 > 0);
      if (av[primera].$1 >= 10) {
        expect(s.every((l) => l.previas.length <= unidades[primera].$3), isTrue, reason: 'empieza por la unidad 1');
      }
      for (var u = 0; u < unidades.length; u++) {
        final x = await b.sesion(apertura: r.slug, unidad: u);
        expect(x.length, min(8, av[u].$1), reason: '${r.slug} unidad $u');
      }
      final e = (await b.rendimiento(r.slug, 'bullet'))!;
      expect(e.partidas, greaterThan(500), reason: r.slug);
      expect(e.total.$1, inInclusiveRange(1400, 1800));
      expect(await b.arbolPropio(epdDe(jugarTodas(r.inicio)), mio: r.inicio.length.isEven), isNotEmpty);
    }
    final maestras = await b.db.rawQuery("SELECT * FROM lessons WHERE kind='maestro' AND mode='mejorar'");
    for (final l in maestras) {
      expect(l['explanation'], contains('riesgo ${riesgo(l['cp_solution'] as int)}'));
    }
    await b.db.close();
  });

  test('Elo de rendimiento: valor, margen y veredicto', () {
    expect(Rendimiento.elo([for (var i = 0; i < 40; i++) (i.isEven ? 1.0 : 0.0, 1600)]).$1, closeTo(1600, 1));
    // 75 % contra 1600 son unos 191 puntos más.
    expect(Rendimiento.elo([for (var i = 0; i < 40; i++) (i % 4 == 0 ? 0.0 : 1.0, 1600)]).$1, closeTo(1791, 2));
    List<(double, int)> n(int k, double f) => [for (var i = 0; i < k; i++) (i < k * f ? 1.0 : 0.0, 1600)];
    expect(Rendimiento.de(n(10, .5)), isNull);
    expect(Rendimiento.de([...n(200, .5), ...n(30, .54)])!.veredicto, startsWith('Sin cambio claro'));
    expect(Rendimiento.de([...n(200, .5), ...n(30, .8)])!.veredicto, startsWith('Subiendo'));
    expect(Rendimiento.de([...n(200, .5), ...n(30, .2)])!.veredicto, startsWith('Bajando'));
  });

  test('actualizar suma la partida a su curso una sola vez', () async {
    final b = await baseDePrueba(), m = await motorDePrueba();
    final antes = (await b.rendimiento('halloween', 'blitz'))!.partidas;
    final g = PartidaLichess.deJson({
      'id': 'prueba01', 'variant': 'standard', 'rated': true, 'speed': 'blitz', 'status': 'resign',
      'winner': 'white', 'createdAt': DateTime.utc(2027).millisecondsSinceEpoch,
      'players': {
        'white': {'user': {'name': 'Tatancho'}, 'rating': 1700},
        'black': {'user': {'name': 'otro'}, 'rating': 1800},
      },
      'opening': {'name': 'Four Knights Game: Halloween Gambit'},
      'moves': 'e4 e5 Nf3 Nc6 Nc3 Nf6 Nxe5 Nxe5 d4 Ng6 e5',
    })!;
    expect(g.corta, isTrue);
    for (var i = 0; i < 2; i++) {
      await Evolucion(b, m).incorporar([g], 'Tatancho');
    }
    expect((await b.rendimiento('halloween', 'blitz'))!.partidas, antes + 1);
    expect(await b.meta('last_game_utc'), '2027.01.01 00:00:00');
    m.cerrar();
    await b.db.close();
  });

  test('el rival de práctica contesta con tus partidas y luego con Stockfish', () async {
    final b = await baseDePrueba(), m = await motorDePrueba();
    final e = Evolucion(b, m);
    final p = jugarTodas(rama('halloween').inicio);
    final (u, n) = await e.jugadaDeRama(2000, p, Random(1));
    expect(n, greaterThan(500));
    expect(p.isLegal(NormalMove.fromUci(u)), isTrue);
    final lejos = jugarTodas(partir('a2a3 h7h6'));
    expect((await e.jugadaDeRama(2000, lejos, Random(1))).$2, 0);
    m.cerrar();
    await b.db.close();
  });

  test('entrenar un curso nunca pregunta qué jugó un ídolo', () async {
    final b = await baseDePrueba();
    for (final r in ramas) {
      final ls = await b.sesion(apertura: r.slug, n: 1000);
      expect(ls, isNotEmpty);
      expect(ls.where((l) => l.modo == 'idolos'), isEmpty, reason: r.slug);
      final total = (await b.aperturas()).firstWhere((a) => a['id'] == r.slug)['total'];
      expect(total, (await b.avanceCurso(r.slug)).fold<int>(0, (s, x) => s + x.$1), reason: r.slug);
    }
    // Siguen en la Escuela de Ídolos, sin hacerse pasar por tu curso.
    final id = await b.sesion(modo: 'idolos', n: 1000);
    expect(id, isNotEmpty);
    expect(id.where((l) => ramas.any((r) => r.nombre == l.apertura)), isEmpty);
    await b.db.close();
  });
}
