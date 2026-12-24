import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/errores.dart';
import 'package:tatancho_trainer/evolucion.dart';
import 'package:tatancho_trainer/lichess.dart';
import 'package:tatancho_trainer/motor.dart';

import 'ayudas.dart';

void main() {
  late Motor m;
  late Base b;
  setUpAll(() async => m = await motorDePrueba());
  tearDownAll(() => m.cerrar());
  setUp(() async => b = await baseDePrueba());
  tearDown(() => b.db.close());

  test('clasifica el error por lo que pasa en el tablero', () {
    final p = jugarTodas(['e2e4', 'e7e5']);
    // Dh5-g6: la dama se captura enseguida.
    final q = jugarTodas(['e2e4', 'e7e5', 'd1h5', 'b8c6']);
    expect(tipoDe(q, ['h5g6', 'h7g6', 'a2a3', 'a7a6'], -900, ['f1c4', 'g7g6', 'h5f3', 'g8f6'], 20), TipoError.colgada);
    expect(tipoDe(p, ['g1f3'], -9998, ['f1c4'], 30), TipoError.mateRecibido);
    expect(tipoDe(p, ['g1f3'], 100, ['f1c4'], 9998), TipoError.mateIdo);
    expect(tipoDe(p, ['a2a3', 'a7a6', 'b2b3', 'b7b6'], 50, ['g1f3', 'b8c6', 'f1c4', 'g8f6'], 400), TipoError.ventaja);
    expect(tipoDe(p, ['a2a3', 'a7a6', 'b2b3', 'b7b6'], -80, ['g1f3', 'b8c6', 'f1c4', 'g8f6'], 40), TipoError.plan);
  });

  test('fases y apuro', () {
    expect(faseDe(Chess.initial, 0), Fase.apertura);
    expect(faseDe(Chess.initial, 30), Fase.medio);
    expect(faseDe(Chess.fromSetup(Setup.parseFen('4k3/r7/8/8/8/8/R7/4K3 w - - 0 1')), 80), Fase.finales);
    expect(enApuro(1700, 180), isTrue);
    expect(enApuro(1900, 180), isFalse);
    expect(enApuro(null, 180), isFalse);
  });

  PartidaLichess partida(String id, {String estado = 'mate'}) => PartidaLichess(
      id, 'yo', 'otro', 'e4 e5 Qh5 Nc6 Qg6 hxg6 a3 Nf6 b3 Bc5 c3 Nxe4 h3 Bxf2+ Kd1 d5'.split(' '), 'Kings Pawn Game', 'black',
      DateTime.utc(2026, 12, 20), estado: estado, inicial: 180,
      relojes: [for (var i = 0; i < 16; i++) i < 4 ? 17000 : 900]);

  test('una partida deja su error como lección, una sola vez', () async {
    final e = Evolucion(b, m);
    final (errores, lecciones) = await e.estudiarPartida(partida('aaaaaaaa', estado: 'outoftime'), 'yo', ms: 60, msFondo: 150);
    expect(errores, greaterThan(0));
    expect(lecciones, greaterThan(0));
    final f = (await b.db.query('mistakes', where: 'ply=4')).single;
    expect((f['type'], f['played'], f['hurry'], f['phase']), ('colgada', 'h5g6', 1, 'apertura'));
    final l = (await b.sesion(errores: true, n: 20)).firstWhere((l) => l.id == f['lesson_id']);
    expect(l.deMiPartida, isTrue);
    expect(l.aceptadas, contains(l.solucion));
    expect(l.aceptadas, isNot(contains('h5g6')));
    expect(l.explicacion, allOf(contains('jugaste Dg6: pieza regalada, con poco tiempo'), contains('Mejor era')));
    expect((await b.resumen()).erroresHoy, lecciones);
    // Repetirla no duplica nada, y el mismo error en otra partida apunta a la misma lección.
    expect((await e.estudiarPartida(partida('aaaaaaaa'), 'yo', ms: 60, msFondo: 150)).$2, 0);
    await e.estudiarPartida(partida('bbbbbbbb'), 'yo', ms: 60, msFondo: 150);
    expect((await b.db.query('mistakes', where: "ply=4 AND game_id='bbbbbbbb'")).single['lesson_id'], l.id);
    expect(await b.estudiadas(), {'aaaaaaaa', 'bbbbbbbb'});
    // Acertarla la programa para después, como cualquier otra.
    await b.responder(l, acierto: true);
    expect((await b.resumen()).erroresHoy, lessThan((await b.resumen()).errores));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('el diagnóstico cuenta ventajas, reloj y tramos', () {
    Estudiada g(double puntos, String fin, int mejor, int ultimo) => Estudiada({
          'points': puntos, 'ending': fin, 'course': 'halloween', 'best_cp': mejor, 'last_cp': ultimo,
          'moves': [for (var i = 0; i < 16; i++) '${i < 10 ? 0 : 1}:${i >= 8 && i < 12 ? 9.0 : 1.0}:${i > 11 ? 1 : 0}'].join(' '),
        });
    final d = Diagnostico([
      for (var i = 0; i < 5; i++) g(1, 'mate', 400, 9990),
      for (var i = 0; i < 3; i++) g(0, 'outoftime', 250, 40),
      for (var i = 0; i < 2; i++) g(0, 'outoftime', 0, -600),
    ], const [(TipoError.plan, false), (TipoError.colgada, true), (TipoError.colgada, false)]);
    expect(d.basta, isTrue);
    expect(d.ventajas, (8, 5));
    expect(d.reloj, (5, 5, 3));
    expect(d.porTipo.keys.first, TipoError.colgada);
    expect(d.tramos['Gambito Halloween']!.$1, 9);
    expect(d.tramos['Gambito Halloween']!.$2, 12);
    expect(d.apuro!.$1, 1);
    expect(d.apuro!.$2, greaterThan(3));
  });
}
