import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:path/path.dart' as ruta;
import 'package:sqflite/sqflite.dart';

import 'ajedrez.dart';
import 'cursos.dart';
import 'libro.dart' show prepararLibros;

/// Día local como entero (días desde 1970): la racha y el repaso cambian a medianoche de aquí.
int diaDe(DateTime t) => DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/ 86400000;
int get hoy => diaDe(DateTime.now());

const intervalos = [0, 1, 3, 7, 16, 35];

class Leccion {
  Leccion(this.m);
  final Map<String, Object?> m;
  String get id => m['id'] as String;
  String get modo => m['mode'] as String;
  String get tipo => m['kind'] as String;
  String get fuente => m['source'] as String;
  String? get referencia => m['master_ref'] as String?;
  String get epd => m['epd'] as String;
  String get apertura => (m['opening_name'] ?? 'Otras') as String;
  String? get aperturaId => m['opening_id'] as String?;
  List<String> get previas => partir(m['lead'] as String);
  String? get jugada => m['played_uci'] as String?;
  String get solucion => m['solution_uci'] as String;
  List<String> get aceptadas => partir(m['accepted'] as String);
  int? get cp => m['cp_solution'] as int?;
  int get ataque => m['attack'] as int;
  bool get puente => m['is_bridge'] == 1;
  List<String> get continuacion => partir(m['continuation'] as String);
  String get explicacion => m['explanation'] as String;
  /// Nació de un error en una partida tuya, no de una estadística.
  bool get deMiPartida => explicacion.startsWith('En tu partida contra ');
  int get caja => (m['box'] ?? -1) as int;
}

class Base {
  Base(this.db);
  final Database db;

  static const _contenido = ['openings', 'positions', 'engine_lines', 'moves', 'lessons', 'course_games', 'meta'];

  /// Abre la base del usuario. La primera vez copia la que viene en el APK; si el APK trae contenido
  /// más nuevo, lo mezcla sin tocar el progreso, las líneas propias ni los rivales.
  static Future<Base> abrir(String destino) async {
    final dir = ruta.dirname(destino);
    final version = (await rootBundle.loadString('assets/version.txt')).trim();
    final datos = await rootBundle.load('assets/tatancho.db');
    Future<void> volcar(String a) => File(a).writeAsBytes(
        datos.buffer.asUint8List(datos.offsetInBytes, datos.lengthInBytes),
        flush: true);
    if (!await File(destino).exists()) {
      await Directory(dir).create(recursive: true);
      await volcar('$destino.nueva');
      await File('$destino.nueva').rename(destino); // si se corta a mitad, no queda una base rota
    }
    Future<Base> abrirEn(String a) async =>
        Base(await openDatabase(a, onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'), onOpen: prepararLibros));
    var b = await abrirEn(destino);
    if (await b.db.getVersion() < esquema) {
      // Tablas distintas: se llena una base nueva con lo tuyo y solo al final reemplaza a la vieja.
      await b.db.close();
      final migrando = ruta.join(dir, 'migrando.db');
      await deleteDatabase(migrando);
      await volcar(migrando);
      final n = await abrirEn(migrando);
      await n.heredar(destino);
      await n.db.close();
      await File(migrando).rename(destino);
      b = await abrirEn(destino);
    }
    if (await b.meta('content_version') != version) {
      final nueva = ruta.join(dir, 'contenido-nuevo.db');
      await volcar(nueva);
      await b.mezclar(nueva);
      await File(nueva).delete();
    }
    return b;
  }

  static const esquema = 2; // igual que user_version en pipeline/esquema.sql

  /// Trae de una base con esquema viejo lo que es de la persona: progreso, racha, líneas propias,
  /// rivales y ajustes. El contenido y la fecha de la última partida se quedan los nuevos.
  Future<void> heredar(String archivo) async {
    await db.execute('PRAGMA foreign_keys = OFF');
    await db.execute('ATTACH DATABASE ? AS vieja', [archivo]);
    try {
      await db.transaction((t) async {
        Future<void> traer(String tabla, [String donde = 'true']) async {
          Future<Set<Object?>> cols(String b) async =>
              (await t.rawQuery('PRAGMA $b.table_info($tabla)')).map((c) => c['name']).toSet();
          final c = (await cols('main')).intersection(await cols('vieja')).join(',');
          if (c.isEmpty) return;
          await t.execute('INSERT OR IGNORE INTO main.$tabla ($c) SELECT $c FROM vieja.$tabla WHERE $donde');
        }

        // Lecciones propias o ya vistas. Las vistas que el contenido nuevo no trae entran apagadas.
        const mias = "id IN (SELECT id FROM vieja.lessons WHERE created_by='app' "
            'OR id IN (SELECT lesson_id FROM vieja.srs_progress))';
        final nuevas = (await t.rawQuery('SELECT id FROM main.lessons')).map((f) => f['id']).toSet();
        await traer('openings');
        await traer('positions', 'id IN (SELECT position_id FROM vieja.lessons WHERE $mias)');
        await traer('engine_lines', 'position_id IN (SELECT position_id FROM vieja.lessons WHERE $mias)');
        await traer('lessons', mias);
        for (final f in await t.rawQuery("SELECT id FROM main.lessons WHERE created_by='pipeline'")) {
          if (!nuevas.contains(f['id'])) {
            await t.update('lessons', {'active': 0}, where: 'id=?', whereArgs: [f['id']]);
          }
        }
        for (final x in ['srs_progress', 'stats', 'rivals', 'rival_accounts', 'rival_moves', 'rival_openings', 'engine_memory', 'books', 'book_positions', 'studied_games', 'mistakes', 'courses', 'duels', 'duel_moves', 'exercise_level', 'exercise_log', 'checkins', 'activity', 'advantages', 'played_games', 'skill_start', 'rewards', 'local_games']) {
          await traer(x);
        }
        await traer('meta', "key NOT IN ('content_version','engine','nodes','last_game_utc')");
      });
    } finally {
      await db.execute('DETACH DATABASE vieja');
      await db.execute('PRAGMA foreign_keys = ON');
    }
  }

  Future<void> mezclar(String archivo) async {
    await db.execute('PRAGMA foreign_keys = OFF');
    await db.execute('ATTACH DATABASE ? AS nueva', [archivo]);
    try {
      await db.transaction((t) async {
        // Una lección del pipeline que ya no existe se apaga, no se borra: conserva su historial.
        await t.execute("UPDATE lessons SET active=0 WHERE created_by='pipeline'");
        // Las partidas traídas desde la app no vuelven atrás aunque el paquete sea más viejo.
        final ultima = await _meta(t, 'last_game_utc') ?? '';
        final usuario = await _meta(t, 'lichess_user');
        final ajeno = await _meta(t, 'ajeno') == '1';
        for (final tabla in _contenido) {
          // Las partidas del paquete son de otra persona: las de aquí no se tocan.
          if (ajeno && (tabla == 'moves' || tabla == 'course_games')) continue;
          final cols = (await t.rawQuery('PRAGMA table_info($tabla)')).map((c) => c['name']).join(',');
          final sql = 'INTO main.$tabla ($cols) SELECT $cols FROM nueva.$tabla WHERE true';
          if (tabla == 'positions' || tabla == 'lessons') {
            final sets = (await t.rawQuery('PRAGMA table_info($tabla)'))
                .map((c) => c['name'])
                .where((c) => c != 'id')
                .map((c) => '$c=excluded.$c')
                .join(',');
            // UPSERT y no REPLACE: REPLACE borra la fila y arrastraría el progreso en cascada.
            await t.execute('INSERT $sql ON CONFLICT(id) DO UPDATE SET $sets');
          } else {
            await t.execute('INSERT OR REPLACE $sql');
          }
        }
        if (ajeno) await _quitarLoAjeno(t);
        if (ajeno || ultima.compareTo(await _meta(t, 'last_game_utc') ?? '') > 0) {
          await ponerMetaEn(t, 'last_game_utc', ultima);
        }
        if (usuario != null) await ponerMetaEn(t, 'lichess_user', usuario);
      });
    } finally {
      await db.execute('DETACH DATABASE nueva');
      await db.execute('PRAGMA foreign_keys = ON');
    }
  }

  // ------------------------------------------------------------------ a quién se entrena

  /// Null mientras nadie se haya presentado. Quien ya venía usando la app no tiene que hacerlo.
  Future<bool> hayPersona() async {
    if (await meta('persona') != null) return true;
    for (final t in ['srs_progress', 'stats', 'rivals', 'studied_games']) {
      if ((await db.query(t, limit: 1)).isNotEmpty) {
        await ponerMeta('persona', await meta('lichess_user') ?? '');
        return true;
      }
    }
    return false;
  }

  /// ¿Es la persona cuyas partidas vienen dentro del paquete?
  Future<bool> esDelPaquete(String u) async =>
      await meta('ajeno') != '1' && (await meta('lichess_user') ?? '').toLowerCase() == u.toLowerCase();

  /// Deja la app lista para [u]. Si no es quien trae el paquete, se va todo lo que hablaba de esa persona.
  /// Con [local] entrena alguien sin Lichess: aunque se llame igual, no hereda la historia del paquete.
  Future<void> empezarCon(String u, {bool local = false}) async {
    final propio = !local && await esDelPaquete(u);
    await db.transaction((t) async {
      if (!propio) {
        await t.delete('moves', where: "source IN ('tatancho','rival')");
        await t.delete('course_games');
        await _quitarLoAjeno(t);
        await ponerMetaEn(t, 'last_game_utc', '');
        await ponerMetaEn(t, 'ajeno', '1');
        await ponerMetaEn(t, 'lichess_user', u);
        await ponerMetaEn(t, 'sin_lichess', local ? '1' : '0');
      }
      await ponerMetaEn(t, 'persona', u);
    });
  }

  static final _personal = RegExp(r'\b(tu|tus|te|rindes|juegas|jugaste|partidas)\b|\btú|\bencontr', caseSensitive: false);

  /// Apaga las lecciones nacidas de otras partidas y borra de los cursos lo que cuenta esas partidas.
  /// Las jugadas y las evaluaciones de Stockfish sirven igual para cualquiera.
  static Future<void> _quitarLoAjeno(DatabaseExecutor t) async {
    await t.update('lessons', {'active': 0},
        where: "created_by='pipeline' AND source='tatancho' AND kind IN ('dorada','alerta','refutacion')");
    for (final f in await t.query('lessons',
        columns: ['id', 'explanation', 'master_ref', 'source'], where: "created_by='pipeline' AND active=1")) {
      final e = f['explanation'] as String;
      final limpia = e.split(RegExp(r'(?<=\.) ')).where((s) => !_personal.hasMatch(s)).join(' ');
      final mia = f['source'] == 'tatancho';
      await t.update(
          'lessons',
          {
            'explanation': limpia.isEmpty ? 'La mejor según Stockfish.' : limpia, 'is_bridge': 0,
            if (mia) ...{'master_ref': null, 'frequency': 0, 'score': null, 'played_uci': null, 'cp_played': null, 'win_loss': null},
          },
          where: 'id=?', whereArgs: [f['id']]);
    }
  }

  static Future<String?> _meta(DatabaseExecutor d, String k) async {
    final r = await d.query('meta', where: 'key=?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  static Future<void> ponerMetaEn(DatabaseExecutor d, String k, String v) =>
      d.insert('meta', {'key': k, 'value': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<String?> leerMeta(DatabaseExecutor d, String k) => _meta(d, k);
  Future<String?> meta(String k) => _meta(db, k);
  Future<void> ponerMeta(String k, String v) => ponerMetaEn(db, k, v);

  // ------------------------------------------------------------------ lecciones

  /// Solo el bando que estudias en cada apertura. En tus cursos, si no eliges, son las blancas.
  /// Lo que preparas contra un rival y las líneas que armas ya traen su color elegido.
  static final delBando = "(l.kind IN ('rival','propia') OR ${_bando('l.opening_id')} IN ('ambos',p.side))";
  static String _bando(String id) => "COALESCE((SELECT value FROM meta WHERE key='bando:'||$id),"
      "CASE WHEN $id IN (${ramas.map((r) => "'${r.slug}'").join(',')}) THEN 'w' ELSE 'ambos' END)";

  /// Lección de un ídolo guardada bajo un curso: comparte las primeras jugadas, pero no sigue tu línea.
  /// Dentro del curso no se pregunta; queda en la Escuela de Ídolos.
  static final fueraDeCurso = "(l.kind='idolo' AND (l.opening_id IN (${ramas.map((r) => "'${r.slug}'").join(',')}) "
      'OR l.opening_id IN (SELECT id FROM courses)))';

  static const _deErrores = 'l.id IN (SELECT lesson_id FROM mistakes)';

  /// 'w', 'b' o 'ambos'.
  Future<String> bando(String apertura) async =>
      await meta('bando:$apertura') ?? (ramas.any((r) => r.slug == apertura) ? 'w' : 'ambos');
  Future<void> ponerBando(String apertura, String b) => ponerMeta('bando:$apertura', b);

  static final _sel = "SELECT l.*, p.epd, CASE WHEN $fueraDeCurso THEN 'Escuela de Ídolos' ELSE o.name END AS opening_name, s.box "
      'FROM lessons l JOIN positions p ON p.id=l.position_id '
      'LEFT JOIN openings o ON o.id=l.opening_id LEFT JOIN srs_progress s ON s.lesson_id=l.id ';

  Future<List<Leccion>> _lecciones(String donde, List<Object?> args) async =>
      (await db.rawQuery('$_sel WHERE l.active=1 AND $donde', args)).map(Leccion.new).toList();

  /// Una sesión corta: primero lo vencido (lo que más fallas va antes), luego material nuevo.
  Future<List<Leccion>> sesion(
      {String? modo, String? apertura, int? unidad, String? rival, String? lado, bool errores = false, int n = 8, math.Random? azar}) async {
    // Tus propios errores valen con cualquier color: son de partidas que ya jugaste.
    final filtro = StringBuffer(errores ? _deErrores : delBando);
    final args = <Object?>[];
    void y(String c, Object v) {
      filtro.write(' AND $c');
      args.add(v);
    }

    if (modo != null) y('l.mode=?', modo);
    if (apertura != null) y('NOT $fueraDeCurso AND l.opening_id=?', apertura);
    if (lado != null) y('p.side=?', lado);
    if (unidad != null) {
      y('p.ply>=?', unidades[unidad].$2);
      y('p.ply<=?', unidades[unidad].$3);
    }
    // Un curso avanza por unidades: lo nuevo sale primero de la menos profunda.
    final curso = apertura != null;
    final orden = curso ? 'CASE ${[for (final (i, u) in unidades.indexed) 'WHEN p.ply<=${u.$3} THEN $i'].join(' ')} END, ' : '';
    if (rival != null) y("l.kind='rival' AND l.master_ref=? COLLATE NOCASE", rival);
    final vencidas = await _lecciones(
        '$filtro AND s.due_day<=? ORDER BY s.box, s.lapses DESC, s.due_day LIMIT ?', [...args, hoy, n]);
    // Si hay material nuevo, se le guardan 3 cupos para que la sesión no sea solo repaso.
    final nuevas = await _lecciones(
        '$filtro AND s.lesson_id IS NULL ORDER BY ${orden}l.priority DESC LIMIT ?', [...args, curso ? 10 : 24]);
    nuevas.shuffle(azar);
    final repaso = vencidas.take(nuevas.length >= 3 ? math.max(0, n - 3) : n).toList();
    final s = [...repaso, ...nuevas.take(n - repaso.length)];
    if (s.length < n) {
      final ya = s.map((l) => l.id).toSet();
      s.addAll((await _lecciones('$filtro AND s.due_day>? ORDER BY s.due_day LIMIT ?', [...args, hoy, n]))
          .where((l) => !ya.contains(l.id))
          .take(n - s.length));
    }
    return s;
  }

  /// Leitner: acierto a la primera sube de caja; fallo la devuelve al inicio.
  Future<void> responder(Leccion l, {required bool acierto}) => db.transaction((t) async {
        final r = await t.query('srs_progress', where: 'lesson_id=?', whereArgs: [l.id]);
        final caja = r.isEmpty ? 0 : r.first['box'] as int;
        final vence = r.isEmpty ? hoy : r.first['due_day'] as int;
        // Repasar antes de tiempo no infla la caja.
        final nueva = !acierto ? 0 : (vence > hoy ? caja : math.min(5, caja + 1));
        final dia = acierto && vence > hoy ? vence : hoy + intervalos[nueva];
        if (r.isEmpty) {
          await t.insert('srs_progress', {
            'lesson_id': l.id, 'box': nueva, 'due_day': dia,
            'reps': 1, 'lapses': acierto ? 0 : 1, 'last_day': hoy,
          });
        } else {
          await t.update(
              'srs_progress',
              {
                'box': nueva, 'due_day': dia, 'last_day': hoy,
                'reps': (r.first['reps'] as int) + 1,
                'lapses': (r.first['lapses'] as int) + (acierto ? 0 : 1),
              },
              where: 'lesson_id=?', whereArgs: [l.id]);
        }
        await sumarXp(t, acierto);
      });

  Future<void> sumarXp(DatabaseExecutor t, bool acierto) => t.rawInsert(
            'INSERT INTO stats(day,xp,correct,wrong) VALUES (?,?,?,?) ON CONFLICT(day) DO UPDATE SET '
            'xp=xp+excluded.xp, correct=correct+excluded.correct, wrong=wrong+excluded.wrong',
            [hoy, acierto ? 10 : 2, acierto ? 1 : 0, acierto ? 0 : 1]);

  Future<void> cerrarSesion() => db.rawInsert(
      'INSERT INTO stats(day,sessions) VALUES (?,1) ON CONFLICT(day) DO UPDATE SET sessions=sessions+1',
      [hoy]);

  // ------------------------------------------------------------------ progreso

  Future<Resumen> resumen() async {
    final dias = await db.query('stats', where: 'xp>0', orderBy: 'day DESC');
    final set = dias.map((d) => d['day'] as int).toSet();
    var racha = 0;
    // La racha de ayer sigue viva hasta que termine el día de hoy.
    for (var d = set.contains(hoy) ? hoy : hoy - 1; set.contains(d); d--) {
      racha++;
    }
    int campo(int d, String c) =>
        dias.where((x) => x['day'] == d).map((x) => x[c] as int).firstOrNull ?? 0;
    Future<int> contar(String q, [List<Object?> a = const []]) async =>
        Sqflite.firstIntValue(await db.rawQuery(q, a)) ?? 0;
    final visibles = 'JOIN positions p ON p.id=l.position_id WHERE l.active=1 AND $delBando';
    final unida = 'SELECT COUNT(*) FROM srs_progress s JOIN lessons l ON l.id=s.lesson_id $visibles';
    return Resumen(
      racha: racha,
      xpHoy: campo(hoy, 'xp'),
      semana: [for (var d = hoy - 6; d <= hoy; d++) campo(d, 'xp')],
      pendientes: await contar('$unida AND s.due_day<=?', [hoy]),
      vistas: await contar(unida),
      dominadas: await contar('$unida AND s.box>=4'),
      total: await contar('SELECT COUNT(*) FROM lessons l $visibles'),
      porModo: {
        for (final r in await db.rawQuery(
            'SELECT l.mode, COUNT(*) n FROM lessons l $visibles GROUP BY l.mode'))
          r['mode'] as String: r['n'] as int
      },
      errores: await contar('SELECT COUNT(*) FROM lessons l WHERE l.active=1 AND $_deErrores'),
      erroresHoy: await contar('SELECT COUNT(*) FROM lessons l LEFT JOIN srs_progress s ON s.lesson_id=l.id '
          'WHERE l.active=1 AND $_deErrores AND (s.due_day IS NULL OR s.due_day<=?)', [hoy]),
      cursos: await cursos(),
      curso: await meta('curso') ?? '',
      porCurso: {
        for (final a in await aperturas()) a['id'] as String: (a['total'] as int, a['vistas'] as int)
      },
    );
  }

  Future<List<Map<String, Object?>>> aperturas() => db.rawQuery(
      'SELECT o.id, o.name, o.is_core, ${_bando('o.id')} bando, SUM($delBando) total, '
      'SUM($delBando AND s.box IS NOT NULL) vistas, COALESCE(SUM(CASE WHEN $delBando THEN s.box END),0) cajas, '
      'COALESCE(SUM($delBando AND s.box>=4),0) dominadas, COUNT(DISTINCT p.side) bandos '
      'FROM lessons l JOIN openings o ON o.id=l.opening_id JOIN positions p ON p.id=l.position_id LEFT JOIN srs_progress s ON s.lesson_id=l.id '
      'WHERE l.active=1 AND NOT $fueraDeCurso GROUP BY o.id ORDER BY o.is_core DESC, total DESC');

  Future<List<Map<String, Object?>>> lineasMotor(String epd) => db.rawQuery(
      'SELECT e.* FROM engine_lines e JOIN positions p ON p.id=e.position_id WHERE p.epd=? ORDER BY e.cp DESC',
      [epd]);

  // ------------------------------------------------------------------ líneas maestras

  /// Elo de rendimiento de un curso en un ritmo, y si se mueve de verdad.
  Future<Rendimiento?> rendimiento(String curso, String ritmo) async => Rendimiento.de([
        for (final f in await db.query('course_games',
            where: 'course=? AND speed=?', whereArgs: [curso, ritmo], orderBy: 'played_utc'))
          ((f['points'] as num).toDouble(), f['rival_elo'] as int)
      ]);

  /// Avance del curso por unidad: (total, vistas, dominadas).
  Future<List<(int, int, int)>> avanceCurso(String apertura) async => [
        for (final (_, desde, hasta) in unidades)
          await db.rawQuery(
              'SELECT COUNT(*) t, COUNT(s.lesson_id) v, COALESCE(SUM(s.box>=4),0) d FROM lessons l '
              'JOIN positions p ON p.id=l.position_id LEFT JOIN srs_progress s ON s.lesson_id=l.id '
              'WHERE l.active=1 AND $delBando AND NOT $fueraDeCurso AND l.opening_id=? AND p.ply BETWEEN ? AND ?',
              [apertura, desde, hasta]).then((r) => (r.first['t'] as int, r.first['v'] as int, r.first['d'] as int))
      ];

  /// Lo jugado en una posición de tus partidas con la evaluación fría al lado.
  /// cp va desde el bando que mueve, como en toda la base.
  Future<List<Map<String, Object?>>> arbolPropio(String epd, {required bool mio}) => db.rawQuery(
      'SELECT m.uci, m.n_games n, m.score, e.cp FROM moves m JOIN positions p ON p.id=m.position_id '
      'LEFT JOIN engine_lines e ON e.position_id=m.position_id AND e.uci=m.uci '
      'WHERE p.epd=? AND m.source=? ORDER BY m.n_games DESC LIMIT 10', [epd, mio ? 'tatancho' : 'rival']);

  // ------------------------------------------------------------------ rivales

  Future<List<Map<String, Object?>>> rivales() => db.rawQuery(
      'SELECT r.*, (SELECT COALESCE(SUM(n_games),0) FROM rival_accounts a WHERE a.username=r.username) AS n_games, '
      '(SELECT group_concat(account, \' + \') FROM rival_accounts a WHERE a.username=r.username) AS cuentas, '
      "(SELECT COUNT(*) FROM lessons l WHERE l.kind='rival' AND l.active=1 "
      'AND l.master_ref=r.username COLLATE NOCASE) AS lecciones FROM rivals r ORDER BY fetched_ms DESC');

  Future<void> borrarRival(String u) => db.transaction((t) async {
        await t.delete('lessons', where: "kind='rival' AND master_ref=? COLLATE NOCASE", whereArgs: [u]);
        await t.delete('rivals', where: 'username=?', whereArgs: [u]);
        for (final x in ['duels', 'duel_moves']) {
          await t.delete(x, where: 'username=?', whereArgs: [u]);
        }
      });

  /// Cuántas partidas suyas contra ti hay guardadas; null si todavía no se han buscado.
  Future<int?> duelos(String u) async =>
      (await db.rawQuery('SELECT SUM(n_games) n FROM duels WHERE username=?', [u])).first['n'] as int?;

  /// Lo que jugó en esta posición contra ti.
  Future<List<Map<String, Object?>>> libroDuelo(String u, String epd) => db.rawQuery(
      'SELECT uci, SUM(n) n FROM duel_moves WHERE username=? AND epd=? GROUP BY uci ORDER BY n DESC', [u, epd]);

  Future<List<Map<String, Object?>>> libroRival(String u, String epd) => db.rawQuery(
      'SELECT uci, SUM(n) n, SUM(points) points FROM rival_moves '
      'WHERE username=? AND epd=? AND mine=1 GROUP BY uci ORDER BY n DESC', [u, epd]);

  /// Todo lo que se ha jugado en una posición de sus partidas, sea turno de él o de su oponente.
  Future<List<Map<String, Object?>>> arbolRival(String u, String epd, {required bool turnoSuyo}) =>
      db.rawQuery(
          'SELECT uci, SUM(n) n, SUM(points) points FROM rival_moves '
          'WHERE username=? AND epd=? AND mine=? GROUP BY uci ORDER BY n DESC LIMIT 12',
          [u, epd, turnoSuyo ? 1 : 0]);

  /// Qué pasa cuando al rival le juegan tus cursos: (veces, puntos del rival) por curso.
  Future<Map<String, (int, double)>> cursosContra(String u) async => {
        for (final c in ramas)
          c.slug: await db.rawQuery(
              'SELECT COALESCE(SUM(n),0) n, COALESCE(SUM(points),0) p FROM rival_moves '
              'WHERE username=? AND epd=? AND mine=0 AND uci=?',
              [u, epdDe(jugarTodas(c.puerta)), c.puertaJugada]).then((r) =>
              (r.first['n'] as int, (r.first['p'] as num).toDouble()))
      };

  /// Aperturas del rival con cada color y cuánto rinde en ellas.
  Future<List<Map<String, Object?>>> aperturasRival(String u) => db.rawQuery(
      'SELECT opening, color, SUM(n) n, SUM(points) points FROM rival_openings '
      'WHERE username=? GROUP BY opening, color ORDER BY n DESC', [u]);
}

class Resumen {
  const Resumen({
    required this.racha, required this.xpHoy, required this.semana, required this.pendientes,
    required this.vistas, required this.dominadas, required this.total, required this.porModo,
    this.curso = '', this.porCurso = const {}, this.errores = 0, this.erroresHoy = 0, this.cursos = const [],
  });
  final String curso; // apertura elegida para hoy; vacío = todas
  final Map<String, (int, int)> porCurso; // (lecciones, vistas)
  final List<Curso> cursos;
  final int errores, erroresHoy; // lecciones nacidas de tus partidas, y las que tocan hoy
  final int racha, xpHoy, pendientes, vistas, dominadas, total;
  final List<int> semana;
  final Map<String, int> porModo;
}

/// Elo de rendimiento: el nivel con el que lo esperado iguala a lo conseguido contra esos rivales.
class Rendimiento {
  const Rendimiento(this.partidas, this.total, this.bloques, this.reciente, this.anterior);
  final int partidas;
  final (int, int) total, reciente; // (elo, margen al 95 %)
  final (int, int)? anterior; // todo lo previo al bloque reciente
  final List<int> bloques; // un Elo por cada 30 partidas, del más viejo al más nuevo
  static const bloque = 30, minimo = 15;

  static Rendimiento? de(List<(double, int)> ps) {
    if (ps.length < minimo) return null;
    final corte = math.max(0, ps.length - bloque);
    final previas = ps.sublist(0, corte);
    return Rendimiento(ps.length, elo(ps), [
      for (var i = ps.length % bloque; i + bloque <= ps.length; i += bloque) elo(ps.sublist(i, i + bloque)).$1
    ], elo(ps.sublist(corte)), previas.length < minimo ? null : elo(previas));
  }

  static (int, int) elo(List<(double, int)> ps) {
    final s = ps.fold<double>(0, (a, p) => a + p.$1), n = ps.length;
    var bajo = 0.0, alto = 4000.0;
    for (var i = 0; i < 50; i++) {
      final m = (bajo + alto) / 2;
      final e = ps.fold<double>(0, (a, p) => a + 1 / (1 + math.pow(10, (p.$2 - m) / 400)));
      e < s ? bajo = m : alto = m;
    }
    final f = (s / n).clamp(.02, .98);
    return (bajo.round(), (1.96 * 400 / math.ln10 / math.sqrt(n * f * (1 - f))).round());
  }

  /// Solo se habla de subir o bajar si la diferencia supera el margen de error.
  String get veredicto {
    final a = anterior;
    if (a == null) return 'Faltan partidas para comparar';
    final d = reciente.$1 - a.$1;
    final margen = math.sqrt(math.pow(reciente.$2, 2) + math.pow(a.$2, 2));
    if (d.abs() <= margen) return 'Sin cambio claro (${d >= 0 ? '+' : '−'}${d.abs()}, margen ±${margen.round()})';
    return d > 0 ? 'Subiendo: +$d' : 'Bajando: −${d.abs()}';
  }
}
