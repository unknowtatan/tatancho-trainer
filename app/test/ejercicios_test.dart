import 'dart:io';
import 'dart:math';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/ejercicios.dart';
import 'package:tatancho_trainer/pantallas/tactica.dart';
import 'package:tatancho_trainer/tablero.dart';
import 'package:tatancho_trainer/tema.dart';

import 'ayudas.dart';

void main() {
  late Base b;
  late Coleccion c;
  setUpAll(() async {
    sqfliteFfiInit();
    c = Coleccion(await databaseFactoryFfiNoIsolate.openDatabase(File('assets/ejercicios.db').absolute.path,
        options: OpenDatabaseOptions(readOnly: true)));
  });
  setUp(() async => b = await baseDePrueba());
  tearDown(() => b.db.close());
  tearDownAll(() => c.db.close());

  test('hay material de todos los temas en los niveles que importan', () async {
    for (final m in Motivo.values) {
      for (final r in [1200, 1500, 1800, 2100]) {
        final n = (await c.db.rawQuery('SELECT COUNT(*) n FROM exercises WHERE theme=? AND rating BETWEEN ? AND ?', [m.name, r - 150, r + 150])).single['n'] as int;
        expect(n, greaterThan(40), reason: '${m.name} $r');
      }
    }
  });

  test('dartchess entiende las jugadas de la colección igual que la app', () async {
    final fs = await c.db.rawQuery('SELECT * FROM exercises WHERE id IN (SELECT id FROM exercises ORDER BY id LIMIT 1500)');
    for (final e in fs.map(Ejercicio.fila)) {
      var p = e.antes;
      for (final u in e.jugadas) {
        final m = NormalMove.fromUci(u);
        expect(p.isLegal(m), isTrue, reason: '${e.id} $u');
        expect(uciDe(p, m), u, reason: '${e.id}: lo que se toca en el tablero debe compararse igual');
        p = jugar(p, u);
      }
    }
  });

  test('el nivel sube al acertar, baja al fallar y un repaso no lo mueve', () async {
    expect(nivelTras(1500, 20, 1500, true), 1514);
    expect(nivelTras(1500, 20, 1500, false), 1486);
    expect(nivelTras(1500, 0, 1500, true), 1530);
    final e = (await c.cerca(Motivo.horquilla, 1500, {}, Random(1)))!;
    final n = await b.anotarEjercicio(e, acierto: false);
    expect(n, lessThan(1500));
    expect(await b.ejerciciosPendientes(), 0); // vuelve mañana, no hoy
    await b.db.update('exercise_log', {'due_day': hoy});
    expect(await b.ejerciciosPendientes(), 1);
    expect((await b.tanda(c, grupo: Grupo.tactica, azar: Random(1))).first.id, e.id);
    expect((await b.tanda(c, grupo: Grupo.finales, azar: Random(1))).any((x) => x.id == e.id), isFalse);
    // Repasos bien hechos: 3, 7 y 16 días, y se retira.
    for (final dias in [3, 7, 16, null]) {
      expect(await b.anotarEjercicio(e, acierto: true), n);
      expect((await b.db.query('exercise_log')).single['due_day'], dias == null ? null : hoy + dias);
    }
    expect((await b.resumen()).xpHoy, 42);
  });

  test('una tanda no repite, respeta el tema y se acerca al nivel', () async {
    await b.ponerNivel(Grupo.tactica, 1800);
    final t = await b.tanda(c, grupo: Grupo.tactica, azar: Random(3));
    expect(t.length, 8);
    expect(t.map((e) => e.id).toSet().length, 8);
    expect(t.every((e) => e.tema.grupo == Grupo.tactica && (e.rating - 1800).abs() <= 150), isTrue);
    expect((await b.tanda(c, tema: Motivo.torres, azar: Random(3))).every((e) => e.tema == Motivo.torres), isTrue);
  });

  test('un tema solo es flojo cuando hay con qué medirlo', () async {
    await b.ponerNivel(Grupo.tactica, 1500);
    final ts = Motivo.values.where((m) => m.grupo == Grupo.tactica).toList();
    expect(temasFlojos(await b.niveles(), ts), isEmpty); // recién hecho el examen
    await b.db.rawUpdate("UPDATE exercise_level SET n=5, rating=1500");
    await b.db.rawUpdate("UPDATE exercise_level SET rating=1200 WHERE theme='sacrificio'");
    expect(temasFlojos(await b.niveles(), ts).first, Motivo.sacrificio);
  });

  test('el examen encuentra el nivel de quien responde', () async {
    // Alguien que resuelve todo por debajo de su fuerza y falla lo demás.
    for (final fuerza in [1000, 1500, 2100]) {
      final d = await baseDePrueba(), x = Examen(d, c, azar: Random(fuerza));
      var n = 0;
      for (Ejercicio? e; (e = await x.siguiente()) != null; n++) {
        await x.responder(e!, e.rating <= fuerza);
      }
      expect(n, Examen.total);
      expect(x.nivel[Grupo.tactica], closeTo(fuerza, 200));
      expect(x.nivel[Grupo.finales], closeTo(fuerza, 260));
      final niv = await d.niveles();
      expect(niv.length, Motivo.values.length);
      expect(niv[Motivo.torres]!.rating, x.nivel[Grupo.finales]);
      await d.db.close();
    }
  });

  testWidgets('se resuelve en pantalla: fallar dos veces enseña la solución, acertar avanza', (t) async {
    t.view.physicalSize = const Size(1000, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(() async => App.paraPruebas(b, await motorDePrueba()));
    Ejercicio e(String id) => Ejercicio.fila({
          // Mate del pasillo en dos: la torre se entrega y la otra remata.
          'id': id, 'fen': '3r2k1/5ppp/8/8/8/7P/3R1PP1/3R2K1 b - - 0 1', 'moves': 'h7h6 d2d8 g8h7 d8d7', 'rating': 1500, 'theme': 'mate'});
    final cola = [e('a'), e('b')], notas = <bool>[];
    await t.pumpWidget(MaterialApp(theme: Tema.claro.material, home: PantallaEjercicio(
        titulo: 'Prueba', total: 2, siguiente: () async => cola.isEmpty ? null : cola.removeAt(0),
        responder: (_, bien) async {
          notas.add(bien);
          return 1500;
        })));
    Future<void> toca(String uci) async {
      t.widget<Tablero>(find.byType(Tablero)).alJugar!(uci);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Juegan blancas'), findsOneWidget);
    await toca('g1h2');
    expect(find.textContaining('Te queda un intento'), findsOneWidget);
    await toca('g1f1');
    expect(find.textContaining('Vuelve mañana'), findsOneWidget);
    expect(notas, [false]); // se anota una sola vez
    await t.pump(const Duration(seconds: 4));
    await t.tap(find.text('Continuar'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await toca('d2d8');
    await toca('d8d7');
    expect(find.text('¡Resuelto!'), findsOneWidget);
    expect(notas, [false, true]);
    await t.tap(find.text('Continuar'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    expect(find.text('Tanda terminada'), findsOneWidget);
    expect(find.textContaining('1 de 2 a la primera'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    expect(t.takeException(), isNull);
  });
}
