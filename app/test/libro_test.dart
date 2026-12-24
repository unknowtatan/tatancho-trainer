import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/evolucion.dart';
import 'package:tatancho_trainer/libro.dart';
import 'package:tatancho_trainer/motor.dart';
import 'package:tatancho_trainer/revision.dart';

import 'ayudas.dart';

void main() {
  late Motor m;
  late Base b;
  setUpAll(() async {
    m = await motorDePrueba();
    b = await baseDePrueba();
  });
  tearDownAll(() async {
    m.cerrar();
    await b.db.close();
  });
  final h = ramas.first;

  test('en tu turno una sola rama y en el del rival tres, hasta 8 jugadas', () async {
    final l = await b.guardarLibro(Libro(h.slug, h.nombre, h.inicio, Side.white, 0));
    expect((await b.libros()).single.inicio, h.inicio);
    final cinco = await b.recorrer(l, motor: m, ms: 30, msCritico: 60).take(5).toList();
    expect(cinco.first, (1, h.inicio));
    final todas = [for (final x in await b.recorrer(l, motor: m, ms: 30, msCritico: 60).toList()) x.$2];
    expect(todas.take(5), cinco.map((x) => x.$2)); // retoma en el mismo orden
    expect(todas.length, inInclusiveRange(40, l.tope));
    final hijas = <String, Set<String>>{};
    for (final js in todas.skip(1)) {
      expect(js.take(h.inicio.length), h.inicio);
      (hijas[js.sublist(0, js.length - 1).join(' ')] ??= {}).add(js.last);
    }
    expect(hijas[h.inicio.join(' ')], hasLength(3)); // responden las negras
    for (final MapEntry(key: k, value: v) in hijas.entries) {
      if (jugarTodas(k.split(' ')).turn == Side.white) expect(v, hasLength(1), reason: k);
    }
    // La mejor de Stockfish y tus rivales reales; sin ejemplos humanos, solo dos.
    for (final MapEntry(key: k, value: v) in hijas.entries) {
      final js = k.split(' '), p = jugarTodas(js);
      if (p.turn == Side.white || js.length - h.inicio.length > 3) continue;
      final x = (await b.pensado(epdDe(p)))!, humanas = (await b.arbolPropio(epdDe(p), mio: false)).map((f) => f['uci']).toSet();
      expect(v, contains(x.lineas.first.uci), reason: k);
      final permitidas = humanas.every((u) => u == x.lineas.first.uci) ? {x.lineas[0].uci, x.lineas[1].uci} : {x.lineas[0].uci, ...humanas};
      expect(permitidas.containsAll(v), isTrue, reason: '$k: $v');
    }
    expect(todas.map((x) => x.length).reduce((a, b) => a > b ? a : b), h.inicio.length + 15);
    final reloj = Stopwatch()..start();
    var fin = false;
    expect(await b.recorrer(l, ms: 30, msCritico: 60, alTerminar: () => fin = true).length, todas.length);
    expect(fin, isTrue);
    expect(reloj.elapsedMilliseconds, lessThan(10000)); // sin motor y completo: todo salió de la memoria
    expect(await b.avanceLibro(l), (0, false)); // con el tiempo de verdad todavía falta calcular
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('los topes cuentan las posiciones de cada tamaño', () {
    expect([for (final t in tamanos) topeDe(t.$2, empiezaRival: true)], [124, 943, 13120]);
  });

  test('entre las respuestas del rival están las que más te juegan', () async {
    final epd = epdDe(jugarTodas(h.inicio));
    final humanas = (await b.arbolPropio(epd, mio: false)).map((f) => f['uci']);
    final js = await b.recorrer(Libro('x', 'x', h.inicio, Side.white, 0), motor: m, ms: 30, msCritico: 60).map((x) => x.$2)
        .where((x) => x.length == h.inicio.length + 1).map((x) => x.last).toList();
    expect(js, contains(humanas.first));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('sin partidas tuyas en la posición, el rival solo tiene las dos mejores de Stockfish', () async {
    const raro = ['a2a4', 'h7h5', 'a1a3']; // nadie te la ha jugado
    expect(await b.arbolPropio(epdDe(jugarTodas(raro)), mio: false), isEmpty);
    final r = await b.recorrer(const Libro('r', 'r', raro, Side.white, 0), motor: m, ms: 30, msCritico: 60)
        .map((x) => x.$2).toList();
    final x = (await b.pensado(epdDe(jugarTodas(raro))))!;
    expect(r.where((js) => js.length == 4).map((js) => js.last).toSet(), {x.lineas[0].uci, x.lineas[1].uci});
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('con negras es al revés: una rama tuya y tres de las blancas', () async {
    const inicio = ['d2d4', 'g7g6'];
    final todas = [for (final x in await b.recorrer(const Libro('n', 'n', inicio, Side.black, 0), motor: m, ms: 30, msCritico: 60).toList()) x.$2];
    final hijas = <String, Set<String>>{};
    for (final js in todas.skip(1)) {
      (hijas[js.sublist(0, js.length - 1).join(' ')] ??= {}).add(js.last);
    }
    expect(hijas[inicio.join(' ')], hasLength(3));
    final humanas = (await b.arbolPropio(epdDe(jugarTodas(inicio)), mio: false)).map((f) => f['uci']);
    expect(hijas[inicio.join(' ')], contains(humanas.first));
    for (final MapEntry(key: k, value: v) in hijas.entries) {
      if (jugarTodas(k.split(' ')).turn == Side.black) expect(v, hasLength(1), reason: k);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('el Grand Prix llega a f4 aunque Stockfish prefiera otra apertura', () async {
    final g = ramas[2];
    final js = await b.recorrer(Libro(g.slug, g.nombre, g.inicio, Side.white, 0), motor: m, ms: 30, msCritico: 60).map((x) => x.$2).take(20).toList();
    expect(js.any((x) => x.contains('f2f4')), isTrue);
    expect(js.any((x) => x.length > 2 && x[2] == 'g1f3'), isFalse);
  });

  test('un cálculo corto no reemplaza al del libro', () async {
    await b.recordar('prueba', [const Linea('e2e4', 30, 'e2e4 e7e5', 25)], 30000);
    await b.recordar('prueba', [const Linea('a2a3', 0, 'a2a3', 5)], 300);
    final x = (await b.pensado('prueba'))!;
    expect((x.ms, x.lineas.single.uci, x.lineas.single.pv), (30000, 'e2e4', 'e2e4 e7e5'));
  });

  test('analizar una partida usa el libro en vez de recalcular tu sacrificio', () async {
    const c = [...['e2e4', 'e7e5', 'g1f3', 'b8c6', 'b1c3', 'g8f6'], 'f3e5', 'c6e5', 'd2d4'];
    // Las posiciones del gambito quedan como si el libro las hubiera pensado.
    for (var i = 0; i <= c.length; i++) {
      final p = jugarTodas(c.take(i));
      await b.recordar(epdDe(p), await m.analizar(p.fen, ms: 150), msLibro);
      await b.db.insert('book_positions', {'book_id': 'prueba', 'epd': epdDe(p)});
    }
    final reloj = Stopwatch()..start();
    final r = await revisar(m, c, yo: Side.white, base: b, ms: 3000, msCritico: 10000).toList();
    expect(reloj.elapsedMilliseconds, lessThan(12000)); // sin libro serían 30 segundos o más
    expect(r[6].clase, Clase.gambito);
    expect(r[6].critica, isFalse);
    expect(r.every((x) => x.enLibro), isTrue);
  });

  group('del libro a las lecciones', () {
    const c = ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'b1c3', 'g8f6', 'f3e5', 'c6e5', 'd2d4', 'e5g6', 'e4e5', 'f6g8'];
    final l = Libro(h.slug, h.nombre, h.inicio, Side.white, 0);
    late Evolucion e;
    late Base b;
    setUp(() async {
      b = await baseDePrueba();
      e = Evolucion(b, m);
    });
    tearDown(() => b.db.close());

    Future<List<Leccion>> en(List<String> js) async => [
          for (final f in await b.db.rawQuery(
              "SELECT l.*, p.epd FROM lessons l JOIN positions p ON p.id=l.position_id WHERE p.epd=? AND l.active=1 AND l.mode='mejorar'",
              [epdDe(jugarTodas(js))])) Leccion(f)
        ];
    Future<void> pensar(List<String> js, List<(String, int)> ls) async {
      await b.recordar(epdDe(jugarTodas(js)), [for (final (u, cp) in ls) Linea(u, cp, u, 25)], msLibro);
      await b.db.insert('book_positions', {'book_id': l.id, 'epd': epdDe(jugarTodas(js))});
    }

    test('corrige la lección que contradice, conserva la caja y la pasa a repaso', () async {
      final y = (await en(c)).single;
      final otras = [for (final u in ['h2h4', 'a2a3', 'b2b3']) if (u != y.solucion) u].take(3).toList();
      await b.db.insert('srs_progress', {'lesson_id': y.id, 'box': 4, 'due_day': hoy + 9, 'reps': 5});
      await pensar(c, [(otras[0], 150), (otras[1], 140), (otras[2], -300)]);
      expect(await e.ensenarPosicion(l, c, 3), (0, 1));
      final z = (await en(c)).single;
      expect((z.id, z.solucion), (y.id, otras[0]));
      expect(z.aceptadas, [otras[0], otras[1]]); // la tercera pierde, y la vieja no llega ni a esa
      expect(z.explicacion, allOf(contains('Tu libro: +1,5'), contains('Antes la lección pedía')));
      final s = (await b.db.query('srs_progress', where: 'lesson_id=?', whereArgs: [y.id])).single;
      expect((s['box'], s['due_day'], s['reps']), (4, hoy, 5));
      expect(await e.ensenarPosicion(l, c, 3), (0, 0)); // una sola vez
    });

    test('crea la que falta, una sola, con la mejor jugada', () async {
      final js = [...c, 'h2h3', 'a7a6']; // nadie la ha jugado
      expect(await en(js), isEmpty);
      await pensar(js, [('f1c4', 60), ('d1f3', 55), ('a2a3', -200)]);
      expect(await e.ensenarPosicion(l, js, 10), (1, 0));
      expect(await e.ensenarPosicion(l, js, 10), (0, 0));
      final z = (await en(js)).single;
      expect((z.solucion, z.aperturaId, z.aceptadas.join(' ')), ('f1c4', 'halloween', 'f1c4 d1f3'));
      // Un cálculo más largo que cambia de idea la corrige.
      await b.recordar(epdDe(jugarTodas(js)), [const Linea('d1f3', 90, 'd1f3', 30), const Linea('f1c4', 20, 'f1c4', 30)], msLibroCritico);
      expect(await e.ensenarPosicion(l, js, 10), (0, 1));
      expect((await en(js)).single.solucion, 'd1f3');
    });

    test('no toca tu gambito, tus líneas propias ni el turno del rival', () async {
      final antes = h.inicio.sublist(0, 6);
      await pensar(antes, [('f1b5', 40), ('d2d4', 30), ('a2a3', 0)]);
      expect(await e.ensenarPosicion(l, antes, 1), (0, 0));
      await pensar(h.inicio, [('c6e5', 190), ('f6e4', -80), ('f8c5', -190)]);
      expect(await e.ensenarPosicion(l, h.inicio, 1), (0, 0));
      final y = (await en(c)).single;
      await b.db.update('lessons', {'kind': 'propia'}, where: 'id=?', whereArgs: [y.id]);
      await pensar(c, [('h2h4', 150), ('a2a3', 140), ('b2b3', -300)]);
      await e.ensenarPosicion(l, c, 3);
      expect((await en(c)).where((x) => x.id == y.id).single.solucion, y.solucion);
    });

    test('una jugada fuera del libro vale como mucho lo que su tercera línea', () {
      const x = Pensado([Linea('a', 100, 'a', 20), Linea('b', 50, 'b', 20), Linea('c', -100, 'c', 20)], msLibro);
      expect(conLibro(x, 'z', const Linea('z', 80, 'z', 9))!.last.cp, -100);
      expect(conLibro(x, 'z', const Linea('z', -400, 'z', 9))!.last.cp, -400);
      expect(conLibro(x, 'b', null), x.lineas);
    });
  });
}
