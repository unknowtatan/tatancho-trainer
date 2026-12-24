import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/evolucion.dart';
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

  testWidgets('la bienvenida valida, avisa si no existe y deja entrar', (t) async {
    await t.runAsync(() async => App.paraPruebas(b, await motorDePrueba()));
    var entro = 0;
    await t.pumpWidget(MaterialApp(theme: Tema.claro.material, home: Bienvenida(() => entro++, api: _Simulado())));
    Future<void> escribir(String u) async {
      await t.enterText(find.byType(TextField), u);
      await t.tap(find.text('Empezar'));
      for (var i = 0; i < 12; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    expect(find.text('¿A quién voy a entrenar?'), findsOneWidget);
    await escribir('no vale!');
    expect(find.textContaining('Escribe un usuario'), findsOneWidget);
    await escribir('fantasma');
    expect(entro, 0);
    expect(await t.runAsync(() => b.meta('persona')), isNull); // un nombre equivocado no borra nada
    expect(await t.runAsync(() => b.meta('ajeno')), isNull);
    await escribir('https://lichess.org/@/fulana');
    expect(entro, 1);
    expect(await t.runAsync(() => b.meta('lichess_user')), 'Fulana');
    await t.pump(const Duration(seconds: 10));
  });
}

class _Simulado extends Lichess {
  @override
  Future<Map<String, dynamic>> usuario(String u) async =>
      u == 'fulana' ? {'username': 'Fulana'} : throw ErrorLichess('Lichess no entrega datos de esa cuenta: no existe o está cerrada.');
  @override
  Future<List<PartidaLichess>> partidas(String u,
          {int max = 400, DateTime? desde, bool cortas = false, bool completas = false, void Function(int)? avance}) async => [];
}
