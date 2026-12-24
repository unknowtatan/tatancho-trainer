import 'dart:io';
import 'dart:math';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/calculo.dart';
import 'package:tatancho_trainer/ejercicios.dart';
import 'package:tatancho_trainer/pantallas/calculo.dart';
import 'package:tatancho_trainer/plan.dart';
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

  test('la profundidad sube con cuatro aciertos y baja con dos fallos, dentro de sus límites', () {
    var h = const Hondura();
    for (var i = 0; i < 3; i++) {
      h = h.tras(true);
    }
    expect(h.jugadas, 2);
    h = h.tras(true);
    expect((h.jugadas, h.racha), (3, 0));
    h = h.tras(false);
    expect(h.jugadas, 3);
    expect(h.tras(true).tras(false).jugadas, 3); // un acierto corta la mala racha
    expect(h.tras(false).jugadas, 2);
    expect(const Hondura(2, -1).tras(false).jugadas, 2);
    expect(const Hondura(4, 3).tras(true).jugadas, 4);
    expect('${Hondura.de('3:2')}', '3:2');
    expect('${Hondura.de('basura')}', '2:0');
    expect('${Hondura.de(null)}', '2:0');
  });

  test('las opciones son legales, distintas, incluyen la buena y ninguna otra gana con mate', () async {
    final fs = await c.db.rawQuery("SELECT * FROM exercises WHERE id IN (SELECT id FROM exercises ORDER BY id LIMIT 400)");
    final azar = Random(5);
    for (final e in fs.map(Ejercicio.fila)) {
      for (var k = 1; k < e.jugadas.length; k += 2) {
        final p = jugarTodas(e.jugadas.take(k), e.antes), o = opciones(p, e.jugadas[k], azar);
        expect(o, contains(e.jugadas[k]), reason: e.id);
        expect(o.toSet().length, o.length);
        expect(o.map((u) => san(p, u)).toSet().length, o.length, reason: '${e.id}: textos repetidos');
        expect(o.length, inInclusiveRange(1, 4));
        for (final u in o) {
          expect(p.isLegal(NormalMove.fromUci(u)), isTrue, reason: '${e.id} $u');
          if (u != e.jugadas[k]) expect(resuelve(p, u, e.jugadas[k]), isFalse, reason: '${e.id} $u');
        }
      }
    }
  });

  test('los ejercicios tienen el largo pedido y no mueven el nivel', () async {
    await b.ponerNivel(Grupo.tactica, 1700);
    for (final h in [2, 3, 4]) {
      await b.ponerMeta('calculo', '$h:0');
      final e = (await b.paraCalcular(c, azar: Random(h)))!;
      expect(e.jugadas.length, 2 * h);
      expect(e.tema.grupo, Grupo.tactica);
      expect((e.rating - 1550).abs(), lessThanOrEqualTo(600));
      final antes = await b.niveles();
      await b.anotarCalculo(e, acierto: false);
      expect(await b.niveles(), antes);
    }
    expect((await b.db.query('exercise_log')).every((f) => f['due_day'] == hoy + 1), isTrue);
  });

  testWidgets('las piezas no se mueven mientras se calcula, y al final se ve la línea', (t) async {
    t.view.physicalSize = const Size(960, 2142);
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.reset);
    await t.runAsync(() async => App.paraPruebas(b, await motorDePrueba()));
    Ejercicio e(String id) => Ejercicio.fila({
          'id': id, 'fen': '3r2k1/5ppp/8/8/8/7P/3R1PP1/3R2K1 b - - 0 1', 'moves': 'h7h6 d2d8 g8h7 d8d7', 'rating': 1500, 'theme': 'mate'});
    final cola = [e('a'), e('b')], notas = <bool>[];
    await t.pumpWidget(MaterialApp(theme: Tema.claro.material, home: PantallaCalculo(azar: Random(2),
        siguiente: () async => cola.isEmpty ? null : cola.removeAt(0),
        responder: (_, bien) async {
          notas.add(bien);
          return Hondura(bien ? 3 : 2);
        })));
    String fen() => t.widget<Tablero>(find.byType(Tablero)).c.pos.fen;
    void toca(String u) => t.widget<Tablero>(find.byType(Tablero)).alJugar!(u);
    await t.pump();
    await t.pump();
    final quieta = fen();
    toca('d2d8');
    await t.pump();
    expect(fen(), quieta);
    expect(find.textContaining('Las piezas siguen quietas'), findsOneWidget);
    expect(find.textContaining('Va: '), findsOneWidget);
    await t.tap(find.text(san(jugarTodas(['d2d8', 'g8h7'], Chess.fromSetup(Setup.parseFen(quieta))), 'd8d7')));
    await t.pump();
    expect(find.text('¡Línea completa!'), findsOneWidget);
    expect(notas, [true]);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(fen(), isNot(quieta));
    expect(find.textContaining('ahora serán 3 jugadas'), findsOneWidget);
    await t.tap(find.text('Continuar'));
    await t.pump();
    await t.pump();
    toca('g1h2');
    await t.pump();
    expect(find.text('Aquí se te fue la línea'), findsOneWidget);
    expect(find.textContaining('La buena: '), findsOneWidget);
    expect(notas, [true, false]);
    await t.pump(const Duration(seconds: 4));
    await t.tap(find.text('Continuar'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    expect(find.text('Cálculo terminado'), findsOneWidget);
    expect(find.textContaining('1 de 2 líneas'), findsOneWidget);
    expect(((await t.runAsync(() => b.plan()))!).hechas[Area.tactica], 1);
    await t.pump(const Duration(seconds: 2));
    expect(t.takeException(), isNull);
  });
}
