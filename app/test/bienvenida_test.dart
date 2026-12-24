import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/cursos.dart';
import 'package:tatancho_trainer/evolucion.dart';
import 'package:tatancho_trainer/libro.dart';
import 'package:tatancho_trainer/lichess.dart';
import 'package:tatancho_trainer/pantallas/bienvenida.dart';
import 'package:tatancho_trainer/tema.dart';

import 'ayudas.dart';

void main() {
  late Base b;
  setUp(() async => b = await baseDePrueba());
  tearDown(() => b.db.close());
  Future<int> cuenta(String q) async => (await b.db.rawQuery('SELECT COUNT(*) n FROM $q')).single['n'] as int;

  test('quien ya usaba la app no pasa por la bienvenida; quien la estrena, sí', () async {
    expect(await b.hayPersona(), isFalse);
    final l = (await b.sesion(n: 1)).single;
    await b.responder(l, acierto: true);
    expect(await b.hayPersona(), isTrue);
    expect(await b.meta('ajeno'), isNull);
  });

  test('la persona del paquete conserva todo', () async {
    final antes = (await b.resumen()).total, elo = await b.rendimiento('halloween', 'bullet');
    await b.empezarCon('tatancho');
    expect((await b.resumen()).total, antes);
    expect((await b.rendimiento('halloween', 'bullet'))!.partidas, elo!.partidas);
    expect(await b.meta('lichess_user'), 'Tatancho');
    expect(await b.hayPersona(), isTrue);
  });

  Future<void> limpia() async {
    expect(await cuenta("lessons WHERE active=1 AND created_by='pipeline' AND kind IN ('dorada','alerta','refutacion')"), 0);
    expect(await cuenta("lessons WHERE active=1 AND kind='maestro'"), greaterThan(800)); // los cursos siguen
    expect(await cuenta("lessons WHERE active=1 AND kind='idolo'"), greaterThan(300));
    for (final f in await b.db.query('lessons', where: "active=1 AND created_by='pipeline'")) {
      final e = f['explanation'] as String;
      expect(e.trim(), isNotEmpty);
      expect(e, isNot(matches(RegExp(r'\b([Tt]us?|rindes|juegas|partidas)\b'))), reason: e);
      if (f['source'] == 'tatancho') expect(f['master_ref'], isNull);
    }
  }

  test('otra persona empieza limpia, con sus partidas, y una actualización no trae las ajenas', () async {
    final paquete = (await baseDePrueba());
    final m = await motorDePrueba();
    await b.empezarCon('Fulana');
    expect(await b.meta('lichess_user'), 'Fulana');
    expect(await b.esDelPaquete('Tatancho'), isFalse);
    expect(await cuenta('course_games'), 0);
    expect(await cuenta("moves WHERE source IN ('tatancho','rival')"), 0);
    await limpia();
    // Entran las suyas.
    final g = PartidaLichess('zzzzzzzz', 'Fulana', 'otro', 'e4 e5 Nf3 Nc6 Nc3 Nf6 Nxe5 Nxe5 d4 Ng6 e5 Ng8 Bc4 d6 Qf3 Qe7'.split(' '),
        'Four Knights Game: Halloween Gambit', 'white', DateTime.utc(2026, 12, 1), ritmo: 'blitz', eloBlancas: 1500, eloNegras: 1500);
    await Evolucion(b, m).incorporar([g], 'Fulana');
    expect(await cuenta('course_games'), 1);
    final ultima = await b.meta('last_game_utc');
    expect(ultima, startsWith('2026.12.01'));
    // Llega contenido nuevo del paquete.
    final ruta = paquete.db.path;
    await paquete.db.close();
    await b.mezclar(ruta);
    await limpia();
    expect(await cuenta('course_games'), 1);
    expect((await b.arbolPropio(epdDe(jugarTodas(ramas.first.inicio.sublist(0, 6))), mio: true)).single['n'], 1);
    expect(await b.meta('last_game_utc'), ultima);
    expect(await b.meta('lichess_user'), 'Fulana');
    m.cerrar();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('sugiere lo que más se juega con cada color, y nada que solo pasó', () {
    final s = sugerir(_historia, 'Fulana');
    expect([for (final x in s) (x.curso.slug, x.curso.lado, x.n, x.total)], [
      ('halloween', Side.white, 12, 21), ('italian-game', Side.white, 9, 21), ('caro-kann-defense', Side.black, 10, 12),
    ]);
    expect(s.first.curso.rama, isNotNull);
    expect(lineaSan(Chess.initial, s.last.curso.inicio), '1.e4 c6 2.d4 d5');
    expect(s.last.rinde, 1);
  });

  test('un curso nuevo guarda su bando y su libro, y se puede quitar', () async {
    await b.empezarCon('Fulana');
    expect(await b.cursos(), isEmpty); // los maestros se ofrecen, no se imponen
    final c = sugerir(_historia, 'Fulana').last.curso;
    final l = await b.agregarCurso(c);
    expect((l.id, l.lado, l.inicio), (c.slug, Side.black, c.inicio));
    expect(await b.bando(c.slug), 'b');
    expect((await b.cursos()).single.nombre, c.nombre);
    await b.agregarCurso(c);
    expect((await b.cursos()).length, 1);
    await b.quitarCurso(c.slug);
    expect(await b.cursos(), isEmpty);
    expect((await b.libros()).any((x) => x.id == c.slug), isTrue);
  });

  testWidgets('estreno completo: usuario, cursos, rival y a trabajar', (t) async {
    t.view.physicalSize = const Size(1000, 2400);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(() async => App.paraPruebas(b, await motorDePrueba()));
    var entro = 0;
    await t.pumpWidget(MaterialApp(theme: Tema.claro.material, home: Bienvenida(() => entro++, api: _Simulado())));
    Future<void> esperar() async {
      // Al menos un segundo, y después hasta que se cierre el aviso de avance.
      for (var i = 0; i < 250 && (i < 16 || find.byType(AlertDialog).evaluate().isNotEmpty); i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> escribir(String u, String boton) async {
      await t.enterText(find.byType(TextField).last, u);
      await t.tap(find.text(boton));
      await esperar();
    }

    expect(find.text('¿A quién voy a entrenar?'), findsOneWidget);
    await escribir('no vale!', 'Empezar');
    expect(find.textContaining('Escribe un usuario'), findsOneWidget);
    await escribir('fantasma', 'Empezar');
    expect(entro, 0);
    expect(await t.runAsync(() => b.meta('persona')), isNull); // un nombre equivocado no borra nada
    expect(await t.runAsync(() => b.meta('ajeno')), isNull);
    await escribir('https://lichess.org/@/fulana', 'Empezar');
    expect(entro, 1);
    expect(await t.runAsync(() => b.meta('lichess_user')), 'Fulana');

    // Cursos: viene marcado lo más jugado con cada color.
    expect(find.text('Tus primeros cursos'), findsOneWidget);
    expect(find.textContaining('Lo que más juegas: 12 de 21'), findsOneWidget);
    expect(find.textContaining('Lo que más juegas: 10 de 12'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNWidgets(2));
    await t.tap(find.text('Armar 2 cursos'));
    await esperar();
    expect((await t.runAsync(() => b.cursos()))!.length, 2);

    // Rival: ni uno mismo ni alguien que no existe.
    expect(find.text('¿Tienes un rival que quieras vencer?'), findsOneWidget);
    await escribir('fulana', 'Preparar a este rival');
    expect(find.textContaining('Ese es tu usuario'), findsOneWidget);
    await escribir('fantasma', 'Preparar a este rival');
    expect(await t.runAsync(() => b.rivales()), isEmpty);
    await escribir('mengano', 'Preparar a este rival');
    expect((await t.runAsync(() => b.rivales()))!.single['username'], 'Mengano');
    expect(await t.runAsync(() => b.duelos('mengano')), 1);

    // Y empieza solo a calcular el libro de negras.
    expect(find.text('Pausar'), findsOneWidget);
    await t.tap(find.text('Pausar'));
    await esperar();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
    expect(t.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 2)));
}

final _historia = [
  for (var i = 0; i < 12; i++) _g('h$i', true, 'e4 e5 Nf3 Nc6 Nc3 Nf6 Nxe5 Nxe5 d4 Ng6 e5 Ng8', 'Four Knights Game: Halloween Gambit'),
  for (var i = 0; i < 9; i++) _g('i$i', true, 'e4 e5 Nf3 Nc6 Bc4 Bc5 c3 Nf6 d3 d6 O-O O-O', 'Italian Game: Giuoco Pianissimo'),
  for (var i = 0; i < 10; i++) _g('c$i', false, 'e4 c6 d4 d5 ${i.isEven ? 'e5 Bf5 Nf3 e6' : 'exd5 cxd5 Bd3 Nc6'} O-O a6', 'Caro-Kann Defense: Main Line'),
  for (var i = 0; i < 2; i++) _g('s$i', false, 'e4 e5 Nf3 Nc6 Bb5 a6 Ba4 Nf6 O-O Be7', 'Ruy Lopez: Morphy Defense'),
];

PartidaLichess _g(String id, bool blancas, String js, String apertura) => PartidaLichess(
    'zz$id', blancas ? 'Fulana' : 'otro', blancas ? 'otro' : 'Fulana', js.split(' '), apertura, blancas ? 'white' : 'black',
    DateTime.utc(2026, 12, 1), ritmo: 'blitz', eloBlancas: 1500, eloNegras: 1500);

extension on PartidaLichess {
  PartidaLichess get contraMengano => PartidaLichess(id, 'Mengano', 'Fulana', sans, apertura, ganador, fecha);
}

class _Simulado extends Lichess {
  @override
  Future<Map<String, dynamic>> usuario(String u) async => switch (u) {
        'fulana' => {'username': 'Fulana'},
        'mengano' => {'username': 'Mengano', 'perfs': {'blitz': {'games': 50, 'rating': 1600}}},
        _ => throw ErrorLichess('Lichess no entrega datos de esa cuenta: no existe o está cerrada.'),
      };
  @override
  Future<List<PartidaLichess>> partidas(String u,
      {int max = 400, DateTime? desde, bool cortas = false, bool completas = false, String? contra,
      void Function(int)? avance}) async =>
      contra != null ? [_historia.last.contraMengano] : u == 'Fulana' ? _historia : [
        for (var i = 0; i < 20; i++)
          PartidaLichess('mm$i', 'Mengano', 'x', 'e4 e5 Nf3 Nc6 Bc4 Bc5 c3 Nf6 d3 d6 O-O O-O'.split(' '), 'Italian Game', 'white', DateTime.utc(2026, 12, 1)),
      ];
  @override
  Future<(double, double)?> historial(String a, String b) async => null;
}
