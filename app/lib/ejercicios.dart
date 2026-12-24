import 'dart:io';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as ruta;
import 'package:sqflite/sqflite.dart';

import 'ajedrez.dart';
import 'base.dart';

enum Grupo {
  tactica('Táctica'), finales('Finales');
  const Grupo(this.nombre);
  final String nombre;
}

/// Lo que se entrena, con la idea que hay que buscar en el tablero.
enum Motivo {
  horquilla('Ataque doble', 'Una sola pieza ataca dos cosas a la vez: el rival solo puede salvar una.'),
  clavada('Clavadas y enfiladas', 'Dos piezas rivales en la misma línea: si la de adelante se mueve, cae la de atrás.'),
  descubierta('Ataques a la descubierta', 'Al mover una pieza se abre la línea de otra. La que se mueve queda libre para golpear.'),
  suelta('Piezas sueltas o atrapadas', 'Antes de calcular, busca qué pieza rival no tiene defensa o se quedó sin casillas.'),
  defensor('Quitar al defensor', 'Captura, desvía o atrae a la pieza que sostiene la posición rival.'),
  mate('Mate', 'Mira primero todos los jaques: el mate casi siempre empieza con uno.'),
  sacrificio('Sacrificios', 'Entrega material solo si cada respuesta del rival te deja ganando: calcula hasta el final.'),
  ataque('Ataque al rey', 'Suma atacantes, abre líneas y quita los peones que cubren al rey.'),
  tranquila('Jugadas tranquilas', 'Sin jaque ni captura: una jugada callada que crea una amenaza imparable.'),
  defensa('Defensa', 'Encuentra la única jugada que sostiene la posición. Pregúntate qué amenaza el rival.'),
  torres('Finales de torres', 'Torre activa, rey cerca y peones pasados con la torre detrás.', Grupo.finales),
  peones('Finales de peones', 'Cuenta tiempos: la oposición y el rey al frente deciden si el peón corona.', Grupo.finales),
  damas('Finales de damas', 'El peón más avanzado vale más que contar peones; cuida el jaque perpetuo.', Grupo.finales),
  menores('Finales de alfil y caballo', 'Mejora primero el rey y ataca peones fijos en el color de tu alfil.', Grupo.finales);

  const Motivo(this.nombre, this.idea, [this.grupo = Grupo.tactica]);
  final String nombre, idea;
  final Grupo grupo;
}

/// Un ejercicio de Lichess: el rival hace la primera jugada y luego se alternan.
class Ejercicio {
  Ejercicio.fila(Map<String, Object?> f)
      : id = f['id'] as String, fen = f['fen'] as String, jugadas = partir(f['moves'] as String),
        rating = f['rating'] as int, tema = Motivo.values.byName(f['theme'] as String);
  final String id, fen;
  final List<String> jugadas;
  final int rating;
  final Motivo tema;
  Position get antes => Chess.fromSetup(Setup.parseFen(fen));
}

/// ¿Vale [uci] en [p] cuando se espera [esperada]? Cualquier mate vale: hay ejercicios con más de uno.
bool resuelve(Position p, String uci, String esperada) => uci == esperada || jugar(p, uci).isCheckmate;

/// Nivel nuevo tras un ejercicio, con la fórmula Elo. Al principio se mueve más para encontrarte rápido.
int nivelTras(int nivel, int n, int rating, bool acierto) {
  final esperado = 1 / (1 + math.pow(10, (rating - nivel) / 400));
  return (nivel + (n < 8 ? 60 : 28) * ((acierto ? 1 : 0) - esperado)).round().clamp(400, 3000);
}

Future<void> prepararEjercicios(DatabaseExecutor d) async {
  await d.execute('CREATE TABLE IF NOT EXISTS exercise_level (theme TEXT PRIMARY KEY, rating INTEGER NOT NULL, n INTEGER NOT NULL DEFAULT 0)');
  await d.execute('CREATE TABLE IF NOT EXISTS exercise_log ('
      'id TEXT PRIMARY KEY, box INTEGER NOT NULL, due_day INTEGER, reps INTEGER NOT NULL, lapses INTEGER NOT NULL)');
}

/// La colección viaja aparte y es de solo lectura: el progreso queda en la base del usuario.
class Coleccion {
  Coleccion(this.db);
  final Database db;

  static Future<Coleccion> abrir() async {
    final datos = await rootBundle.load('assets/ejercicios.db');
    final dir = await getDatabasesPath(), f = File(ruta.join(dir, 'ejercicios.db'));
    final version = File('${f.path}.version'), marca = (await rootBundle.loadString('assets/ejercicios.txt')).trim();
    if (!await f.exists() || !await version.exists() || await version.readAsString() != marca) {
      final t = File('${f.path}.nueva');
      await t.writeAsBytes(datos.buffer.asUint8List(datos.offsetInBytes, datos.lengthInBytes), flush: true);
      await t.rename(f.path);
      await version.writeAsString(marca, flush: true);
    }
    return Coleccion(await openDatabase(f.path, readOnly: true));
  }

  Future<List<Ejercicio>> porId(List<String> ids) async => ids.isEmpty ? const [] : [
        for (final f in await db.query('exercises', where: "id IN (${List.filled(ids.length, '?').join(',')})", whereArgs: ids))
          Ejercicio.fila(f)
      ];

  /// Uno del tema cerca de [nivel] que no se haya visto; abre el margen hasta encontrarlo.
  /// [propias] pide un número exacto de jugadas de quien resuelve.
  Future<Ejercicio?> cerca(Motivo t, int nivel, Set<String> vistos, math.Random azar, {int? propias}) async {
    for (final margen in [75, 150, 300, 600, 3000]) {
      final fs = (await db.query('exercises', 
              where: 'theme=? AND rating BETWEEN ? AND ?${propias == null ? '' : " AND length(moves)-length(replace(moves,' ',''))=?"}',
              whereArgs: [t.name, nivel - margen, nivel + margen, if (propias != null) 2 * propias - 1]))
          .where((f) => !vistos.contains(f['id'])).toList();
      if (fs.isNotEmpty) return Ejercicio.fila(fs[azar.nextInt(fs.length)]);
    }
    return null;
  }
}

typedef Nivel = ({int rating, int n});

extension Practica on Base {
  Future<Map<Motivo, Nivel>> niveles() async => {
        for (final f in await db.query('exercise_level'))
          Motivo.values.byName(f['theme'] as String): (rating: f['rating'] as int, n: f['n'] as int)
      };

  Future<Set<String>> ejerciciosVistos() async =>
      {for (final f in await db.query('exercise_log', columns: ['id'])) f['id'] as String};

  Future<List<String>> _porRepasar() async => [
        for (final f in await db.query('exercise_log', where: 'due_day<=?', whereArgs: [hoy], orderBy: 'box, due_day')) f['id'] as String
      ];

  Future<int> ejerciciosPendientes() async => (await _porRepasar()).length;

  /// Punto de partida que deja el examen. No pisa los temas que ya tienen nivel propio.
  Future<void> ponerNivel(Grupo g, int rating) async {
    for (final t in Motivo.values.where((t) => t.grupo == g)) {
      await db.insert('exercise_level', {'theme': t.name, 'rating': rating}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  /// Anota el resultado y devuelve el nivel nuevo del tema. Lo fallado vuelve; lo acertado a la primera, no.
  Future<int> anotarEjercicio(Ejercicio e, {required bool acierto, bool mueveNivel = true}) => db.transaction((t) async {
        final l = (await t.query('exercise_level', where: 'theme=?', whereArgs: [e.tema.name])).firstOrNull;
        var nivel = (l?['rating'] ?? 1500) as int;
        final v = (await t.query('exercise_log', where: 'id=?', whereArgs: [e.id])).firstOrNull;
        // Un repaso no cambia el nivel: la solución ya se conoce.
        if (mueveNivel && v == null) {
          final n = (l?['n'] ?? 0) as int;
          nivel = nivelTras(nivel, n, e.rating, acierto);
          await t.insert('exercise_level', {'theme': e.tema.name, 'rating': nivel, 'n': n + 1}, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        final caja = !acierto ? 0 : ((v?['box'] ?? 0) as int) + 1;
        // Fallado: mañana, y luego a los 3, 7 y 16 días. Con cuatro aciertos seguidos se retira.
        final int? vence = !acierto ? hoy + 1 : v == null || v['due_day'] == null || caja > 3 ? null : hoy + intervalos[caja + 1];
        await t.insert('exercise_log', {
          'id': e.id, 'box': caja, 'due_day': vence, 'reps': ((v?['reps'] ?? 0) as int) + 1,
          'lapses': ((v?['lapses'] ?? 0) as int) + (acierto ? 0 : 1),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await sumarXp(t, acierto);
        return nivel;
      });

  /// [n] ejercicios: primero los que toca repasar, luego nuevos a tu nivel. La mitad de los nuevos sale de
  /// los tres temas donde estás más flojo.
  Future<List<Ejercicio>> tanda(Coleccion c, {Grupo? grupo, Motivo? tema, int n = 8, math.Random? azar}) async {
    final r = azar ?? math.Random();
    bool sirve(Motivo t) => (tema == null || t == tema) && (grupo == null || t.grupo == grupo);
    final niv = await niveles(), vistos = await ejerciciosVistos();
    final s = (await c.porId((await _porRepasar()).take(200).toList())).where((e) => sirve(e.tema)).take(n ~/ 2).toList();
    final temas = Motivo.values.where(sirve).toList();
    final flojos = temasFlojos(niv, temas);
    for (var i = 0; s.length < n && i < n * 3; i++) {
      final de = i.isEven && flojos.isNotEmpty ? flojos : temas, t = de[r.nextInt(de.length)];
      final e = await c.cerca(t, niv[t]?.rating ?? 1500, vistos, r);
      if (e != null && vistos.add(e.id)) s.add(e);
    }
    return s;
  }
}

/// Los tres temas de menor nivel entre los ya medidos. Con menos de 5 ejercicios un tema no cuenta, y sin al menos
/// cuatro medidos no hay con qué comparar: el examen da un nivel general, no dice en qué tema se falla.
List<Motivo> temasFlojos(Map<Motivo, Nivel> niv, List<Motivo> temas) {
  final m = temas.where((t) => (niv[t]?.n ?? 0) >= 5).toList()..sort((a, b) => niv[a]!.rating.compareTo(niv[b]!.rating));
  return m.length < 4 ? const [] : m.take(3).toList();
}

/// Examen que se ajusta a cada respuesta: 8 de táctica y 4 de finales. Da un punto de partida, no un Elo.
class Examen {
  Examen(this.base, this.c, {math.Random? azar, int inicial = 1400})
      : _azar = azar ?? math.Random(), nivel = {Grupo.tactica: inicial, Grupo.finales: inicial};
  final Base base;
  final Coleccion c;
  final math.Random _azar;
  static const _pasos = {Grupo.tactica: [300, 200, 150, 100, 100, 75, 75, 50], Grupo.finales: [300, 200, 150, 100]};
  static final total = _pasos.values.fold(0, (s, p) => s + p.length);
  static const _temas = {
    Grupo.tactica: [Motivo.horquilla, Motivo.mate, Motivo.clavada, Motivo.suelta, Motivo.descubierta, Motivo.defensor, Motivo.sacrificio, Motivo.defensa],
    Grupo.finales: [Motivo.peones, Motivo.torres, Motivo.menores, Motivo.damas],
  };
  final Map<Grupo, int> nivel;
  final _vistos = <String>{};
  int _i = 0;

  (Grupo, int) get _donde {
    final t = _pasos[Grupo.tactica]!.length;
    return _i < t ? (Grupo.tactica, _i) : (Grupo.finales, _i - t);
  }

  Future<Ejercicio?> siguiente() async {
    if (_i >= total) return null;
    final (g, k) = _donde;
    final e = await c.cerca(_temas[g]![k], nivel[g]!, _vistos, _azar);
    if (e != null) _vistos.add(e.id);
    return e;
  }

  Future<void> responder(Ejercicio e, bool acierto) async {
    final (g, k) = _donde;
    nivel[g] = (nivel[g]! + (acierto ? 1 : -1) * _pasos[g]![k]).clamp(600, 2700);
    await base.anotarEjercicio(e, acierto: acierto, mueveNivel: false);
    if (++_i == total) {
      for (final MapEntry(:key, :value) in nivel.entries) {
        await base.ponerNivel(key, value);
      }
    }
  }
}
