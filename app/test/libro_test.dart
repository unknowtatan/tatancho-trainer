import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/base.dart';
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
    expect(reloj.elapsedMilliseconds, lessThan(2000)); // todo salió de la memoria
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
}
