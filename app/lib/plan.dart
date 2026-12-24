import 'package:sqflite/sqflite.dart';

import 'base.dart';
import 'errores.dart';

/// En qué se reparte el entrenamiento de la semana.
enum Area {
  aperturas('Aperturas', 'Tus cursos y repasos'),
  errores('Mis errores', 'Lecciones de tus propias partidas'),
  tactica('Táctica', 'Ejercicios a tu nivel'),
  finales('Finales', 'Ejercicios a tu nivel'),
  partidas('Analizar partidas', 'Entender lo último que jugaste');

  const Area(this.nombre, this.detalle);
  final String nombre, detalle;
}

const sesionesSemana = 14; // dos cortas al día

int lunesDe(int dia) => dia - (dia + 3) % 7; // el día 0 fue jueves

Future<void> prepararPlan(DatabaseExecutor d) => d.execute('CREATE TABLE IF NOT EXISTS activity ('
    'day INTEGER NOT NULL, area TEXT NOT NULL, n INTEGER NOT NULL, PRIMARY KEY (day, area))');

class Plan {
  const Plan(this.metas, this.hechas, {required this.personal, this.motivo = ''});
  final Map<Area, int> metas, hechas;
  final bool personal; // sale de las partidas de la persona, no del reparto inicial
  final String motivo;

  int get total => metas.values.fold(0, (s, n) => s + n);
  int get cumplidas => metas.entries.fold(0, (s, e) => s + (hechas[e.key] ?? 0).clamp(0, e.value));

  /// Lo más atrasado frente a su meta. Null si la semana ya está completa.
  Area? get sigue {
    Area? r;
    var menos = 1.0;
    // A igual atraso, primero lo que más peso tiene en la semana.
    for (final MapEntry(:key, :value) in metas.entries.toList()..sort((a, b) => b.value.compareTo(a.value))) {
      final x = (hechas[key] ?? 0) / value;
      if (x < menos) {
        menos = x;
        r = key;
      }
    }
    return r;
  }

  static const _inicial = {Area.aperturas: 4, Area.errores: 3, Area.tactica: 4, Area.finales: 1, Area.partidas: 2};

  /// Reparte la semana según los puntos que se pierden en cada fase. Nada baja de una sesión, y analizar partidas
  /// siempre tiene dos: es de donde sale todo lo demás.
  static Plan de(Diagnostico d, Map<Area, int> hechas) {
    if (!d.basta) return Plan(_inicial, hechas, personal: false);
    final perdido = {for (final MapEntry(key: f, value: (m, n)) in d.porFase.entries) f: m * n};
    final suma = perdido.values.fold(0.0, (s, x) => s + x);
    if (suma <= 0) return Plan(_inicial, hechas, personal: false);
    double parte(Fase f) => (perdido[f] ?? 0) / suma;
    const libres = sesionesSemana - 2 - 4; // quitando partidas y el mínimo de las otras cuatro
    final peso = {
      Area.aperturas: parte(Fase.apertura), Area.errores: parte(Fase.medio) * .4,
      Area.tactica: parte(Fase.medio) * .6, Area.finales: parte(Fase.finales),
    };
    final metas = {for (final a in peso.keys) a: 1 + (peso[a]! * libres).floor()};
    // Lo que sobra del redondeo va a quien quedó más corto.
    final resto = peso.keys.toList()..sort((a, b) => (peso[b]! * libres % 1).compareTo(peso[a]! * libres % 1));
    for (var i = 0; metas.values.fold(0, (s, n) => s + n) < sesionesSemana - 2; i++) {
      metas[resto[i % 4]] = metas[resto[i % 4]]! + 1;
    }
    final peor = perdido.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return Plan({...metas, Area.partidas: 2}, hechas, personal: true,
        motivo: 'El ${(100 * parte(peor)).round()} % de lo que pierdes está en ${switch (peor) { Fase.apertura => 'la apertura', Fase.medio => 'el medio juego', Fase.finales => 'el final' }}.');
  }
}

extension Planes on Base {
  Future<void> anotarActividad(Area a) => db.rawInsert(
      'INSERT INTO activity(day,area,n) VALUES (?,?,1) ON CONFLICT(day,area) DO UPDATE SET n=n+1', [hoy, a.name]);

  Future<Plan> plan() async => Plan.de(await diagnostico(), {
        for (final f in await db.rawQuery('SELECT area, SUM(n) n FROM activity WHERE day>=? GROUP BY area', [lunesDe(hoy)]))
          Area.values.byName(f['area'] as String): f['n'] as int
      });
}
