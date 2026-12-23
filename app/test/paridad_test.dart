// El pipeline (Python) y la app (Dart) deben estar de acuerdo en posiciones, jugadas y estilo.
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/estilo.dart';
import 'package:tatancho_trainer/evolucion.dart';

import 'ayudas.dart';

void main() {
  test('cada lección se reproduce y llega a su posición', () async {
    final b = await baseDePrueba();
    final ls = await b.db.rawQuery('SELECT l.*, p.epd FROM lessons l JOIN positions p ON p.id=l.position_id');
    expect(ls.length, greaterThan(1000));
    for (final l in ls) {
      final p = jugarTodas(partir(l['lead'] as String));
      expect(epdDe(p), l['epd'], reason: '${l['lead']}');
      expect(ident(['pos', epdDe(p)]), l['position_id']);
      final ok = partir(l['accepted'] as String);
      expect(ok, contains(l['solution_uci']));
      for (final u in ok) {
        expect(p.isLegal(NormalMove.fromUci(u)), isTrue);
      }
      jugarTodas([l['solution_uci'] as String, ...partir(l['continuation'] as String)], p);
      expect(Rasgos.de(p, l['solution_uci'] as String).indice, l['attack'], reason: '${l['epd']} ${l['solution_uci']}');
    }
  });

  test('índice de ataque igual en todas las líneas del motor', () async {
    final b = await baseDePrueba();
    final ls = await b.db.rawQuery('SELECT p.epd, e.uci, e.attack FROM engine_lines e JOIN positions p ON p.id=e.position_id');
    expect(ls.length, greaterThan(3000));
    for (final l in ls) {
      expect(Rasgos.de(posDeEpd(l['epd'] as String), l['uci'] as String).indice, l['attack'], reason: '$l');
    }
  });

  test('enroque en UCI estándar y notación en español', () {
    final p = jugarTodas(['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5']);
    expect(uciDe(p, p.parseSan('O-O')!), 'e1g1');
    expect(san(p, 'e1g1'), 'O-O');
    expect(san(p, 'c4f7'), 'Axf7+');
    expect(epdDe(jugar(p, 'e1g1')), epdDe(p.play(p.parseSan('O-O')!)));
  });
}
