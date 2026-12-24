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

  test('el libro crece desde su posición, se pausa, retoma y no repite cálculos', () async {
    final l = await b.guardarLibro(Libro(h.slug, h.nombre, h.inicio, Side.white, 12));
    expect((await b.libros()).single.inicio, h.inicio);
    final cinco = await b.recorrer(l, motor: m, ms: 60).take(5).toList();
    expect(cinco.first, (1, h.inicio));
    expect(await b.recorrer(l, ms: 60).length, 5); // sin motor solo cuenta lo guardado
    final todas = await b.recorrer(l, motor: m, ms: 60).toList();
    expect(todas.length, 12);
    expect(todas.take(5).map((x) => x.$2), cinco.map((x) => x.$2)); // mismo orden
    for (final (_, js) in todas) {
      expect(js.take(h.inicio.length), h.inicio);
      expect(() => jugarTodas(js), returnsNormally);
    }
    final reloj = Stopwatch()..start();
    expect(await b.recorrer(l, motor: m, ms: 60).length, 12);
    expect(reloj.elapsedMilliseconds, lessThan(500)); // todo salió de la memoria
  });

  test('el Grand Prix llega a f4 aunque Stockfish prefiera otra apertura', () async {
    final g = ramas[2];
    final js = await b.recorrer(Libro(g.slug, g.nombre, g.inicio, Side.white, 8), motor: m, ms: 60).map((x) => x.$2).toList();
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
    }
    final reloj = Stopwatch()..start();
    final r = await revisar(m, c, yo: Side.white, base: b, ms: 3000, msCritico: 10000).toList();
    expect(reloj.elapsedMilliseconds, lessThan(12000)); // sin libro serían 30 segundos o más
    expect(r[6].clase, Clase.gambito);
    expect(r[6].critica, isFalse);
    expect(r.every((x) => x.enLibro), isTrue);
  });
}
