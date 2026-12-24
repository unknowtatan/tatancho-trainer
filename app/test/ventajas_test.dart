import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/evolucion.dart';
import 'package:tatancho_trainer/lichess.dart';
import 'package:tatancho_trainer/motor.dart';
import 'package:tatancho_trainer/pantallas/ventaja.dart';
import 'package:tatancho_trainer/respaldo.dart';
import 'package:tatancho_trainer/tablero.dart';
import 'package:tatancho_trainer/tema.dart';
import 'package:tatancho_trainer/ventajas.dart';

import 'ayudas.dart';

void main() {
  late Motor m;
  late Base b;
  setUpAll(() async => m = await motorDePrueba());
  tearDownAll(() => m.cerrar());
  setUp(() async => b = await baseDePrueba());
  tearDown(() async {
    if (b.db.isOpen) await b.db.close();
  });

  test('cuándo se escapa y cuándo está ganada', () {
    expect(marchaDe(79, 1), Marcha.escapo);
    expect(marchaDe(300, 30), Marcha.sigue);
    expect(marchaDe(950, 2), Marcha.sigue); // un golpe suelto no es convertir
    expect(marchaDe(950, 5), Marcha.ganada);
    expect(marchaDe(9990, 1), Marcha.sigue); // lo ve el motor, no la persona
    expect(marchaDe(9990, 5), Marcha.ganada);
    expect(marchaDe(-9990, 1), Marcha.escapo);
  });

  test('una partida mejor que no ganaste deja su posición; una ganada, no', () async {
    // Las negras dejan el caballo en f6 y las blancas, con pieza de más, pierden por tiempo.
    PartidaLichess g(String id, String ganador) => PartidaLichess(
        id, 'yo', 'otro', 'e4 Nf6 e5 a6 exf6 exf6 Nf3 d5 d4 Bd6 Bd3 O-O O-O Bg4 c3 Nc6 h3 Bh5'.split(' '),
        'Alekhine Defense', ganador, DateTime.utc(2026, 12, 20), estado: 'outoftime', inicial: 180, relojes: const []);
    final e = Evolucion(b, m);
    await e.estudiarPartida(g('ganada01', 'white'), 'yo', ms: 60, msFondo: 100);
    expect(await b.ventajas(), isEmpty);
    await e.estudiarPartida(g('perdida1', 'black'), 'yo', ms: 60, msFondo: 100);
    final v = (await b.ventajas()).single;
    expect(v.cp, inInclusiveRange(pisoVentaja, techoVentaja));
    expect(v.rival, 'otro');
  }, timeout: const Timeout(Duration(minutes: 2)));

  Future<Ventaja> pon(String epd, int cp) async {
    await b.db.insert('advantages', {'epd': epd, 'game_id': 'g$cp', 'rival': 'otro', 'cp': cp, 'due_day': hoy});
    return (await b.ventajas()).firstWhere((v) => v.epd == epd);
  }

  test('ganarla la aleja y sube al rival; perderla la trae mañana', () async {
    final v = await pon('4k3/8/8/8/8/8/4P3/R3K3 w - -', 600);
    expect(v.elo, 1600);
    await b.anotarVentaja(v, ganada: true);
    expect(await b.ventajas(), isEmpty);
    var w = (await b.ventajas(soloHoy: false)).single;
    expect((w.ganadas, w.elo), (1, 1800));
    await b.anotarVentaja(w, ganada: false);
    final f = (await b.db.query('advantages')).single;
    expect((f['box'], f['due_day'], f['tries'], f['wins']), (0, hoy + 1, 2, 1));
  });

  testWidgets('en pantalla: el mate gana, regalar la torre la deja escapar y se puede corregir', (t) async {
    t.view.physicalSize = const Size(960, 2142);
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.reset);
    App.paraPruebas(b, m);
    Future<void> abre(Ventaja v) async {
      await t.pumpWidget(MaterialApp(key: UniqueKey(), theme: Tema.claro.material, home: PantallaVentaja(v)));
      await t.pump();
    }

    Future<void> juega(String u, Finder hasta) async {
      t.widget<Tablero>(find.byType(Tablero)).alJugar!(u);
      for (var i = 0; i < 60 && hasta.evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(hasta, findsOneWidget);
    }

    // Mate en una: Ta8.
    await abre((await t.runAsync(() => pon('6k1/5ppp/8/8/8/8/5PPP/R5K1 w - -', 500)))!);
    expect(find.text('Estás mejor. Ahora gánala.'), findsOneWidget);
    await juega('a1a8', find.text('¡La ganaste!'));
    // Dejar la torre donde la toma el rey.
    await abre((await t.runAsync(() => pon('8/8/8/3k4/8/8/P7/R3K3 w - -', 650)))!);
    await juega('a1d1', find.textContaining('Mantén la ventaja'));
    await abre((await t.runAsync(() => pon('8/8/8/1k6/8/8/8/R3K3 w - -', 640)))!);
    await juega('a1a5', find.text('Aquí se escapó'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.tap(find.text('Corregir aquí'));
    await t.pump();
    expect(find.text('Estás mejor. Ahora gánala.'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  test('la copia se guarda, se revisa y vuelve con todo el progreso', () async {
    final dir = File(b.db.path).parent.path, copia = '$dir/copia.db';
    await b.ponerMeta('lichess_user', 'quien-sea');
    await b.db.insert('stats', {'day': hoy, 'xp': 77});
    await volcarRespaldo(b.db, copia);
    expect(await revisarRespaldo(copia, fabrica: databaseFactoryFfiNoIsolate), isNull);
    await b.db.rawUpdate('UPDATE stats SET xp=1');
    final destino = b.db.path;
    await b.db.close();
    await restaurar(copia, destino);
    b = Base(await databaseFactoryFfiNoIsolate.openDatabase(destino));
    expect((await b.db.query('stats')).single['xp'], 77);
    expect(await b.meta('lichess_user'), 'quien-sea');
    expect(await File('$dir/antes-de-restaurar.db').exists(), isTrue);
  });

  test('un archivo ajeno, dañado o con trampas no entra', () async {
    final dir = File(b.db.path).parent.path;
    Future<String?> mira(String f) => revisarRespaldo(f, fabrica: databaseFactoryFfiNoIsolate);
    await File('$dir/foto.db').writeAsBytes(List.filled(5000, 7));
    expect(await mira('$dir/foto.db'), contains('no es una copia'));
    expect(await mira('$dir/no-existe.db'), contains('no es una copia'));
    final otra = await databaseFactoryFfiNoIsolate.openDatabase('$dir/otra.db');
    await otra.execute('CREATE TABLE cosas(x)');
    await otra.close();
    expect(await mira('$dir/otra.db'), contains('no es una copia'));
    await b.db.execute('CREATE TRIGGER t AFTER INSERT ON stats BEGIN DELETE FROM srs_progress; END');
    await volcarRespaldo(b.db, '$dir/trampa.db');
    expect(await mira('$dir/trampa.db'), contains('no es una copia'));
    await b.db.execute('DROP TRIGGER t');
    await b.db.setVersion(Base.esquema + 1);
    await volcarRespaldo(b.db, '$dir/futura.db');
    expect(await mira('$dir/futura.db'), contains('versión más nueva'));
  });
}
