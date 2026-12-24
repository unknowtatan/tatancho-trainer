import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/errores.dart';
import 'package:tatancho_trainer/pantallas/plan.dart';
import 'package:tatancho_trainer/pantallas/revision.dart';
import 'package:tatancho_trainer/pensar.dart';
import 'package:tatancho_trainer/plan.dart';
import 'package:tatancho_trainer/revision.dart';
import 'package:tatancho_trainer/tema.dart';

import 'ayudas.dart';

void main() {
  late Base b;
  setUp(() async => b = await baseDePrueba());
  tearDown(() => b.db.close());

  // 10 partidas con jugadas en cada fase que ceden [a], [m] y [f] puntos.
  Diagnostico dx(double a, double m, double f, {int n = 10}) => Diagnostico([
        for (var i = 0; i < n; i++)
          Estudiada({'points': 0.0, 'ending': 'mate', 'course': null, 'best_cp': 0, 'last_cp': 0,
            'moves': [for (var k = 0; k < 10; k++) for (final (j, x) in [a, m, f].indexed) '$j:$x:0'].join(' ')})
      ], const []);

  test('la semana empieza el lunes', () {
    final lunes = diaDe(DateTime(2026, 12, 21)); // fue lunes
    for (var i = 0; i < 7; i++) {
      expect(lunesDe(lunes + i), lunes);
    }
    expect(lunesDe(lunes + 7), lunes + 7);
  });

  test('el plan siempre suma lo mismo, no olvida nada y sigue a los errores', () {
    for (final (a, m, f) in [(1.0, 1.0, 1.0), (9.0, 1.0, 0.0), (0.0, 0.0, 9.0), (2.0, 7.0, 1.0)]) {
      final x = Plan.de(dx(a, m, f), const {});
      expect(x.personal, isTrue);
      expect(x.total, sesionesSemana);
      expect(x.metas.length, Area.values.length);
      expect(x.metas.values.every((n) => n >= 1), isTrue);
    }
    int meta(Diagnostico d, Area a) => Plan.de(d, const {}).metas[a]!;
    expect(meta(dx(1, 1, 9), Area.finales), greaterThan(meta(dx(9, 1, 1), Area.finales)));
    expect(meta(dx(9, 1, 1), Area.aperturas), greaterThan(meta(dx(1, 9, 1), Area.aperturas)));
    expect(Plan.de(dx(1, 1, 9), const {}).motivo, contains('final'));
    final poco = Plan.de(dx(1, 1, 9, n: 9), const {});
    expect(poco.personal, isFalse); // con pocas partidas no se saca conclusión
    expect(poco.total, sesionesSemana);
  });

  test('lo hecho avanza el plan, y pasarse de una meta no tapa otra', () async {
    for (var i = 0; i < 9; i++) {
      await b.anotarActividad(Area.aperturas);
    }
    await b.db.insert('activity', {'day': lunesDe(hoy) - 1, 'area': 'finales', 'n': 5}); // la semana pasada no cuenta
    final x = await b.plan();
    expect(x.cumplidas, x.metas[Area.aperturas]);
    expect(x.sigue, isNot(Area.aperturas));
    expect(x.hechas[Area.finales], isNull);
    final todo = Plan(x.metas, x.metas, personal: false);
    expect(todo.sigue, isNull);
    expect(todo.cumplidas, todo.total);
  });

  test('los momentos señalados se guardan una vez y se resumen', () async {
    expect(await b.momentos(), (0, 0, null));
    await b.anotarMomento('g1', 20, Pensamiento.prisa, 21);
    await b.anotarMomento('g1', 5, Pensamiento.plan, 21); // la primera respuesta es la que vale
    await b.anotarMomento('g2', 20, Pensamiento.prisa, 30);
    expect(await b.momentos(), (2, 1, Pensamiento.prisa));
  });

  testWidgets('primero pregunta, sin revelar nada; después compara', (t) async {
    t.view.physicalSize = const Size(960, 2142);
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.reset);
    final m = (await t.runAsync(motorDePrueba))!;
    App.paraPruebas(b, m);
    // 11.Cxe5 entrega el caballo por un peón.
    final p = Partida.dePgn('[White "yo"]\n[Black "Rival"]\n[Result "0-1"]\n\n'
        '1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. c3 Nf6 5. d3 d6 6. O-O O-O 7. Re1 a6 8. Bb3 Ba7 9. h3 h6 10. Nbd2 Be6 11. Nxe5 Nxe5 0-1', 'yo');
    final rs = (await t.runAsync(() => revisar(m, p.jugadas, yo: p.lado, base: b, ms: 120).toList()))!;
    await t.pumpWidget(MaterialApp(theme: Tema.claro.material,
        home: PantallaRevision(p, analisis: (ms, desde) => Stream.fromIterable(rs.skip(desde)))));
    await t.pumpAndSettle();
    expect(find.text('¿En qué jugada cambió la partida?'), findsOneWidget);
    expect(find.textContaining('error', findRichText: true), findsNothing);
    expect(find.textContaining('??'), findsNothing);
    final ficha = find.text('11.Cxe5');
    await t.ensureVisible(ficha);
    await t.tap(ficha);
    await t.pumpAndSettle();
    await t.tap(find.text('Fue aquí'));
    await t.pumpAndSettle();
    expect(find.text('¿Qué te pasó en 11.Cxe5?'), findsOneWidget);
    await t.tap(find.text('No vi su respuesta'));
    await t.pumpAndSettle();
    expect(find.text('Viste el momento clave'), findsOneWidget);
    await t.drag(find.byType(ListView).first, const Offset(0, -300));
    await t.pumpAndSettle();
    expect(find.textContaining('Así fue la partida'), findsOneWidget);

    // Se puede apagar.
    App.i.preguntar = false;
    await t.pumpWidget(MaterialApp(key: UniqueKey(), theme: Tema.claro.material,
        home: PantallaRevision(p, analisis: (ms, desde) => Stream.fromIterable(rs.skip(desde)))));
    await t.pumpAndSettle();
    expect(find.text('¿En qué jugada cambió la partida?'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('la tarjeta del plan muestra la semana', (t) async {
    t.view.physicalSize = const Size(960, 2142);
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.reset);
    App.paraPruebas(b, (await t.runAsync(motorDePrueba))!);
    await t.runAsync(() => b.anotarActividad(Area.tactica));
    await t.pumpWidget(MaterialApp(theme: Tema.negro.material, home: const Scaffold(body: SingleChildScrollView(child: TarjetaPlan()))));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump();
    }
    expect(find.text('1 de $sesionesSemana'), findsOneWidget);
    await t.tap(find.text('Ver toda la semana'));
    await t.pump();
    expect(find.text('1 de 4'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
