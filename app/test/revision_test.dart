import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/motor.dart';
import 'package:tatancho_trainer/revision.dart';

import 'ayudas.dart';

void main() {
  late Motor m;
  setUpAll(() async => m = await motorDePrueba());
  tearDownAll(() => m.cerrar());

  Future<List<Revisada>> leer(String pgn, Side? yo) =>
      revisar(m, Partida.dePgn(pgn, '').jugadas, yo: yo, ms: 150).toList();

  test('lee PGN con comentarios y variantes, y sabe cuál es tu lado', () {
    final p = Partida.dePgn('[White "Alguien"]\n[Black "yo"]\n[Result "1/2-1/2"]\n\n'
        '1. e4 {hola} e5 (1... c5 2. Nf3) 2. Nf3 Nf6 3. Bc4 Nc6 4. O-O 1/2-1/2', 'YO');
    expect(p.lado, Side.black);
    expect(p.resultado, '½-½');
    expect(p.jugadas.last, 'e1g1');
    expect(p.jugadas.length, 7);
    expect(() => Partida.dePgn('1. e4 e5 2. Ke4', ''), throwsFormatException);
    expect(() => Partida.dePgn('esto no es una partida', ''), throwsFormatException);
  });

  test('reconoce enlaces de partida', () {
    expect(Partida.idDeEnlace('https://lichess.org/AbCd1234'), 'AbCd1234');
    expect(Partida.idDeEnlace('https://lichess.org/AbCd1234/black#12'), 'AbCd1234');
    expect(Partida.idDeEnlace('https://lichess.org/AbCd1234WxYz'), 'AbCd1234');
    expect(Partida.idDeEnlace('https://lichess.org/game/AbCd1234WxYz'), 'AbCd1234');
    expect(Partida.idDeEnlace('https://lichess.org/game/export/AbCd1234'), 'AbCd1234');
    expect(Partida.idDeEnlace('https://lichess.org/training'), isNull);
    expect(Partida.idDeEnlace('1. e4 e5'), isNull);
  });

  test('el mate se cuenta en jugadas completas', () async {
    final l = (await m.analizar('7k/8/8/8/8/8/R7/1R4K1 w - - 0 1', ms: 300)).first;
    expect(textoEval(l.cp), 'mate en 2');
    expect(textoEval(-9999), 'recibe mate en 1');
  });

  test('el saldo no cuenta una captura que se devuelve', () {
    final p = jugarTodas(['e2e4', 'd7d5']);
    expect(saldo(p, ['e4d5', 'd8d5', 'b1c3', 'd5a5'], Side.white), 0);
    expect(saldo(p, ['e4d5', 'g8f6', 'd2d4', 'a7a6'], Side.white), 1);
  });

  test('explica un mate permitido y cierra con el mate', () async {
    final r = await leer('1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7#', Side.black);
    expect(r[5].clase, Clase.grave);
    expect(r[5].texto.join(' '), contains('Permite mate en 1, que empieza con Dxf7#'));
    expect(r[4].texto.first, contains('amenaza'));
    expect(r.last.texto.first, contains('da jaque mate'));
    expect(r.last.texto.last, 'Fin de la partida.');
  });

  test('explica una dama regalada y la ocasión perdida', () async {
    final r = await leer('1. e4 e5 2. Qh5 Nc6 3. Qg6 a6', Side.white);
    expect(r[4].clase, Clase.grave);
    expect(r[4].texto.join(' '), allOf(matches(RegExp('Tras [fh]xg6, pierdes')), contains('una dama')));
    expect(r[5].clase, Clase.grave);
    expect(r[5].texto.join(' '), matches(RegExp('Mejor era [fh]xg6: captura la dama de g6')));
  });

  test('la pasada profunda retoma donde iba y da más tiempo a lo crítico', () async {
    final js = Partida.dePgn('1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Nxe5 Nxe5', '').jugadas;
    final reloj = Stopwatch()..start();
    final r = await revisar(m, js, yo: Side.white, ms: 1000, msCritico: 4000, desde: 4).toList();
    expect(r.map((x) => x.indice), [4, 5, 6, 7]);
    expect(r[0].critica, isFalse); // Ab5 es tranquila
    expect(r[2].critica, isTrue); // regala el caballo
    expect(r[2].clase.mala, isTrue);
    final criticas = r.where((x) => x.critica).length;
    expect(reloj.elapsedMilliseconds, inInclusiveRange(4500 + 4000 * criticas, 9000 + 4000 * criticas));
  });

  test('un sacrificio que funciona se reconoce', () async {
    // Mate de Légal: 5.Cxe5 ofrece la dama; aquí con el rival obligado a no aceptarla.
    final js = Partida.dePgn('1. e4 e5 2. Nf3 d6 3. Bc4 Bg4 4. Nc3 g6 5. Nxe5', '').jugadas;
    final r = await revisar(m, js, yo: Side.white, ms: 500, msCritico: 2000, desde: 8).toList();
    expect(r.single.critica, isTrue);
    expect(r.single.clase.mala, isFalse);
    // La línea recupera el material: es táctica, y no se le llama sacrificio.
    expect(r.single.texto.join(' '), isNot(contains('sacrificio de verdad')));
  });

  test('detener suelta el motor de inmediato', () async {
    final reloj = Stopwatch()..start();
    final f = expectLater(m.analizar(Chess.initial.fen, ms: 20000), throwsA(isA<BusquedaCortada>()));
    await Future<void>.delayed(const Duration(seconds: 1));
    m.detener();
    await f;
    expect(await m.analizar(Chess.initial.fen, ms: 100), isNotEmpty); // y sigue sirviendo
    expect(reloj.elapsedMilliseconds, lessThan(4000));
  });

  test('dejar escapar un mate es un error aunque sigas ganando', () async {
    final r = await leer('1. e4 e5 2. Nf3 Nc6 3. Nc3 Bc5 4. Nxe5 Bxf2+ 5. Kxf2 Nxe5 6. d4 Ng6 7. Bc4 Nf6 8. Rf1 O-O 9. Kg1 d6 '
        '10. Bg5 h6 11. Bxf6 gxf6 12. Qh5 Kg7 13. Nd5 Be6 14. Bd3 Bxd5 15. exd5 Qe7 16. Rf3 Rae8 17. Rg3 Rg8 18. Bxg6 fxg6 '
        '19. Rxg6+ Kf8 20. Qxh6+ Rg7 21. Rxf6+', Side.white);
    expect(r.last.clase, Clase.error);
    expect(r.last.texto.join(' '), allOf(contains('Había mate en 2'), contains('Mejor era Dh8+')));
  });

  test('tu gambito no es un error, pero muestra el riesgo', () async {
    const g = '1. e4 e5 2. Nf3 Nc6 3. Nc3 Nf6 4. Nxe5 Nxe5';
    final b = await baseDePrueba();
    final r = await revisar(m, Partida.dePgn(g, '').jugadas, yo: Side.white, base: b, ms: 150).toList();
    expect(r[6].clase, Clase.gambito);
    expect(r[6].texto.join(' '), allOf(contains('riesgo'), contains('rindes'), contains('Tu rival tiene ventaja')));
    // Si lo juega otra persona, se juzga como cualquier jugada.
    expect((await leer(g, null))[6].clase.mala, isTrue);
    await b.db.close();
  });
}
