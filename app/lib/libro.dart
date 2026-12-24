import 'package:dartchess/dartchess.dart';
import 'package:sqflite/sqflite.dart';

import 'ajedrez.dart';
import 'base.dart';
import 'motor.dart';

/// Tiempo de cada posición de un libro. Lo que tenga este tiempo o más «está en tu libro».
const msLibro = 30000;

/// Un libro nace en una posición y crece por las líneas más probables. Lo que piensa Stockfish se
/// guarda por posición, así que dos libros que transponen, o una partida analizada, lo comparten.
class Libro {
  const Libro(this.id, this.nombre, this.inicio, this.lado, this.meta);
  Libro.fila(Map<String, Object?> f)
      : this(f['id'] as String, f['name'] as String, partir(f['lead'] as String),
            f['side'] == 'w' ? Side.white : Side.black, f['goal'] as int);
  final String id, nombre;
  final List<String> inicio;
  final Side lado;
  final int meta; // posiciones pedidas
}

/// Lo que Stockfish ya pensó de una posición. cp desde el bando que mueve.
class Pensado {
  const Pensado(this.lineas, this.ms);
  final List<Linea> lineas;
  final int ms;
  Linea? de(String uci) => lineas.where((l) => l.uci == uci).firstOrNull;
}

/// Tablas que son solo de la app: el pipeline no las conoce y ninguna actualización las toca.
Future<void> prepararLibros(DatabaseExecutor d) async {
  await d.execute('CREATE TABLE IF NOT EXISTS engine_memory ('
      'epd TEXT PRIMARY KEY, ms INTEGER NOT NULL, lines TEXT NOT NULL)');
  await d.execute('CREATE TABLE IF NOT EXISTS books ('
      "id TEXT PRIMARY KEY, name TEXT NOT NULL, lead TEXT NOT NULL, side TEXT NOT NULL CHECK (side IN ('w','b')), "
      'goal INTEGER NOT NULL)');
}

extension Libros on Base {
  Future<Pensado?> pensado(String epd) async {
    final r = await db.query('engine_memory', where: 'epd=?', whereArgs: [epd]);
    if (r.isEmpty) return null;
    return Pensado([
      for (final l in (r.first['lines'] as String).split('\n'))
        if (l.split('|') case [final u, final cp, final prof, final pv]) Linea(u, int.parse(cp), pv, int.parse(prof))
    ], r.first['ms'] as int);
  }

  /// Nunca cambia un cálculo largo por uno más corto.
  Future<void> recordar(String epd, List<Linea> ls, int ms) async {
    if (ls.isEmpty) return;
    await db.rawInsert(
        'INSERT INTO engine_memory(epd,ms,lines) VALUES (?,?,?) ON CONFLICT(epd) DO UPDATE SET '
        'ms=excluded.ms, lines=excluded.lines WHERE excluded.ms>=engine_memory.ms',
        [epd, ms, ls.map((l) => '${l.uci}|${l.cp}|${l.profundidad}|${l.pv}').join('\n')]);
  }

  Future<List<Libro>> libros() async => (await db.query('books', orderBy: 'name')).map(Libro.fila).toList();

  Future<Libro> guardarLibro(Libro l) async {
    await db.insert('books', {
      'id': l.id, 'name': l.nombre, 'lead': l.inicio.join(' '), 'side': l.lado == Side.white ? 'w' : 'b', 'goal': l.meta,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return l;
  }

  /// Quita el libro de la lista. Lo calculado se conserva: rehacerlo es instantáneo.
  Future<void> quitarLibro(String id) => db.delete('books', where: 'id=?', whereArgs: [id]);

  /// Recorre el libro de lo más probable a lo menos y entrega cada posición lista: (cuántas van, su línea).
  /// Con [motor] calcula las que faltan; sin él se detiene en la primera que falte. El orden no cambia
  /// entre visitas, así que siempre se retoma donde iba.
  Stream<(int, List<String>)> recorrer(Libro l, {Motor? motor, int ms = msLibro}) async* {
    final cola = <(double, List<String>)>[(1, l.inicio)];
    final vistas = <String>{};
    var n = 0;
    while (cola.isNotEmpty && n < l.meta) {
      var k = 0;
      for (var i = 1; i < cola.length; i++) {
        if (cola[i].$1 > cola[k].$1) k = i;
      }
      final (peso, js) = cola.removeAt(k);
      final p = jugarTodas(js), epd = epdDe(p);
      if (p.isGameOver || !vistas.add(epd)) continue;
      var x = await pensado(epd);
      if (x == null || x.ms < ms) {
        if (motor == null) return;
        await recordar(epd, await motor.analizar(p.fen, ms: ms), ms);
        x = (await pensado(epd))!;
      }
      yield (++n, js);
      for (final MapEntry(key: u, value: w) in (await _ramas(l, js, p, x)).entries) {
        cola.add((peso * w * .93, [...js, u]));
      }
    }
  }

  /// Hacia dónde sigue el libro y con qué peso. En tu turno: lo que sueles jugar y lo mejor de Stockfish.
  /// En el del rival: sus respuestas sanas y las que de verdad te juegan.
  Future<Map<String, double>> _ramas(Libro l, List<String> js, Position p, Pensado x) async {
    final mio = p.turn == l.lado;
    final propias = l.lado == Side.white ? await arbolPropio(epdDe(p), mio: mio) : const <Map<String, Object?>>[];
    final mejor = x.lineas.first;
    if (mio) {
      final habito = propias.where((f) => (f['n'] as int) >= 10).firstOrNull?['uci'] as String?;
      // Mientras el curso no llega a su jugada clave manda tu repertorio, no la apertura que Stockfish preferiría.
      final curso = ramas.where((r) => r.slug == l.id).firstOrNull;
      if (habito != null && curso != null && !js.contains(curso.firma)) return {habito: 1};
      return {mejor.uci: habito == null ? 1 : .6, ?habito: 1};
    }
    final sanas = x.lineas.where((y) => victoria(mejor.cp) - victoria(y.cp) <= 8).toList();
    final total = propias.fold(0, (s, f) => s + (f['n'] as int));
    final w = {for (final y in sanas) y.uci: (total == 0 ? 1.0 : .5) / sanas.length};
    for (final f in propias) {
      w.update(f['uci'] as String, (v) => v + .5 * (f['n'] as int) / total, ifAbsent: () => .5 * (f['n'] as int) / total);
    }
    return w..removeWhere((_, v) => v < .08);
  }
}
