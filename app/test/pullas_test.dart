import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/ajedrez.dart';
import 'package:tatancho_trainer/cursos.dart';
import 'package:tatancho_trainer/errores.dart';
import 'package:tatancho_trainer/frases.dart';
import 'package:tatancho_trainer/plan.dart';
import 'package:tatancho_trainer/pullas.dart';
import 'package:tatancho_trainer/saludo.dart';

void main() {
  Plan plan(Map<Area, int> h) => Plan({for (final a in Area.values) a: 3}, h, personal: true);

  test('sin datos no hay bromas', () {
    expect(pullas(const Diagnostico([], []), plan({})), isEmpty);
    expect(pullas(const Diagnostico([], [(TipoError.colgada, false)]), plan({Area.aperturas: 2})), isEmpty);
  });

  test('mucha apertura y nada de finales: lo dice con su curso y manda a finales', () {
    final p = pullas(const Diagnostico([], []), plan({Area.aperturas: 5, Area.errores: 1}), curso: Curso.de(ramas.first));
    expect(p.single.hacer, Hacer.finales);
    expect(p.single.frases.join(), allOf(contains(ramas.first.nombre), contains('5')));
    expect(pullas(const Diagnostico([], []), plan({Area.aperturas: 5, Area.errores: 1, Area.finales: 1})), isEmpty);
  });

  test('la comparación usa su curso solo si hay jugadas suyas que la respalden', () {
    Estudiada g(String? curso) => Estudiada({
          'points': 0.5, 'ending': 'draw', 'course': curso, 'best_cp': 0, 'last_cp': 0,
          'moves': [for (var i = 0; i < 8; i++) '0:1:0', for (var i = 0; i < 8; i++) '1:1:0', for (var i = 0; i < 8; i++) '2:6:0'].join(' '),
        });
    final c = Curso.de(ramas.first);
    String de(String? slug) => pullas(Diagnostico([for (var i = 0; i < 12; i++) g(slug)], const []), plan({}), curso: c)
        .firstWhere((p) => p.hacer == Hacer.finales).frases.first;
    expect(de(c.slug), contains(c.nombre));
    expect(de(null), contains('la apertura'));
  });

  test('con curso, algunas frases nombran su línea; sin curso, ninguna deja el hueco', () {
    final d = DateTime(2027, 8, 20);
    final con = [for (var i = 0; i < 200; i++) fraseDe(d, i, curso: 'Defensa Francesa')];
    expect(con.where((f) => f.contains('Defensa Francesa')).length, 50);
    expect([...con, for (var i = 0; i < 200; i++) fraseDe(d, i)].any((f) => f.contains('{')), isFalse);
  });

  test('en fecha especial solo hablan sus frases; un día normal, mitad y mitad', () {
    const p = [Pulla(['a', 'b'], Hacer.finales), Pulla(['c'], Hacer.tactica)];
    final normal = DateTime(2027, 8, 20), vistas = <String>{};
    var bromas = 0;
    for (var i = 0; i < 200; i++) {
      final (f, h) = apertura(normal, i, p);
      if (h != null) {
        bromas++;
        vistas.add(f);
        expect(h, f == 'c' ? Hacer.tactica : Hacer.finales);
      } else {
        expect(generales, contains(f));
      }
      final (g, k) = apertura(DateTime(2026, 12, 24), i, p);
      expect(fechas['nochebuena'], contains(g));
      expect(k, isNull);
      expect(apertura(normal, i, const []).$2, isNull);
    }
    expect(bromas, 100);
    expect(vistas, {'a', 'b', 'c'});
  });
}
