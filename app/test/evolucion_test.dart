// Usa Stockfish de verdad (la ruta sale de ../.env).
import 'dart:io';
import 'dart:math';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/evolucion.dart';
import 'package:tatancho_trainer/lichess.dart';
import 'package:tatancho_trainer/motor.dart';

import 'ayudas.dart';

void main() {
  late Base b;
  late Motor m;
  late Evolucion e;
  setUpAll(() async => m = await motorDePrueba());
  setUp(() async {
    b = await baseDePrueba();
    e = Evolucion(b, m);
  });
  tearDown(() => b.db.close());
  tearDownAll(() => m.cerrar());

  test('el motor da tres líneas, ve el mate y respeta el turno', () async {
    expect((await m.analizar(Chess.initial.fen, ms: 200)).length, 3);
    final p = jugarTodas(['e2e4', 'e7e5', 'f1c4', 'b8c6', 'd1h5', 'g8f6']);
    final l = (await m.analizar(p.fen, ms: 200)).first;
    expect(l.uci, 'h5f7');
    expect(textoEval(l.cp), 'mate en 1');
    expect(await m.jugadaConElo(p.fen, 1500, ms: 100), hasLength(greaterThanOrEqualTo(4)));
  });

  test('una línea armada a mano se vuelve lecciones y avisa los errores', () async {
    // Gambito de Rey con un error grueso al final: Dg4 deja la dama.
    final linea = ['e2e4', 'e7e5', 'f2f4', 'd7d6', 'd1g4'];
    final (n, malas) = await e.guardarLinea(linea, Side.white);
    expect(n, 2);
    expect(malas, ['Dg4']);
    expect((await e.guardarLinea(linea, Side.white)).$1, 0, reason: 'no se duplica');
    final r = await b.db.query('lessons', where: "kind='propia'");
    expect(r.first['opening_id'], 'gambito-de-rey');
  });

  test('profundizar alarga una línea dominada una sola vez', () async {
    final l = (await b.sesion(modo: 'mejorar')).first;
    await b.responder(l, acierto: true);
    expect(await e.profundizar(), 0);
    await b.db.update('srs_progress', {'box': 4});
    expect(await e.profundizar(), 1);
    expect(await e.profundizar(), 0);
    final h = (await b.db.query('lessons', where: "kind='profunda'")).single;
    expect(h['parent_id'], l.id);
    expect(partir(h['lead'] as String).length, l.previas.length + 2);
  });

  test('rival por PGN: árbol, bot de libro y puntos de quiebre', () async {
    final pgn = File('../data/salida/rival.pgn');
    if (!pgn.existsSync()) return markTestSkipped('falta el PGN de ejemplo');
    await b.db.insert('rivals', {'username': 'Prueba', 'rating': 2000});
    final n = await e.sumarPgn('prueba', 'rivalprueba', await pgn.readAsString());
    expect(n, greaterThan(10));
    final a = await b.arbolRival('PRUEBA', epdDe(Chess.initial), turnoSuyo: true);
    final (u, vistas) = await e.jugadaDelRival('Prueba', 2000, Chess.initial, Random(1));
    expect(a.map((x) => x['uci']), contains(u));
    expect(vistas, a.fold<int>(0, (s, x) => s + (x['n'] as int)));
    await e.prepararContra('Prueba');
    expect(await b.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await b.borrarRival('Prueba');
    expect(await b.db.query('rival_moves'), isEmpty);
  });

  test('usuario desde texto o enlace', () {
    expect(Lichess.usuarioDe(' https://lichess.org/@/alguien_1 '), 'alguien_1');
    expect(Lichess.usuarioDe('https://lichess.org/@/Alguien-2/all'), 'Alguien-2');
    expect(() => Lichess.usuarioDe('a b/c'), throwsA(isA<ErrorLichess>()));
  });
}
