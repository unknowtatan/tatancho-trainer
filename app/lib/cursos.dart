import 'package:dartchess/dartchess.dart';
import 'package:sqflite/sqflite.dart';

import 'ajedrez.dart';
import 'base.dart';
import 'libro.dart';
import 'lichess.dart';
import 'revision.dart' show Partida;

/// Una apertura que se estudia con un color. Los cuatro cursos maestros vienen en el paquete.
class Curso {
  const Curso(this.slug, this.nombre, this.lado, this.inicio, {this.rama});
  Curso.de(Rama r) : this(r.slug, r.nombre, Side.white, r.inicio, rama: r);
  final String slug, nombre;
  final Side lado;
  final List<String> inicio;
  final Rama? rama;
  String get color => lado == Side.white ? 'Con blancas' : 'Con negras';
  String get idea => rama != null && lado == Side.white ? rama!.idea : '$color · ${lineaSan(Chess.initial, inicio)}';
}

/// Lo que esta persona juega de verdad: [n] de [total] partidas con ese color, y cuánto rinde.
class Sugerencia {
  const Sugerencia(this.curso, this.n, this.total, this.rinde);
  final Curso curso;
  final int n, total;
  final double rinde;
}

/// Las aperturas más jugadas con cada color, de la más a la menos frecuente.
List<Sugerencia> sugerir(List<PartidaLichess> ps, String u, {int porColor = 3}) {
  final grupos = <(String, Side), List<PartidaLichess>>{}, nombres = <String, String>{}, total = <Side, int>{};
  for (final g in ps) {
    final lado = g.esBlancas(u) ? Side.white : Side.black;
    final (slug, nombre, _) = familia(g.apertura);
    total[lado] = (total[lado] ?? 0) + 1;
    if (slug == 'otras') continue;
    nombres[slug] = nombre;
    grupos.putIfAbsent((slug, lado), () => []).add(g);
  }
  final orden = grupos.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
  final r = <Sugerencia>[], vistas = <String>{};
  for (final lado in [Side.white, Side.black]) {
    var k = 0;
    for (final MapEntry(key: (slug, l), value: gs) in orden) {
      // Con menos de 5 partidas, o del 5 %, no es algo que se juegue: es algo que pasó.
      if (l != lado || k == porColor || gs.length < 5 || gs.length < total[lado]! * .05) continue;
      // La misma apertura con los dos colores se ofrece donde más se juega.
      if ((grupos[(slug, lado.opposite)]?.length ?? 0) > gs.length || !vistas.add(slug)) continue;
      k++;
      final rama = ramas.where((r) => r.slug == slug).firstOrNull;
      r.add(Sugerencia(
          Curso(slug, nombres[slug]!, lado, rama?.inicio ?? _tronco(gs), rama: rama),
          gs.length, total[lado]!, gs.fold(0.0, (s, g) => s + g.puntos(u)) / gs.length));
    }
  }
  return r;
}

/// El camino que comparte más de la mitad de esas partidas: de ahí en adelante empieza el estudio.
List<String> _tronco(List<PartidaLichess> gs) {
  var vivas = [for (final g in gs) Partida.ucisDe(g.sans.take(8).toList())];
  final r = <String>[];
  while (r.length < 8) {
    final n = <String, int>{};
    for (final js in vivas.where((js) => js.length > r.length)) {
      n[js[r.length]] = (n[js[r.length]] ?? 0) + 1;
    }
    if (n.isEmpty) break;
    final m = n.entries.reduce((a, b) => b.value > a.value ? b : a);
    if (r.length >= 2 && m.value * 2 <= gs.length) break;
    vivas = vivas.where((js) => js.length > r.length && js[r.length] == m.key).toList();
    r.add(m.key);
  }
  return r;
}

Future<void> prepararCursos(DatabaseExecutor d) => d.execute('CREATE TABLE IF NOT EXISTS courses ('
    "id TEXT PRIMARY KEY, name TEXT NOT NULL, side TEXT NOT NULL CHECK (side IN ('w','b')), lead TEXT NOT NULL)");

extension Cursos on Base {
  /// Los cuatro maestros van siempre para quien trae el paquete; los demás se eligen.
  Future<List<Curso>> cursos() async {
    final propios = await meta('ajeno') != '1';
    return [
      if (propios) for (final r in ramas) Curso.de(r),
      for (final f in await db.query('courses', orderBy: 'rowid'))
        if (!propios || !ramas.any((r) => r.slug == f['id']))
          Curso(f['id'] as String, f['name'] as String, f['side'] == 'w' ? Side.white : Side.black, partir(f['lead'] as String),
              rama: ramas.where((r) => r.slug == f['id']).firstOrNull),
    ];
  }

  /// Agrega el curso, con sus lecciones de ese color, y deja listo su libro para calcular.
  Future<Libro> agregarCurso(Curso c) async {
    final lado = c.lado == Side.white ? 'w' : 'b';
    await db.insert('openings', {'id': c.slug, 'name': c.nombre, 'is_core': 0}, conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.insert('courses', {'id': c.slug, 'name': c.nombre, 'side': lado, 'lead': c.inicio.join(' ')},
        conflictAlgorithm: ConflictAlgorithm.replace);
    await ponerBando(c.slug, lado);
    final ya = (await libros()).where((l) => l.id == c.slug && l.lado == c.lado).firstOrNull;
    return ya ?? await guardarLibro(Libro(c.slug, c.nombre, c.inicio, c.lado, 0));
  }

  /// Sale de Inicio. Sus lecciones, su libro y lo aprendido se quedan.
  Future<void> quitarCurso(String slug) async {
    await db.delete('courses', where: 'id=?', whereArgs: [slug]);
    await db.delete('meta', where: "key='curso' AND value=?", whereArgs: [slug]);
  }
}
