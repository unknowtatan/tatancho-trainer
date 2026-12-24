import 'package:dartchess/dartchess.dart';
import 'package:sqflite/sqflite.dart';

import 'ajedrez.dart';
import 'base.dart';
import 'cursos.dart' show prepararCursos;
import 'ejercicios.dart' show prepararEjercicios;
import 'errores.dart' show prepararErrores;
import 'pensar.dart' show prepararPensar;
import 'perfil.dart' show prepararPerfil;
import 'plan.dart' show prepararPlan;
import 'ventajas.dart' show prepararVentajas;
import 'estilo.dart';
import 'gente.dart';
import 'motor.dart';

/// Tiempo de cada posición de un libro y de las críticas.
const msLibro = 5000, msLibroCritico = 30000;

/// Poda asimétrica: en tu turno, una sola rama, la mejor; en el del rival, tantas respuestas como diga
/// cada tamaño en su 1.ª, 2.ª… 8.ª jugada. Todos llegan a 8 jugadas de cada bando.
const tamanos = [
  ('Rápido', [3, 3, 1, 1, 1, 1, 1, 1], 'Hasta tres respuestas en sus 2 primeras jugadas y luego la principal.'),
  ('Completo', [3, 3, 3, 2, 2, 1, 1, 1], 'Hasta tres respuestas en sus 3 primeras jugadas, dos en las 2 siguientes.'),
  ('Total', [3, 3, 3, 3, 3, 3, 3, 3], 'Hasta tres respuestas en cada jugada.'),
];

/// Posiciones que tendría sin transposiciones ni finales tempranos: es un tope.
int topeDe(List<int> anchos, {required bool empiezaRival}) {
  var ramas = 1, n = 0;
  for (final a in anchos) {
    n += ramas; // la primera del par
    if (empiezaRival) ramas *= a;
    n += ramas;
    if (!empiezaRival) ramas *= a;
  }
  return n;
}

/// Un libro nace en una posición y cubre las 8 jugadas siguientes, primero lo más probable. Lo que piensa
/// Stockfish se guarda por posición: dos libros que transponen, o una partida analizada, lo comparten.
class Libro {
  const Libro(this.id, this.nombre, this.inicio, this.lado, this.tamano);
  Libro.fila(Map<String, Object?> f)
      : this(f['id'] as String, f['name'] as String, partir(f['lead'] as String),
            f['side'] == 'w' ? Side.white : Side.black, (f['goal'] as int) > 2 ? 1 : f['goal'] as int);
  final String id, nombre;
  final List<String> inicio;
  final Side lado;
  final int tamano; // índice en [tamanos]
  List<int> get anchos => tamanos[tamano].$2;
  int get tope => topeDe(anchos, empiezaRival: jugarTodas(inicio).turn != lado);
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
  await d.execute('CREATE TABLE IF NOT EXISTS book_positions (book_id TEXT NOT NULL, epd TEXT NOT NULL, PRIMARY KEY (epd, book_id))');
  // Lo que cada rival jugó contra quien usa la app: de aquí sale el libro del simulador.
  await d.execute('CREATE TABLE IF NOT EXISTS duels ('
      'username TEXT NOT NULL COLLATE NOCASE, account TEXT NOT NULL COLLATE NOCASE, n_games INTEGER NOT NULL, PRIMARY KEY (username, account))');
  await d.execute('CREATE TABLE IF NOT EXISTS duel_moves ('
      'username TEXT NOT NULL COLLATE NOCASE, account TEXT NOT NULL COLLATE NOCASE, epd TEXT NOT NULL, uci TEXT NOT NULL, n INTEGER NOT NULL, '
      'PRIMARY KEY (username, epd, uci, account))');
  await prepararErrores(d);
  await prepararCursos(d);
  await prepararEjercicios(d);
  await prepararPensar(d);
  await prepararPlan(d);
  await prepararVentajas(d);
  await prepararPerfil(d);
}

/// Las líneas de [x] con [uci] incluida. Una jugada que el libro no trae vale, como mucho, lo que su
/// tercera línea: si no, el libro la habría elegido. Si la posición la pensó el análisis de una partida,
/// que solo compara candidatas, el tope es la segunda. [otra] es su evaluación de una búsqueda más corta.
List<Linea>? conLibro(Pensado x, String uci, Linea? otra) {
  if (x.de(uci) != null) return x.lineas;
  if (otra == null || x.lineas.length < 3) return null;
  final tope = x.lineas[x.ms == msLibro || x.ms >= msLibroCritico ? 2 : 1].cp;
  final cp = otra.cp < tope ? otra.cp : tope;
  return [...x.lineas, Linea(uci, cp, otra.pv, otra.profundidad)];
}

/// ¿Aquí se decide entrar en uno de tus cursos? Esa jugada la eliges tú, no el libro.
bool puertaDeCurso(List<String> js) =>
    ramas.any((r) => cursoDe(js, r.firma) != null || cursoDe(js, r.puertaJugada) != null);

/// ¿El curso de este libro todavía no llega a su jugada clave? Hasta ahí manda tu repertorio.
bool antesDeLaFirma(Libro l, List<String> js) {
  final c = ramas.where((r) => r.slug == l.id).firstOrNull;
  return c != null && !js.contains(c.firma);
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
      'id': l.id, 'name': l.nombre, 'lead': l.inicio.join(' '), 'side': l.lado == Side.white ? 'w' : 'b', 'goal': l.tamano,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return l;
  }

  /// Quita el libro de la lista. Lo calculado se conserva: rehacerlo es instantáneo.
  Future<void> quitarLibro(String id) => db.transaction((t) async {
        await t.delete('book_positions', where: 'book_id=?', whereArgs: [id]);
        await t.delete('books', where: 'id=?', whereArgs: [id]);
      });

  Future<bool> enLibro(String epd) async =>
      (await db.query('book_positions', where: 'epd=?', whereArgs: [epd], limit: 1)).isNotEmpty;

  /// Lecciones activas de tu lado que hoy enseñan lo que dice el libro.
  Future<int> leccionesDelLibro(String id) async => Sqflite.firstIntValue(await db.rawQuery(
      "SELECT COUNT(*) FROM lessons l JOIN positions p ON p.id=l.position_id JOIN book_positions b ON b.epd=p.epd "
      "WHERE b.book_id=? AND l.active=1 AND l.mode='mejorar' AND ${Base.delBando}", [id])) ?? 0;

  /// Cuántas posiciones tiene y si ya está completo.
  Future<(int, bool)> avanceLibro(Libro l) async {
    var fin = false;
    return (await recorrer(l, alTerminar: () => fin = true).length, fin);
  }

  /// Recorre el libro de lo más probable a lo menos y entrega cada posición lista: (cuántas van, su línea).
  /// [alPensar] y [alAvanzar] cuentan en vivo qué posición se calcula y cómo va.
  /// Con [motor] calcula las que faltan; sin él se detiene en la primera que falte. El orden no cambia
  /// entre visitas, así que siempre se retoma donde iba.
  Stream<(int, List<String>)> recorrer(Libro l, {Motor? motor, int ms = msLibro, int msCritico = msLibroCritico, void Function()? alTerminar,
      void Function(List<String> linea, bool critica)? alPensar, void Function(List<Linea>)? alAvanzar}) async* {
    final hondo = 2 * l.anchos.length;
    // (peso, línea, evaluación esperada desde quien mueve: la de la posición anterior)
    final cola = <(double, List<String>, int?)>[(1, l.inicio, null)];
    final vistas = <String>{};
    var n = 0;
    while (cola.isNotEmpty) {
      var k = 0;
      for (var i = 1; i < cola.length; i++) {
        if (cola[i].$1 > cola[k].$1) k = i;
      }
      final (peso, js, esperada) = cola.removeAt(k);
      final p = jugarTodas(js), epd = epdDe(p);
      if (p.isGameOver || !vistas.add(epd)) continue;
      var x = await pensado(epd);
      for (final t in [ms, msCritico]) {
        if (x != null && (x.ms >= t || (t == msCritico && !_critica(p, x.lineas, esperada)))) continue;
        if (motor == null) return;
        alPensar?.call(js, t == msCritico);
        await recordar(epd, await motor.analizar(p.fen, ms: t, alAvanzar: alAvanzar), t);
        x = await pensado(epd);
      }
      await db.insert('book_positions', {'book_id': l.id, 'epd': epd}, conflictAlgorithm: ConflictAlgorithm.ignore);
      yield (++n, js);
      final hechas = js.length - l.inicio.length;
      if (hechas + 1 >= hondo) continue;
      final cp = {for (final y in x!.lineas) y.uci: y.cp};
      for (final MapEntry(key: u, value: w) in (await _ramas(l, js, p, x, l.anchos[hechas ~/ 2])).entries) {
        cola.add((peso * w * .95, [...js, u], cp[u] == null ? null : -cp[u]!));
      }
    }
    alTerminar?.call();
  }

  /// Lo que merece la búsqueda larga: un mate a la vista, una evaluación que cambia al mirar más hondo,
  /// un sacrificio o una sola jugada buena. En posiciones ya decididas no se gasta tiempo.
  bool _critica(Position p, List<Linea> ls, int? esperada) {
    final a = ls.first, v = victoria(a.cp);
    if (a.cp.abs() > 9000) return false; // el mate ya está calculado
    if (esperada != null && (v - victoria(esperada)).abs() >= 5) return true;
    if (v > 95 || v < 5 || ls.length < 2) return false;
    return Rasgos.de(p, a.uci).sacrificio >= 2 || (v - victoria(ls[1].cp) >= 12 && !esRecaptura(p, a.uci));
  }

  /// Hacia dónde sigue el libro y con qué peso. En tu turno, solo la mejor. En el del rival, la mejor de
  /// Stockfish y las que más te juegan en tus partidas; si faltan, las que más juega la gente, y donde tampoco hay,
  /// solo las dos mejores de Stockfish.
  Future<Map<String, double>> _ramas(Libro l, List<String> js, Position p, Pensado x, int ancho) async {
    final mio = p.turn == l.lado, mejor = x.lineas.first.uci;
    final propias = await arbolPropio(epdDe(p), mio: mio); // tus partidas con ese mismo bando
    if (mio) {
      // Mientras el curso no llega a su jugada clave manda tu repertorio, no la apertura que Stockfish preferiría.
      final habito = propias.firstOrNull?['uci'] as String?;
      return {habito != null && antesDeLaFirma(l, js) ? habito : mejor: 1};
    }
    // Primero lo que te juegan a ti; si faltan ejemplos, lo que juega la gente en esa posición.
    final gente = (await Gente.obtener()).usuales(epdDe(p));
    final humanas = {
      for (final f in propias) if (f['uci'] != mejor) f['uci'] as String,
      for (final c in gente) if (c.uci != mejor) c.uci,
    }.take(ancho - 1);
    final elegidas = [mejor, ...humanas, if (humanas.isEmpty && ancho > 1 && x.lineas.length > 1) x.lineas[1].uci];
    // Con pocas partidas tuyas pesa más la muestra grande; con muchas, mandan las tuyas.
    final mias = propias.fold(0, (s, f) => s + (f['n'] as int)), todas = gente.fold(0, (s, c) => s + c.n);
    double veces(String u) =>
        (propias.where((f) => f['uci'] == u).firstOrNull?['n'] as int? ?? 0) +
        (todas == 0 || mias >= 20 ? 0 : (20 - mias) * (gente.where((c) => c.uci == u).firstOrNull?.n ?? 0) / todas);
    final total = elegidas.fold(0.0, (s, u) => s + veces(u));
    return {for (final u in elegidas) u: (1 / elegidas.length + (total == 0 ? 1 / elegidas.length : veces(u) / total)) / 2};
  }
}
