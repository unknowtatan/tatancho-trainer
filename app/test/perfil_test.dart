import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/cursos.dart';
import 'package:tatancho_trainer/ejercicios.dart';
import 'package:tatancho_trainer/errores.dart';
import 'package:tatancho_trainer/evolucion.dart';
import 'package:tatancho_trainer/lichess.dart';
import 'package:tatancho_trainer/pantallas/bienvenida.dart';
import 'package:tatancho_trainer/pantallas/inicio.dart';
import 'package:tatancho_trainer/pantallas/partida_nivel.dart';
import 'package:tatancho_trainer/pantallas/perfil.dart';
import 'package:tatancho_trainer/perfil.dart';
import 'package:tatancho_trainer/personaje.dart';
import 'package:tatancho_trainer/tablero.dart';
import 'package:tatancho_trainer/tema.dart';

import 'ayudas.dart';

void main() {
  late Base b;
  setUp(() async => b = await baseDePrueba());
  tearDown(() => b.db.close());

  Future<void> estudiar(int n, {String ritmo = 'blitz', double cede = 5}) async {
    for (var i = 0; i < n; i++) {
      await b.db.insert('studied_games', {
        'game_id': 'g$i$ritmo', 'played_ms': i, 'speed': ritmo, 'side': i.isEven ? 'w' : 'b', 'rival': 'x', 'points': 1.0, 'ending': 'mate',
        'best_cp': 0, 'last_cp': 0, 'moves': [for (var f = 0; f < 3; f++) for (var k = 0; k < 8; k++) '$f:$cede:0'].join(' '),
      });
    }
  }

  test('ceder menos es más Elo, y con pocas partidas no se aleja del nivel general', () {
    for (final f in [Fase.apertura, Fase.medio]) {
      final bien = eloPorLoQueCede(f, 1, 50, 1600), mal = eloPorLoQueCede(f, 12, 50, 1600);
      expect(bien.$1, greaterThan(1600));
      expect(mal.$1, lessThan(1600));
      expect((eloPorLoQueCede(f, 1, 5, 1600).$1 - 1600).abs(), lessThan(bien.$1 - 1600));
      expect(eloPorLoQueCede(f, 1, 200, 1600).$2, lessThan(eloPorLoQueCede(f, 1, 5, 1600).$2));
    }
  });

  test('un premio pide crecer o ser bueno, y un dato flojo no premia', () {
    Arista a(int e, {bool firme = true}) => Arista(Eje.medio, e, 0, '', firme: firme);
    expect(nivelDeArista(a(1500), 1500).$1, 0);
    expect(nivelDeArista(a(1551), 1500).$1, 1);
    expect(nivelDeArista(a(1650), 1650).$1, 1); // ya es bueno
    expect(nivelDeArista(a(2300), 2250).$1, 3);
    expect(nivelDeArista(a(2300, firme: false), 1500).$1, 0);
    for (var e = 600; e < 2600; e += 7) {
      for (final i in [600, 1200, 1590, 1890, 2190]) {
        final (n, f, t) = nivelDeArista(a(e), i);
        expect(n, inInclusiveRange(0, 3));
        expect(f, inInclusiveRange(0, 1));
        expect(t, isNotEmpty);
      }
    }
    expect(nivelDeCurso(300, 9, 0).$1, 0);
    expect(nivelDeCurso(300, 10, 0).$1, 1);
    expect(nivelDeCurso(300, 40, 30).$1, 2);
    expect(nivelDeCurso(300, 100, 80).$1, 3);
    expect(nivelDeCurso(6, 6, 6).$1, 3); // un curso corto también se completa
    expect(nivelDeCurso(0, 0, 0).$1, 0);
  });

  test('el perfil sale de las partidas de verdad y lo ganado no se pierde', () async {
    final texto = await File('assets/partidas.txt').readAsString();
    await b.sembrarPartidas(texto);
    await b.sembrarPartidas(texto);
    expect((await b.db.query('played_games')).length, 3000);
    await estudiar(24, ritmo: 'bullet');
    await b.ponerNivel(Grupo.tactica, 1500);
    var x = await b.perfil();
    expect(x.aristas.firstWhere((a) => a.eje == Eje.medio).elo, isNull); // el bullet no sirve para esto
    await estudiar(24);
    x = await b.perfil();
    Arista de(Eje e) => x.aristas.firstWhere((a) => a.eje == e);
    expect(x.aristas.map((a) => a.eje), Eje.values);
    expect(de(Eje.blancas).elo, inInclusiveRange(1300, 2000));
    expect(de(Eje.negras).elo, inInclusiveRange(1300, 2000));
    expect(de(Eje.medio).elo, isNotNull);
    expect(de(Eje.tactica).firme, isFalse); // solo el examen
    expect(x.premios.length, 10);
    expect(x.premios.map((p) => p.prenda).toSet().length, 10);
    // Dominar líneas del Halloween gana la cachucha, una sola vez.
    final ls = await b.db.rawQuery("SELECT l.id FROM lessons l JOIN positions p ON p.id=l.position_id WHERE l.active=1 AND l.opening_id='halloween' AND l.kind='maestro' AND p.side='w' LIMIT 30");
    for (final l in ls) {
      await b.db.insert('srs_progress', {'lesson_id': l['id'], 'box': 4, 'due_day': hoy});
    }
    final nuevos = await b.repartirPremios();
    final c = nuevos.firstWhere((p) => p.id == 'curso:halloween');
    expect((c.prenda, c.nivel), (Prenda.cachucha, 2));
    expect(await b.repartirPremios(), isEmpty);
    await b.db.delete('srs_progress');
    x = await b.perfil();
    final y = x.premios.firstWhere((p) => p.id == 'curso:halloween');
    expect((y.nivel, y.puesta), (2, true));
    // Dos prendas del mismo lugar no se llevan a la vez.
    await b.db.delete('rewards');
    for (final id in ['eje:apertura', 'eje:negras']) {
      await b.db.insert('rewards', {'id': id, 'level': 1, 'day': hoy, 'worn': 0});
      final ps = (await b.perfil()).premios;
      await b.vestir(ps.firstWhere((p) => p.id == id), ps, true);
    }
    expect((await b.perfil()).premios.where((p) => p.puesta).map((p) => p.prenda), [Prenda.mochila]);
  });

  test('otra persona no recibe las partidas del paquete, y sus cursos tienen prendas distintas', () async {
    await b.empezarCon('Tatancho', local: true); // mismo nombre, otra persona
    expect(await b.meta('ajeno'), '1');
    expect(await b.sinLichess(), isTrue);
    await b.sembrarPartidas('no\tse\tlee');
    expect(await b.db.query('played_games'), isEmpty);
    final m = await motorDePrueba();
    await expectLater(Evolucion(b, m).sincronizar(Lichess()), throwsA(anything));
    final x = await b.perfil();
    expect(x.local, isTrue);
    expect(x.faltanPartidas, isFalse);
    expect(x.general, 1100);
    expect(x.puntos, 0);
    expect(x.etapa, 'Potrillo');
  });

  test('las partidas de la app se guardan, se estudian y dan un nivel', () async {
    final m = await motorDePrueba();
    await b.empezarCon('Ana', local: true);
    await b.ponerMeta('nivel_dicho', '700');
    final sans = 'e4 e5 Bc4 Nc6 Qh5 Nf6 Qxf7#'.split(' ');
    final g = await b.guardarLocal(sans, Side.black, 'Nivel 1', ganador: 'white', estado: 'mate');
    expect((g.blancas, g.negras, g.puntos('Ana'), g.corta), ('Nivel 1', 'Ana', 0.0, false));
    final (graves, lecciones) = await Evolucion(b, m).estudiarPartida(g, 'Ana', ms: 80, msFondo: 200);
    expect(graves, greaterThan(0));
    expect(lecciones, greaterThan(0));
    final l = (await b.db.query('lessons', where: "created_by='app'")).first;
    expect(l['master_ref'], isNull);
    expect((await Evolucion(b, m).misPartidas(Lichess(), max: 5)).single.id, g.id);
    await estudiar(20, ritmo: 'local', cede: 2);
    final x = await b.perfil();
    expect(x.general, greaterThan(700));
    expect(x.aristas.firstWhere((a) => a.eje == Eje.blancas).elo, isNotNull);
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('cada nivel del rival responde con jugadas legales y el bajo se equivoca más', () async {
    final m = await motorDePrueba(), azar = math.Random(3);
    final p = jugarTodas('e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 f3g5'.split(' '));
    final distintas = <int, Set<String>>{1: {}, 5: {}};
    for (var i = 0; i < 12; i++) {
      for (final n in [1, 5]) {
        final u = await jugadaFacil(m, p, n, azar);
        expect(p.isLegal(NormalMove.fromUci(u)), isTrue);
        distintas[n]!.add(u);
      }
    }
    expect(distintas[1]!.length, greaterThan(distintas[5]!.length));
    expect(eloBot(6), 1320);
    expect(eloBot(10), lessThan(3190));
  });

  // Dibuja las pantallas con la letra real para poder mirarlas.
  Future<void> letra() async {
    final d = '${Platform.environment['FLUTTER_ROOT'] ?? 'C:/Users/unkno/Herramientas/flutter'}/bin/cache/artifacts/material_fonts';
    for (final (n, fs) in [('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf']), ('MaterialIcons', ['materialicons-regular.otf'])]) {
      final c = FontLoader(n);
      for (final f in fs) {
        final x = File('$d/$f');
        if (x.existsSync()) c.addFont(Future.value(ByteData.sublistView(x.readAsBytesSync())));
      }
      await c.load();
    }
  }

  Future<void> foto(WidgetTester t, String n) => t.runAsync(() async {
        final d = Directory('../data/salida');
        if (!d.existsSync()) return;
        final o = t.renderObject(find.byType(RepaintBoundary).first) as RenderRepaintBoundary;
        final im = await o.toImage(pixelRatio: 1.5);
        File('${d.path}/$n.png').writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });

  Future<void> esperar(WidgetTester t, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('la pantalla de perfil cabe en los dos temas, vacía y llena', (t) async {
    t.view.physicalSize = const Size(960, 5400);
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      await letra();
      App.paraPruebas(b, await motorDePrueba());
      await b.sembrarPartidas(File('assets/partidas.txt').readAsStringSync());
    });
    Widget app(Tema x) => RepaintBoundary(child: MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: x.material, home: const PantallaPerfil()));
    await t.pumpWidget(app(Tema.negro));
    await esperar(t);
    expect(find.text('Tus fortalezas'), findsOneWidget);
    expect(find.text('Potrillo'), findsOneWidget);
    expect(t.takeException(), isNull);
    await foto(t, 'perfil-negro');
    await t.runAsync(() async {
      await estudiar(24, cede: 3);
      await b.ponerNivel(Grupo.tactica, 1720);
      await b.ponerNivel(Grupo.finales, 1540);
      await b.db.update('exercise_level', {'n': 6});
      await b.db.delete('skill_start'); // el primer dibujo ya fijó algunos
      await b.db.delete('rewards');
      for (final (i, id) in ['curso:halloween', 'curso:chigorin', 'curso:grand-prix', 'eje:tactica', 'eje:medio'].indexed) {
        await b.db.insert('rewards', {'id': id, 'level': 1 + i % 3, 'day': hoy, 'worn': 1});
      }
      for (final (i, e) in Eje.values.indexed) {
        await b.db.insert('skill_start', {'axis': e.name, 'elo': 1480 + 20 * i, 'day': hoy - 30});
      }
    });
    await t.pumpWidget(app(Tema.claro));
    await esperar(t);
    expect(find.byType(Arana), findsOneWidget);
    expect(find.text('Cuando empezaste'), findsOneWidget);
    expect(t.takeException(), isNull);
    await foto(t, 'perfil-claro');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('estreno sin Lichess: nombre, nivel, curso y primera partida', (t) async {
    t.view.physicalSize = const Size(960, 2142);
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      await letra();
      App.paraPruebas(b, await motorDePrueba());
    });
    var entro = 0;
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, theme: Tema.negro.material, home: Bienvenida(() => entro++))));
    await t.tap(find.text('No tengo Lichess'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Ana María');
    await t.tap(find.text('Estoy empezando'));
    await t.pump();
    expect(find.byType(Personaje), findsOneWidget);
    await foto(t, 'sin-lichess');
    await t.scrollUntilVisible(find.text('Empezar').last, 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Empezar').last);
    await esperar(t, 40);
    expect(entro, 1);
    expect(App.i.local, isTrue);
    expect(find.textContaining('Elige una apertura para empezar'), findsOneWidget);
    await t.tap(find.text('Gambito Halloween'));
    await t.pump();
    await t.tap(find.text('Armar curso'));
    await esperar(t);
    expect((await t.runAsync(() => b.cursos()))!.single.slug, 'halloween');
    expect(await t.runAsync(() => b.meta('nivel_bot')), '1');

    // Inicio para alguien nuevo.
    final r = (await t.runAsync(() => b.resumen()))!;
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, theme: Tema.claro.material, home: Scaffold(body: ListView(children: [Inicio(r, irAProgreso: () {})])))));
    await esperar(t);
    expect(find.text('Tus primeros pasos'), findsOneWidget);
    expect(t.takeException(), isNull);
    await foto(t, 'inicio-nuevo');

    // Una partida: se rinde tras unas jugadas y queda guardada.
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: Tema.claro.material, home: const PantallaPartidaNivel(nivel: 6, yo: Side.white))));
    await t.pump();
    t.widget<Tablero>(find.byType(Tablero)).alJugar!('e2e4');
    await esperar(t, 40);
    expect(find.textContaining('Tu turno'), findsOneWidget);
    await foto(t, 'partida-nivel');
    await t.tap(find.text('Rendirme'));
    await esperar(t);
    expect(find.text('Otra partida'), findsOneWidget);
    final g = (await t.runAsync(() => b.partidasLocales(5)))!.single;
    expect((g.sans.length, g.estado, g.puntos('Ana María')), (2, 'resign', 0.0));
    expect(await t.runAsync(() => b.meta('nivel_bot')), '5');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 8));
  }, timeout: const Timeout(Duration(minutes: 1)));
}
