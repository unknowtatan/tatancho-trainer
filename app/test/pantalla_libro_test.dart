import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/libro.dart';
import 'package:tatancho_trainer/pantallas/libro.dart';
import 'package:tatancho_trainer/tema.dart';

import 'ayudas.dart';

void main() {
  testWidgets('al seguir un libro el contador arranca en lo que ya tenía', (t) async {
    t.view.physicalSize = const Size(960, 2142);
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.reset);
    final b = (await t.runAsync(baseDePrueba))!, m = (await t.runAsync(motorDePrueba))!;
    App.paraPruebas(b, m);
    final h = ramas.first, l = Libro(h.slug, h.nombre, h.inicio, Side.white, 0);
    // Seis posiciones con sus tiempos de libro, sin esperar los 5 y 30 segundos reales.
    await t.runAsync(() async {
      await b.guardarLibro(l);
      for (final (_, js) in await b.recorrer(l, motor: m, ms: 30, msCritico: 60).take(6).toList()) {
        final e = epdDe(jugarTodas(js));
        await b.recordar(e, (await b.pensado(e))!.lineas, msLibroCritico);
      }
    });
    await t.pumpWidget(MaterialApp(theme: Tema.claro.material, home: PantallaLibro(l)));
    Future<void> esperar() async {
      for (var i = 0; i < 20; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await esperar();
    expect(find.textContaining('6 de hasta 124'), findsOneWidget);
    await t.tap(find.text('Seguir calculando'));
    await esperar();
    expect(find.text('Pausar'), findsOneWidget);
    expect(find.textContaining('6 de hasta 124'), findsOneWidget);
    // En vivo: el tablero va a la posición que calcula y se ven las líneas a medio pensar.
    expect(find.text('En vivo'), findsOneWidget);
    expect(find.textContaining(RegExp(r'profundidad [1-9]')), findsOneWidget);
    expect(find.text(lineaSan(Chess.initial, h.inicio)), findsNothing);
    // Explorar por cuenta propia lo suelta, y se puede volver.
    await t.tap(find.text('Atrás'));
    await esperar();
    expect(find.text('En vivo'), findsNothing);
    await t.ensureVisible(find.text('Ver en vivo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ver en vivo'));
    await t.pump();
    expect(find.text('En vivo', skipOffstage: false), findsOneWidget);
    await t.tap(find.text('Pausar'));
    await t.pump();
    expect(find.text('Seguir calculando'), findsOneWidget);
    // En pausa el tiempo restante no puede caer a cero.
    expect(find.textContaining('faltan unas'), findsOneWidget);
    expect(find.textContaining('faltan unas 0'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 2)); // vence la espera del motor en el reloj simulado
    m.cerrar();
    await t.runAsync(b.db.close);
  });
}
