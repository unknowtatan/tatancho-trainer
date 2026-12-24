import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/jugadores.dart';
import 'package:tatancho_trainer/pantallas/jugadores.dart';
import 'package:tatancho_trainer/tema.dart';

import 'ayudas.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String dir;
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await motorDePrueba();
  });
  setUp(() async => dir = (await Directory.systemTemp.createTemp('jugadores')).path);
  tearDown(() => App.jugadores = null);

  Future<int> xp() async => (await App.i.base.resumen()).xpHoy;
  bool hay(String a) => File('$dir/$a').existsSync();

  test('cada jugador tiene su progreso, y al volver sigue ahí', () async {
    App.jugadores = await Jugadores.leer(dir);
    await App.iniciar();
    expect(App.i.presentado, isFalse);
    await App.i.base.empezarCon('Tatancho');
    App.i.presentado = true;
    await App.anotarJugador();
    await App.i.base.db.insert('stats', {'day': hoy, 'xp': 77});

    await App.jugadorNuevo();
    expect(App.i.presentado, isFalse);
    expect(await xp(), 0);
    await App.i.base.empezarCon('otra-persona');
    App.i.presentado = true;
    await App.anotarJugador();
    await App.i.base.db.insert('stats', {'day': hoy, 'xp': 5});
    expect(App.jugadores!.guardados.map((x) => x.$2), ['otra-persona', 'Tatancho']);
    expect(App.jugadores!.archivoDe('TATANCHO'), Jugadores.primero);

    await App.abrirJugador(Jugadores.primero);
    expect(await xp(), 77);
    expect(App.i.propio, isTrue);
    await App.abrirJugador('jugador-2.db');
    expect(await xp(), 5);
    expect(App.i.propio, isFalse);

    // Cerrar sesión sobrevive a cerrar la app.
    await App.cerrarSesion();
    final j = await Jugadores.leer(dir);
    expect((j.cerrada, j.activo, j.guardados.length), (true, 'jugador-2.db', 2));
    await App.abrirJugador('jugador-2.db');
    expect((await Jugadores.leer(dir)).cerrada, isFalse);
    expect(await xp(), 5);
    await App.i.base.db.close();
  });

  test('arrepentirse de un jugador nuevo no deja rastro', () async {
    App.jugadores = await Jugadores.leer(dir);
    await App.iniciar();
    await App.i.base.empezarCon('Tatancho');
    await App.anotarJugador();
    App.i.presentado = true;
    await App.jugadorNuevo();
    expect(hay('jugador-2.db'), isTrue);
    await App.abrirJugador(Jugadores.primero);
    expect(hay('jugador-2.db'), isFalse);
    expect(App.jugadores!.guardados.length, 1);
    await App.i.base.db.close();
  });

  test('una lista dañada no pierde a nadie, y nada raro entra ni se borra', () async {
    for (final a in [Jugadores.primero, 'jugador-2.db', 'jugador-9.db', 'ejercicios.db']) {
      File('$dir/$a').writeAsStringSync('x');
    }
    File('$dir/jugadores.json').writeAsStringSync('{rota');
    var j = await Jugadores.leer(dir);
    expect(j.guardados.map((x) => x.$1).toSet(), {'jugador-2.db', 'jugador-9.db'});
    expect(j.activo, Jugadores.primero);
    File('$dir/jugadores.json').writeAsStringSync('{"activo":"../../x.db","cerrada":false,"nombres":{"../../x.db":"a","ejercicios.db":"b"}}');
    j = await Jugadores.leer(dir);
    expect(j.activo, Jugadores.primero);
    expect(j.guardados.map((x) => x.$1).toSet(), {'jugador-2.db', 'jugador-9.db'});
    expect(await j.libre(), 'jugador-3.db');
    await expectLater(j.borrar(Jugadores.primero), throwsArgumentError);
    await expectLater(j.borrar('ejercicios.db'), throwsArgumentError);
    await j.borrar('jugador-9.db');
    expect((hay('jugador-9.db'), hay('ejercicios.db'), hay('jugador-2.db')), (false, true, true));
  });

  testWidgets('la pantalla ofrece guardados o nuevo, y borrar pide confirmación', (t) async {
    await t.runAsync(() async {
      final j = App.jugadores = await Jugadores.leer(dir);
      await j.anotar('Tatancho');
      File('$dir/jugador-2.db').writeAsStringSync('x');
      await j.abrir('jugador-2.db');
      await j.anotar('otra-persona');
      await j.abrir(Jugadores.primero);
    });
    await t.pumpWidget(MaterialApp(theme: Tema.claro.material, home: const PantallaJugadores()));
    expect(find.text('Tatancho'), findsOneWidget);
    expect(find.text('Jugador nuevo'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget); // el activo no se borra
    await t.tap(find.byIcon(Icons.delete_outline));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(hay('jugador-2.db'), isTrue);
    expect(t.takeException(), isNull);
  });
}
