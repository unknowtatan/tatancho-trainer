// Dibuja la pantalla real, al tamaño del celular, con una partida y Stockfish de verdad.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tatancho_trainer/app.dart';
import 'package:tatancho_trainer/pantallas/revision.dart';
import 'package:tatancho_trainer/revision.dart';
import 'package:tatancho_trainer/tema.dart';

import 'ayudas.dart';

void main() {
  testWidgets('la partida se recorre y muestra explicación, error y mejor jugada', (t) async {
    t.view.physicalSize = const Size(960, 2142);
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.reset);
    final b = (await t.runAsync(baseDePrueba))!, m = (await t.runAsync(motorDePrueba))!;
    App.paraPruebas(b, m);
    final foto = Platform.environment['FOTOS'];
    if (foto != null) {
      await t.runAsync(() async {
        final f = FontLoader('Roboto')..addFont(File('C:/Windows/Fonts/segoeui.ttf').readAsBytes().then((x) => ByteData.view(x.buffer)));
        await f.load();
      });
    }
    final clave = GlobalKey();
    Future<void> capturar(String n) async {
      if (foto == null) return;
      await t.runAsync(() async {
        final img = await (clave.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('$foto/$n.png').writeAsBytes(d!.buffer.asUint8List());
      });
    }

    final p = Partida.dePgn('[White "yo"]\n[Black "Rival de prueba"]\n[Result "1-0"]\n\n'
        '1. e4 e5 2. Nf3 Nc6 3. Nc3 Nf6 4. Nxe5 Nxe5 5. d4 Nc6 6. d5 Ne5 7. Qg4 Nexg4 1-0', 'yo');
    final rs = (await t.runAsync(() => revisar(m, p.jugadas, yo: p.lado, base: b, ms: 150).toList()))!;
    final pasadas = <(int, int)>[];
    await t.pumpWidget(RepaintBoundary(key: clave, child: MaterialApp(
        debugShowCheckedModeBanner: false, theme: Tema.negro.material, home: PantallaRevision(p, analisis: (ms, desde) {
          pasadas.add((ms, desde));
          return Stream.fromIterable(rs.skip(desde));
        }))));
    await t.pumpAndSettle();
    expect(find.textContaining('Así fue la partida 1-0'), findsOneWidget);
    // Una lectura rápida y luego la definitiva.
    expect(pasadas, [(300, 0), (3000, 0)]);
    expect(find.textContaining('Afinando'), findsNothing);
    await capturar('r1');
    // «Mi siguiente error» salta el gambito y cae en la dama regalada.
    await t.tap(find.text('Mi siguiente error'));
    await t.pumpAndSettle();
    expect(find.text('7.Dg4'), findsWidgets);
    expect(find.text('Error grave'), findsOneWidget);
    expect(find.textContaining('pierdes'), findsOneWidget);
    await capturar('r2');
    final ver = find.textContaining(RegExp(r'^Ver '));
    await t.ensureVisible(ver);
    await t.pumpAndSettle();
    await t.tap(ver);
    await t.pumpAndSettle();
    expect(find.textContaining('Línea de Stockfish'), findsOneWidget);
    expect(find.textContaining('pierdes'), findsNothing);
    expect(find.text('Volver a la partida').hitTestable(), findsOneWidget);
    await capturar('r3');
    // Hacia atrás hasta el gambito.
    for (var i = 0; i < 6; i++) {
      await t.tap(find.byTooltip('Jugada anterior'));
      await t.pumpAndSettle();
    }
    expect(find.text('Tu gambito'), findsOneWidget);
    await capturar('r4');
    await t.pumpWidget(const SizedBox());
    m.cerrar();
    await t.runAsync(b.db.close);
  });
}
