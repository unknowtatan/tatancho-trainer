import 'dart:math';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/evolucion.dart';
import 'package:tatancho_trainer/gente.dart';

import 'ayudas.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('el archivo trae posiciones del Halloween, con jugadas legales y conteos sanos', () async {
    final g = Gente.leer('');
    expect(g.posiciones, 0); // un texto vacío no rompe nada
    final x = await Gente.obtener();
    expect(x.posiciones, greaterThan(1500));
    final p = jugarTodas(ramas.first.inicio), v = x.en(epdDe(p));
    expect(v.first.uci, 'c6e5'); // casi todos aceptan el caballo
    expect(v.first.n, greaterThan(40000));
    // Se recorre la línea principal comprobando que el formato de posición coincide con el de la app.
    var q = p;
    for (var i = 0; i < 12; i++) {
      final cs = x.en(epdDe(q));
      if (cs.isEmpty) break;
      for (final c in cs) {
        final m = NormalMove.fromUci(c.uci);
        expect(q.isLegal(m), isTrue);
        expect(uciDe(q, m), c.uci);
        expect(c.puntos, inInclusiveRange(0, c.n));
      }
      expect([for (final c in cs) c.n], [for (final c in cs) c.n]..sort((a, b) => b.compareTo(a)));
      q = jugar(q, cs.first.uci);
      if (i == 5) expect(x.en(epdDe(q)), isNotEmpty);
    }
  });

  test('donde nadie te ha jugado, el sparring contesta como la gente', () async {
    final b = await baseDePrueba(), m = await motorDePrueba(), g = await Gente.obtener();
    await b.db.delete('moves');
    final p = jugarTodas(ramas.first.inicio), e = Evolucion(b, m);
    final (u, n) = await e.jugadaDeRama(1600, p, Random(1));
    expect(g.usuales(epdDe(p)).map((c) => c.uci), contains(u));
    expect(n, lessThan(-40000)); // negativo: son partidas de otros
    await b.db.close();
  });
}
