import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:sqflite/sqflite.dart';

import 'ajedrez.dart';
import 'base.dart';
import 'estilo.dart';
import 'revision.dart';

/// Por qué falló la jugada. Sale de la línea de Stockfish y del tablero, nunca de una suposición.
enum TipoError {
  mateRecibido('Permitiste mate', 'Antes de mover, busca los jaques de tu rival.'),
  mateIdo('Mate que se escapó', 'Cuando su rey esté expuesto, mira primero todos tus jaques.'),
  colgada('Pieza regalada', 'Antes de soltar la pieza, pregúntate qué puede capturar tu rival.'),
  tactica('Táctica en contra', 'Calcula la respuesta más incómoda, no la que esperas.'),
  ocasion('Ocasión perdida', 'Tu rival también falla: revisa capturas y amenazas antes de seguir tu plan.'),
  ventaja('Ventaja que se escapa', 'Con ventaja, elige lo que menos juego le deja a tu rival.'),
  plan('Error de posición', 'No hubo golpe táctico: compara tu plan con el de Stockfish.');

  const TipoError(this.nombre, this.consejo);
  final String nombre, consejo;
}

/// [linea] empieza en la jugada hecha; [cp] y [mejor] van desde quien mueve.
TipoError tipoDe(Position p, List<String> linea, int cp, List<String> lineaMejor, int mejor) {
  if (cp < -9000) return TipoError.mateRecibido;
  if (mejor > 9000) return TipoError.mateIdo;
  final yo = p.turn, suyo = saldo(p, linea, yo), otro = saldo(p, lineaMejor, yo);
  // Solo cuenta lo que se pierde de más frente a la mejor jugada: el resto ya estaba perdido.
  if (suyo != null && suyo < 0 && (otro == null || otro > suyo)) {
    final enseguida = linea.length > 1 && Rasgos.de(jugar(p, linea[0]), linea[1]).captura;
    return enseguida && suyo <= -2 ? TipoError.colgada : TipoError.tactica;
  }
  if (otro != null && suyo != null && otro > math.max(0, suyo) && mejor > 0) return TipoError.ocasion;
  return mejor >= 200 && cp < 120 ? TipoError.ventaja : TipoError.plan;
}

enum Fase {
  apertura('Apertura'), medio('Medio juego'), finales('Final');

  const Fase(this.nombre);
  final String nombre;
}

/// Final: entre los dos bandos quedan piezas por 26 puntos o menos, sin contar peones ni reyes.
Fase faseDe(Position p, int ply) {
  const v = {Role.knight: 3, Role.bishop: 3, Role.rook: 5, Role.queen: 9};
  final n = p.board.pieces.fold(0, (s, e) => s + (v[e.$2.role] ?? 0));
  return n <= 26 ? Fase.finales : ply < 20 ? Fase.apertura : Fase.medio;
}

/// Apuro: queda menos de la décima parte del tiempo inicial.
bool enApuro(int? centesimas, int? inicial) =>
    centesimas != null && inicial != null && inicial > 0 && centesimas < inicial * 10;

/// Solo existen en el celular; el paquete de contenido no las toca.
Future<void> prepararErrores(DatabaseExecutor d) async {
  await d.execute('CREATE TABLE IF NOT EXISTS studied_games ('
      'game_id TEXT PRIMARY KEY, played_ms INTEGER NOT NULL, speed TEXT NOT NULL, side TEXT NOT NULL, rival TEXT NOT NULL, '
      'points REAL NOT NULL, ending TEXT NOT NULL, course TEXT, '
      'moves TEXT NOT NULL, ' // por cada jugada tuya: fase, puntos cedidos y apuro (0/1)
      'best_cp INTEGER NOT NULL, last_cp INTEGER NOT NULL)'); // desde tu lado
  await d.execute('CREATE TABLE IF NOT EXISTS mistakes ('
      'game_id TEXT NOT NULL, ply INTEGER NOT NULL, type TEXT NOT NULL, phase TEXT NOT NULL, loss REAL NOT NULL, '
      'played TEXT NOT NULL, hurry INTEGER NOT NULL, lesson_id TEXT, PRIMARY KEY (game_id, ply))');
}

/// Lo que cuentan tus partidas estudiadas.
class Diagnostico {
  const Diagnostico(this.partidas, this.errores);
  final List<Estudiada> partidas;
  final List<(TipoError, bool)> errores; // (tipo, en apuro)

  /// Con menos partidas cualquier porcentaje engaña.
  static const minimo = 10;
  bool get basta => partidas.length >= minimo;

  Map<TipoError, int> get porTipo {
    final m = <TipoError, int>{};
    for (final (t, _) in errores) {
      m[t] = (m[t] ?? 0) + 1;
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  /// Puntos de % de victoria que cedes por jugada en cada fase, y cuántas jugadas lo respaldan.
  Map<Fase, (double, int)> get porFase => {
        for (final f in Fase.values)
          if ([for (final g in partidas) ...g.jugadas.where((j) => j.$1 == f)] case final js when js.isNotEmpty)
            f: (js.fold(0.0, (s, j) => s + j.$2) / js.length, js.length)
      };

  /// Partidas en las que llegaste a +2 o más, y cuántas ganaste.
  (int, int) get ventajas {
    final v = partidas.where((g) => g.mejorCp >= 200);
    return (v.length, v.where((g) => g.puntos == 1).length);
  }

  /// Derrotas; de ellas, por tiempo; y de esas, sin estar perdido en el tablero.
  (int, int, int) get reloj {
    final d = partidas.where((g) => g.puntos == 0).toList(), t = d.where((g) => g.fin == 'outoftime').toList();
    return (d.length, t.length, t.where((g) => g.ultimoCp > -150).length);
  }

  /// Lo que cedes por jugada con apuro y sin él. Null si falta muestra de alguno.
  (double, double)? get apuro {
    final js = [for (final g in partidas) ...g.jugadas];
    final a = js.where((j) => j.$3).toList(), b = js.where((j) => !j.$3).toList();
    double m(List<(Fase, double, bool)> x) => x.fold(0.0, (s, j) => s + j.$2) / x.length;
    return a.length < 30 || b.length < 30 ? null : (m(a), m(b));
  }

  /// En cada curso con 8 partidas o más, el tramo de 4 jugadas donde más cedes.
  Map<String, (int, int, double, int)> get tramos {
    final r = <String, (int, int, double, int)>{};
    for (final c in ramas) {
      final gs = partidas.where((g) => g.curso == c.slug).toList();
      if (gs.length < 8) continue;
      (int, int, double, int)? peor;
      for (var d = 4; d < 40; d += 4) {
        final js = [for (final g in gs) ...g.jugadas.skip(d).take(4)];
        if (js.length < 24) break;
        final m = js.fold(0.0, (s, j) => s + j.$2) / js.length;
        if (peor == null || m > peor.$3) peor = (d + 1, d + 4, m, gs.length);
      }
      if (peor != null) r[c.nombre] = peor;
    }
    return r;
  }
}

class Estudiada {
  Estudiada(Map<String, Object?> f)
      : puntos = (f['points'] as num).toDouble(), fin = f['ending'] as String, curso = f['course'] as String?,
        ritmo = f['speed'] as String? ?? '', blancas = f['side'] != 'b',
        mejorCp = f['best_cp'] as int, ultimoCp = f['last_cp'] as int,
        jugadas = [
          for (final x in partir(f['moves'] as String))
            if (x.split(':') case [final a, final b, final c]) (Fase.values[int.parse(a)], double.parse(b), c == '1')
        ];
  final double puntos;
  final String ritmo;
  final bool blancas;
  final String fin;
  final String? curso;
  final int mejorCp, ultimoCp;
  final List<(Fase, double, bool)> jugadas;
}

extension Errores on Base {
  Future<Set<String>> estudiadas() async =>
      {for (final f in await db.query('studied_games', columns: ['game_id'])) f['game_id'] as String};

  Future<Diagnostico> diagnostico() async => Diagnostico(
        [for (final f in await db.query('studied_games', orderBy: 'played_ms DESC')) Estudiada(f)],
        [for (final f in await db.query('mistakes')) (TipoError.values.byName(f['type'] as String), f['hurry'] == 1)],
      );
}
