import 'package:sqflite/sqflite.dart';

import 'base.dart';

/// Lo que pasó por la cabeza en el momento clave, dicho antes de ver a Stockfish.
enum Pensamiento {
  noVi('No vi su respuesta', 'La próxima, antes de soltar la pieza busca sus jaques, capturas y amenazas.'),
  calcule('Calculé mal', 'Repite la línea sin mover las piezas hasta ver dónde se separó de lo que imaginaste.'),
  plan('No tenía un plan', 'Compara tu jugada con la de Stockfish y pregúntate qué pieza mejora.'),
  prisa('Jugué con prisa', 'Guarda tiempo para estas posiciones: son pocas y deciden la partida.'),
  bien('Creí que iba bien', 'Fíjate en qué te hizo confiar: ahí está lo que tu evaluación no vio.');

  const Pensamiento(this.nombre, this.consejo);
  final String nombre, consejo;
}

/// Señalar el momento con dos medias jugadas de diferencia cuenta como acierto.
bool acertoMomento(int dicho, int real) => (dicho - real).abs() <= 2;

Future<void> prepararPensar(DatabaseExecutor d) => d.execute('CREATE TABLE IF NOT EXISTS checkins ('
    'game TEXT PRIMARY KEY, day INTEGER NOT NULL, ply INTEGER NOT NULL, thought TEXT NOT NULL, actual_ply INTEGER NOT NULL)');

extension Pensar on Base {
  Future<void> anotarMomento(String partida, int dicho, Pensamiento x, int real) => db.insert(
      'checkins', {'game': partida, 'day': hoy, 'ply': dicho, 'thought': x.name, 'actual_ply': real},
      conflictAlgorithm: ConflictAlgorithm.ignore);

  /// (partidas respondidas, veces que señaló el momento correcto, lo que más dice que le pasa)
  Future<(int, int, Pensamiento?)> momentos() async {
    final fs = await db.query('checkins');
    final n = <Pensamiento, int>{};
    for (final f in fs) {
      final x = Pensamiento.values.byName(f['thought'] as String);
      n[x] = (n[x] ?? 0) + 1;
    }
    return (
      fs.length, fs.where((f) => acertoMomento(f['ply'] as int, f['actual_ply'] as int)).length,
      n.isEmpty ? null : n.entries.reduce((a, b) => b.value > a.value ? b : a).key,
    );
  }
}
