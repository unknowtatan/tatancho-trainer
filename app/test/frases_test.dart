import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/frases.dart';

void main() {
  test('hay al menos 150 generales y 5 por fecha, sin repetir ni pasarse de largo', () {
    expect(generales.length, greaterThanOrEqualTo(150));
    for (final MapEntry(:key, :value) in fechas.entries) {
      expect(value.length, greaterThanOrEqualTo(5), reason: key);
    }
    final todas = [...generales, ...conCurso, for (final l in fechas.values) ...l, for (final l in propuestas.values) ...l, ...singular.values];
    expect(todas.toSet().length, todas.length);
    expect(todas.where((f) => f.length > 100 || f.trim() != f || f.isEmpty), isEmpty);
  });

  test('cada fecha cae donde debe', () {
    List<String>? f(int y, int m, int d) {
      final l = frasesDeFecha(DateTime(y, m, d, 23, 30));
      return l.isEmpty ? null : l;
    }

    expect(pascua(2026), DateTime(2026, 4, 5));
    expect(pascua(2027), DateTime(2027, 3, 28));
    expect(pascua(2038), DateTime(2038, 4, 25));
    expect(f(2026, 12, 24), fechas['nochebuena']);
    expect(f(2026, 12, 25), fechas['navidad']);
    expect(f(2026, 12, 31), fechas['nochevieja']);
    expect(f(2027, 1, 1), fechas['anoNuevo']);
    expect(f(2027, 3, 21), fechas['santa']); // Domingo de Ramos
    expect(f(2027, 3, 26), fechas['santa']);
    expect(f(2027, 3, 28), fechas['pascua']);
    expect(f(2027, 3, 29), isNull);
    expect(f(2027, 5, 9), fechas['madre']);
    expect(f(2027, 6, 20), fechas['padre']);
    expect(f(2027, 9, 18), fechas['amistad']);
    expect(f(2028, 2, 29), fechas['bisiesto']);
    expect(f(2027, 10, 31), fechas['halloween']);
    expect(f(2027, 8, 20), isNull);
  });

  test('toda fecha escrita se usa, y el azar respeta el día', () {
    final usadas = <List<String>>{
      for (var d = DateTime.utc(2027); d.year < 2029; d = d.add(const Duration(days: 1))) frasesDeFecha(d),
    };
    for (final MapEntry(:key, :value) in fechas.entries) {
      expect(usadas.any((l) => identical(l, value)), isTrue, reason: key);
    }
    for (var i = 0; i < 400; i++) {
      expect(fechas['navidad'], contains(fraseDe(DateTime(2026, 12, 25), i)));
      expect(generales, contains(fraseDe(DateTime(2027, 8, 20), i)));
    }
    for (final k in propuestas.keys) {
      for (var i = 0; i < 6; i++) {
        for (final n in [1, 7]) {
          expect(proponer(k, i, n: n, curso: 'Grand Prix'), isNot(contains(RegExp('[{}]|null'))));
        }
      }
    }
  });
}
