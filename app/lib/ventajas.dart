import 'package:dartchess/dartchess.dart';
import 'package:sqflite/sqflite.dart';

import 'base.dart';
import 'revision.dart';

/// Una posición tuya, ya mejor, que no terminaste ganando.
class Ventaja {
  Ventaja(Map<String, Object?> f)
      : id = f['id'] as int, epd = f['epd'] as String, cp = f['cp'] as int, rival = f['rival'] as String,
        ganadas = f['wins'] as int, partida = f['game_id'] as String;
  final int id, cp, ganadas;
  final String epd, rival, partida;

  Position get posicion => Chess.fromSetup(Setup.parseFen('$epd 0 1'));

  /// Empieza asequible y sube con cada vez que la ganas.
  int get elo => (1600 + 200 * ganadas).clamp(1600, 2800);
}

const pisoVentaja = 200, techoVentaja = 700; // por encima ya no hay nada que aprender: es rematar

/// Resultado de tu jugada: [cp] es la evaluación después de ella, desde tu lado.
enum Marcha { sigue, escapo, ganada }

/// Se escapa al bajar de +0,8. Está ganada con +9 o más tras sostenerla cinco jugadas; que el motor
/// vea un mate lejano no cuenta como haberla ganado. El jaque mate lo decide el tablero.
Marcha marchaDe(int cp, int misJugadas) =>
    cp < 80 ? Marcha.escapo : cp >= 900 && misJugadas >= 5 ? Marcha.ganada : Marcha.sigue;

/// La primera vez que la ventaja aguantó dos turnos tuyos seguidos. Un golpe de una jugada no enseña a convertir.
Revisada? primeraVentaja(List<Revisada> rs, Side lado) {
  int mio(int cp) => lado == Side.white ? cp : -cp;
  for (final (i, r) in rs.indexed) {
    if (i == 0 || r.antes.turn != lado || i + 1 >= rs.length) continue;
    final antes = mio(rs[i - 1].cp), despues = mio(rs[i + 1].cp);
    if (antes >= pisoVentaja && antes <= techoVentaja && despues >= pisoVentaja) return r;
  }
  return null;
}

Future<void> prepararVentajas(DatabaseExecutor d) => d.execute('CREATE TABLE IF NOT EXISTS advantages ('
    'id INTEGER PRIMARY KEY, epd TEXT NOT NULL UNIQUE, game_id TEXT NOT NULL, rival TEXT NOT NULL, cp INTEGER NOT NULL, '
    'box INTEGER NOT NULL DEFAULT 0, due_day INTEGER NOT NULL, wins INTEGER NOT NULL DEFAULT 0, tries INTEGER NOT NULL DEFAULT 0)');

extension Ventajas on Base {
  /// Las partidas estudiadas antes de que existiera este ejercicio dejaron sus errores con ventaja: también sirven.
  Future<void> rescatarVentajas() => db.rawInsert(
      'INSERT OR IGNORE INTO advantages(epd,game_id,rival,cp,due_day) '
      'SELECT p.epd, m.game_id, g.rival, l.cp_solution, ? FROM mistakes m JOIN studied_games g ON g.game_id=m.game_id '
      'JOIN lessons l ON l.id=m.lesson_id JOIN positions p ON p.id=l.position_id '
      'WHERE g.points<1 AND l.cp_solution BETWEEN ? AND ? AND NOT EXISTS (SELECT 1 FROM advantages a WHERE a.game_id=m.game_id) '
      'GROUP BY m.game_id HAVING m.ply=MIN(m.ply)', [hoy, pisoVentaja, techoVentaja]);

  Future<List<Ventaja>> ventajas({bool soloHoy = true}) async => [
        for (final f in await db.query('advantages', where: soloHoy ? 'due_day<=?' : null, whereArgs: soloHoy ? [hoy] : null, orderBy: 'due_day, box, id DESC'))
          Ventaja(f)
      ];

  Future<void> anotarVentaja(Ventaja v, {required bool ganada}) => db.transaction((t) async {
        final caja = ganada ? (((await t.query('advantages', columns: ['box'], where: 'id=?', whereArgs: [v.id])).single['box'] as int) + 1)
            .clamp(0, intervalos.length - 1) : 0;
        await t.rawUpdate('UPDATE advantages SET box=?, due_day=?, wins=wins+?, tries=tries+1 WHERE id=?',
            [caja, hoy + (ganada ? intervalos[caja] : 1), ganada ? 1 : 0, v.id]);
        await sumarXp(t, ganada);
      });
}
