import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dartchess/dartchess.dart';
import 'package:sqflite/sqflite.dart';

import 'ajedrez.dart';
import 'base.dart';
import 'errores.dart';
import 'estilo.dart';
import 'gente.dart';
import 'perfil.dart';
import 'libro.dart';
import 'lichess.dart';
import 'motor.dart';
import 'revision.dart';
import 'ventajas.dart';

typedef Avance = void Function(String texto, double? fraccion);

/// Mismo identificador estable que ident() del pipeline.
String ident(List<String> partes) =>
    sha1.convert(utf8.encode(partes.join('|'))).toString().substring(0, 16);

class _Conteo {
  int n = 0;
  double puntos = 0;
  int victorias = 0;
  String ref = '';
  List<String> previas = const [];
  String apertura = '';
}

typedef _Arbol = (Map<(String, String, bool), _Conteo>, Map<(String, String), _Conteo>);

/// Lo que hace crecer la app sin computador: líneas nuevas, líneas más profundas, partidas recientes
/// y rivales. Todo se analiza con el Stockfish del celular.
class Evolucion {
  Evolucion(this.base, this.motor);
  final Base base;
  final Motor motor;

  // ------------------------------------------------------------------ piezas comunes

  Future<String> _apertura(DatabaseExecutor t, String nombre) async {
    final (slug, visible, nucleo) = familia(nombre);
    await t.insert('openings', {'id': slug, 'name': visible, 'is_core': nucleo ? 1 : 0},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    return slug;
  }

  /// Apertura conocida más profunda del camino; sirve para clasificar líneas nuevas.
  Future<String> aperturaDe(List<String> jugadas) async {
    var p = Chess.initial as Position;
    final epds = [epdDe(p)];
    for (final u in jugadas) {
      p = jugar(p, u);
      epds.add(epdDe(p));
    }
    final r = await base.db.rawQuery(
        'SELECT epd, opening_id FROM positions WHERE opening_id IS NOT NULL AND epd IN '
        '(${List.filled(epds.length, '?').join(',')})',
        epds);
    final mapa = {for (final f in r) f['epd']: f['opening_id'] as String};
    return epds.reversed.map((e) => mapa[e]).firstWhere((o) => o != null, orElse: () => null) ?? 'otras';
  }

  Future<String> _guardarPosicion(
      DatabaseExecutor t, Position p, int ply, String apertura, List<Linea> ls) async {
    final epd = epdDe(p), id = ident(['pos', epd]);
    await t.insert('openings', {'id': 'otras', 'name': 'Otras', 'is_core': 0},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    await t.insert(
        'positions',
        {
          'id': id, 'epd': epd, 'zobrist': '', 'side': p.turn == Side.white ? 'w' : 'b',
          'ply': ply, 'opening_id': apertura,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore);
    if (ls.isNotEmpty) {
      await t.update('positions', {'engine': motor.nombre, 'depth': ls.first.profundidad},
          where: 'id=? AND engine IS NULL', whereArgs: [id]);
    }
    for (final (i, l) in ls.indexed) {
      await t.insert(
          'engine_lines',
          {
            'position_id': id, 'rank': i + 1, 'uci': l.uci, 'cp': l.cp,
            'attack': Rasgos.de(p, l.uci).indice, 'pv': l.pv,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    return id;
  }

  Future<bool> _guardarLeccion({
    required Position p,
    required List<String> previas,
    required List<Linea> ls,
    required String modo,
    required String tipo,
    required String fuente,
    required String solucion,
    required List<String> aceptadas,
    required String explicacion,
    required String apertura,
    String? referencia,
    String? jugada,
    String? padre,
    double prioridad = 60,
    int frecuencia = 0,
    double? rendimiento,
    String? clave, // identidad propia; sin ella sale del contenido
  }) =>
      base.db.transaction((t) async {
        final pid = await _guardarPosicion(t, p, previas.length, apertura, ls);
        final s = ls.firstWhere((l) => l.uci == solucion);
        final j = ls.where((l) => l.uci == jugada).firstOrNull;
        final n = await t.insert(
            'lessons',
            {
              'id': clave ?? ident([tipo, fuente, epdDe(p), jugada ?? solucion, if (tipo == 'rival') referencia!]),
              'mode': modo, 'kind': tipo, 'source': fuente, 'master_ref': referencia,
              'position_id': pid, 'opening_id': apertura, 'lead': previas.join(' '),
              'played_uci': jugada, 'solution_uci': solucion, 'accepted': aceptadas.join(' '),
              'engine_uci': ls.first.uci, 'cp_solution': s.cp, 'cp_played': j?.cp,
              'win_loss': j == null ? null : perdida(ls, j),
              'attack': Rasgos.de(p, solucion).indice, 'frequency': frecuencia, 'score': rendimiento,
              'continuation': s.pv.split(' ').skip(1).take(4).join(' '),
              'explanation': explicacion, 'priority': prioridad, 'parent_id': padre,
              'created_by': 'app',
            },
            conflictAlgorithm: ConflictAlgorithm.ignore);
        return n > 0;
      });

  // ------------------------------------------------------------------ 1. línea nueva

  /// Convierte una línea armada en el tablero en lecciones: una por cada jugada de [bando].
  /// Devuelve cuántas creó y las jugadas que Stockfish considera un error.
  Future<(int, List<String>)> guardarLinea(List<String> jugadas, Side bando, {Avance? avance}) async {
    var p = Chess.initial as Position;
    var creadas = 0;
    final malas = <String>[];
    final apertura = await aperturaDe(jugadas);
    for (final (i, u) in jugadas.indexed) {
      if (p.turn == bando && i >= 2) {
        avance?.call('Analizando ${san(p, u)}', i / jugadas.length);
        final ls = await motor.analizarCon(p.fen, u);
        final l = ls.firstWhere((x) => x.uci == u), per = perdida(ls, l);
        final mala = per >= alerta;
        if (mala) malas.add(san(p, u));
        final mejor = ls.first;
        if (await _guardarLeccion(
          p: p, previas: jugadas.sublist(0, i), ls: ls, modo: 'mejorar', tipo: 'propia',
          fuente: 'tatancho', solucion: u, aceptadas: [u], jugada: u, apertura: apertura, prioridad: 100,
          explicacion: '${san(p, u)} ${Rasgos.de(p, u).idea}. Línea que armaste tú '
              '(${textoEval(l.cp)}).${mala ? ' Ojo: Stockfish prefiere ${san(p, mejor.uci)}, '
                  '${textoEval(mejor.cp)}.' : ''}',
        )) {
          creadas++;
        }
      }
      p = jugar(p, u);
    }
    return (creadas, malas);
  }

  // ------------------------------------------------------------------ libro de aperturas

  /// Lleva a las lecciones todo lo que el libro ya calculó. Devuelve (nuevas, corregidas).
  Future<(int, int)> ensenarLibro(Libro l) async {
    var nuevas = 0, corregidas = 0;
    await for (final (n, js) in base.recorrer(l)) {
      final (a, b) = await ensenarPosicion(l, js, n);
      nuevas += a;
      corregidas += b;
    }
    return (nuevas, corregidas);
  }

  /// Repasa todos los libros: tras una actualización, el contenido nuevo no deshace lo corregido.
  Future<void> ensenarLibros() async {
    for (final l in await base.libros()) {
      await ensenarLibro(l);
    }
  }

  /// Una posición del libro donde te toca: crea su lección o corrige las que enseñan otra jugada.
  /// [orden] es su lugar en el libro; lo más probable va primero.
  Future<(int, int)> ensenarPosicion(Libro l, List<String> js, int orden) async {
    final p = jugarTodas(js), epd = epdDe(p);
    // La entrada a un curso la decides tú: ahí el libro no opina.
    if (p.turn != l.lado || puertaDeCurso(js) || antesDeLaFirma(l, js)) return (0, 0);
    final x = await base.pensado(epd);
    if (x == null || x.lineas.isEmpty) return (0, 0);
    final b = x.lineas.first;
    final validas = [for (final y in x.lineas) if (perdida(x.lineas, y) <= 3) y.uci];
    var veces = 0;
    if (js.isNotEmpty) {
      final antes = await base.arbolPropio(epdDe(jugarTodas(js.take(js.length - 1))), mio: false);
      veces = antes.where((f) => f['uci'] == js.last).firstOrNull?['n'] as int? ?? 0;
    }
    final g = (await Gente.obtener()).en(epd).where((c) => c.uci == b.uci).firstOrNull;
    final rinde = g == null || g.n < 100 ? null : (100 * (l.lado == Side.white ? g.puntos : g.n - g.puntos) / g.n).round();
    final texto = '${san(p, b.uci)} ${Rasgos.de(p, b.uci).idea}. Tu libro: ${textoEval(b.cp)}, riesgo ${riesgo(b.cp)}.'
        '${veces == 0 ? '' : ' Te han llegado aquí ${veces == 1 ? 'una vez' : '$veces veces'}.'}'
        '${rinde == null ? '' : ' En ${g!.n} partidas de otros jugadores rindió $rinde %.'}';
    // Tus líneas propias y las de los ídolos piden una jugada concreta: no se tocan.
    final filas = await base.db.rawQuery(
        "SELECT l.*, p.epd FROM lessons l JOIN positions p ON p.id=l.position_id WHERE p.epd=? AND l.active=1 "
        "AND l.mode='mejorar' AND l.kind NOT IN ('propia','idolo')", [epd]);
    var quedan = 0, corregidas = 0;
    for (final y in filas.map(Leccion.new)) {
      if (y.tipo == 'alerta' && y.jugada == b.uci) {
        // Te pedía algo mejor que lo que juegas, y lo que juegas es lo mejor.
        await base.db.update('lessons', {'active': 0}, where: 'id=?', whereArgs: [y.id]);
        corregidas++;
        continue;
      }
      quedan++;
      if (y.solucion == b.uci) continue;
      final vieja = [for (final f in await base.lineasMotor(epd)) if (f['uci'] == y.solucion) f['cp'] as int].firstOrNull ?? y.cp ?? b.cp;
      final ls = conLibro(x, y.solucion, Linea(y.solucion, vieja, y.solucion, 0)) ?? x.lineas;
      final suya = ls.where((z) => z.uci == y.solucion).firstOrNull;
      final sigue = suya != null && perdida(ls, suya) <= 3;
      final jugada = x.lineas.where((z) => z.uci == y.jugada).firstOrNull;
      await base.db.transaction((t) async {
        await t.update(
            'lessons',
            {
              'solution_uci': b.uci, 'accepted': {...validas, if (sigue) y.solucion}.join(' '), 'engine_uci': b.uci,
              'cp_solution': b.cp, 'attack': Rasgos.de(p, b.uci).indice,
              if (jugada != null) ...{'cp_played': jugada.cp, 'win_loss': perdida(x.lineas, jugada)},
              if (y.tipo != 'alerta') 'kind': 'maestro',
              'continuation': b.pv.split(' ').skip(1).take(4).join(' '),
              'explanation': '$texto Antes la lección pedía ${san(p, y.solucion)}'
                  '${sigue ? ', que también vale.' : suya == null ? '.' : ', que queda en ${textoEval(suya.cp)}.'}',
            },
            where: 'id=?', whereArgs: [y.id]);
        // Lo aprendido ya no sirve: vuelve a repaso hoy, en la misma caja.
        if (!sigue) await t.update('srs_progress', {'due_day': hoy}, where: 'lesson_id=? AND due_day>?', whereArgs: [y.id, hoy]);
      });
      corregidas++;
    }
    if (quedan > 0) return (0, corregidas);
    final nueva = await _guardarLeccion(
      p: p, previas: js, ls: x.lineas, modo: 'mejorar', tipo: 'maestro', fuente: 'tatancho', clave: ident(['libro', epd]),
      solucion: b.uci, aceptadas: validas, explicacion: texto, frecuencia: veces,
      apertura: l.id.contains(' ') ? await aperturaDe(js) : l.id, // los libros de un curso llevan su nombre
      prioridad: 135 - 60 * math.min(1, orden / l.tope),
    );
    if (nueva) return (1, corregidas);
    // Ya existía: si el cálculo largo cambió la mejor jugada, el ciclo de arriba la corrige.
    return (0, corregidas);
  }

  // ------------------------------------------------------------------ 2. profundizar

  /// Toma lecciones dominadas y agrega la jugada siguiente de la línea, más allá de la jugada 10.
  Future<int> profundizar({int max = 5, int cajaMinima = 3, Avance? avance}) async {
    final filas = await base.db.rawQuery(
        "SELECT l.*, p.epd, s.box FROM lessons l JOIN positions p ON p.id=l.position_id "
        "JOIN srs_progress s ON s.lesson_id=l.id WHERE l.active=1 AND ${Base.delBando} AND s.deepened=0 AND s.box>=? "
        "AND l.mode IN ('mejorar','idolos') ORDER BY s.box DESC, l.priority DESC LIMIT ?",
        [cajaMinima, max]);
    var creadas = 0;
    for (final (i, f) in filas.indexed) {
      avance?.call('Profundizando ${i + 1} de ${filas.length}', i / filas.length);
      if (await _profundizarUna(Leccion(f))) creadas++;
      await base.db.update('srs_progress', {'deepened': 1}, where: 'lesson_id=?', whereArgs: [f['id']]);
    }
    return creadas;
  }

  Future<bool> _profundizarUna(Leccion l) async {
    final previas = [...l.previas, l.solucion];
    var p = jugarTodas(previas);
    if (p.isGameOver) return false;
    // Responde lo que más te juegan de verdad; si no hay datos, lo mejor según Stockfish.
    final real = await base.db.rawQuery(
        "SELECT m.uci, m.n_games FROM moves m JOIN positions q ON q.id=m.position_id "
        "WHERE q.epd=? AND m.source='rival' AND m.n_games>=3 ORDER BY m.n_games DESC LIMIT 1",
        [epdDe(p)]);
    final String respuesta;
    if (real.isNotEmpty) {
      respuesta = real.first['uci'] as String;
    } else {
      final r = await motor.analizar(p.fen, multipv: 1);
      if (r.isEmpty) return false;
      respuesta = r.first.uci;
    }
    final texto = 'Tras ${san(p, respuesta)}'
        '${real.isNotEmpty ? ', lo que más te responden (${real.first['n_games']} veces)' : ''}: ';
    previas.add(respuesta);
    p = jugar(p, respuesta);
    if (p.isGameOver) return false;
    final ls = await motor.analizar(p.fen, ms: 1200);
    if (ls.isEmpty) return false;
    final e = eleccionDeAtaque(p, ls);
    return _guardarLeccion(
      p: p, previas: previas, ls: ls, modo: 'mejorar', tipo: 'profunda', fuente: 'tatancho',
      solucion: e.uci, aceptadas: sanas(ls).map((x) => x.uci).toList(),
      apertura: l.aperturaId ?? 'otras', padre: l.id, prioridad: 90,
      explicacion: '$texto${san(p, e.uci)} ${Rasgos.de(p, e.uci).idea} (${textoEval(e.cp)}, Stockfish).',
    );
  }

  // ------------------------------------------------------------------ 3. partidas recientes

  /// Trae tus partidas nuevas y convierte en lecciones los errores de apertura que más repites.
  Future<(int, int)> sincronizar(Lichess api, {Avance? avance}) async {
    if (await base.sinLichess()) throw ErrorLichess('Conecta tu usuario de Lichess en Ajustes para traer tus partidas.');
    final yo = await base.meta('lichess_user') ?? 'Tatancho';
    final ultima = await base.meta('last_game_utc');
    final desde = ultima == null || ultima.trim().isEmpty
        ? null
        : DateTime.tryParse('${ultima.replaceAll('.', '-').replaceFirst(' ', 'T')}Z');
    avance?.call('Buscando partidas nuevas de $yo', null);
    // Sin tope práctico: con uno bajo, tras una pausa larga se perderían las partidas más viejas.
    final todas = await api.partidas(yo, desde: desde, max: 10000, cortas: true,
        avance: (n) => avance?.call('$n partidas nuevas', null));
    return incorporar(todas, yo, avance: avance);
  }

  /// Las partidas más recientes de quien entrena: de Lichess o, si no tiene cuenta, las que jugó aquí.
  Future<List<PartidaLichess>> misPartidas(Lichess api, {required int max, bool cortas = false, bool completas = false, void Function(int)? avance}) async =>
      await base.sinLichess()
          ? (await base.partidasLocales(max)).where((g) => cortas || !g.corta).toList()
          : await api.partidas(await base.meta('lichess_user') ?? 'Tatancho', max: max, cortas: cortas, completas: completas, avance: avance);

  /// Conecta una cuenta de Lichess a quien empezó sin ella. Conserva todo su progreso.
  Future<String> conectarLichess(Lichess api, String u, {Avance? avance}) async {
    avance?.call('Buscando a $u en Lichess', null);
    final n = (await api.usuario(u))['username'] as String? ?? u;
    final ps = await api.partidas(n, max: 600, cortas: true, avance: (k) => avance?.call('$k partidas', k / 600));
    for (final (k, v) in [('lichess_user', n), ('persona', n), ('sin_lichess', '0')]) {
      await base.ponerMeta(k, v);
    }
    // Las medidas de antes usaban otra escala: el punto de partida se fija de nuevo.
    await base.db.delete('skill_start');
    await incorporar(ps, n, avance: avance);
    return n;
  }

  /// Suma partidas ya descargadas: árbol, Elo por curso y lecciones con los errores recientes.
  Future<(int, int)> incorporar(List<PartidaLichess> todas, String yo, {Avance? avance}) async {
    if (todas.isEmpty) return (0, 0);
    final ps = todas.where((p) => !p.corta).toList();
    final conteo = (await _contarAparte(ps, yo)).$1;
    await base.db.transaction((t) async {
      for (final e in conteo.entries) {
        final (epd, uci, propia) = e.key;
        final c = e.value;
        final p = posDeEpd(epd);
        final pid = await _guardarPosicion(
            t, p, c.previas.length, await _apertura(t, c.apertura), const []);
        await t.rawInsert(
            'INSERT INTO moves(position_id,source,uci,n_wins,n_games,score,game_ref) VALUES (?,?,?,?,?,?,?) '
            'ON CONFLICT(position_id,source,uci) DO UPDATE SET '
            'score=(COALESCE(score,0)*n_games+excluded.score*excluded.n_games)/(n_games+excluded.n_games),'
            'n_wins=n_wins+excluded.n_wins, n_games=n_games+excluded.n_games',
            [pid, propia ? 'tatancho' : 'rival', uci, c.victorias, c.n, c.puntos / c.n, c.ref]);
      }
      for (final g in todas.where((g) => g.esBlancas(yo) && g.ritmo.isNotEmpty)) {
        if (g.eloBlancas == null || g.eloNegras == null) continue;
        for (final r in ramas) {
          if (!r.contiene(_ucis(g.sans, r.hasta + 3))) continue;
          await t.insert(
              'course_games',
              {
                'game_id': g.id, 'course': r.slug, 'played_utc': _utc(g.fecha), 'speed': g.ritmo,
                'my_elo': g.eloBlancas, 'rival_elo': g.eloNegras, 'points': g.puntos(yo),
              },
              conflictAlgorithm: ConflictAlgorithm.ignore);
          break;
        }
      }
      await Perfiles.anotarPartidas(t, todas, yo);
      final f = _utc(todas.map((p) => p.fecha).reduce((a, b) => a.isAfter(b) ? a : b));
      await Base.ponerMetaEn(t, 'last_game_utc', f);
    });
    // Se examinan las decisiones más repetidas; analizar todo tomaría demasiado en el celular.
    final mias = conteo.entries.where((e) => e.key.$3 && e.value.previas.length >= 4).toList()
      ..sort((a, b) => b.value.n.compareTo(a.value.n));
    var creadas = 0;
    final revisar = mias.take(30).toList();
    for (final (i, e) in revisar.indexed) {
      avance?.call('Revisando tus jugadas', i / revisar.length);
      final (epd, uci, _) = e.key;
      final ya = await base.db.rawQuery(
          'SELECT 1 FROM lessons l JOIN positions p ON p.id=l.position_id WHERE p.epd=? AND l.played_uci=? LIMIT 1',
          [epd, uci]);
      if (ya.isNotEmpty || cursoDe(e.value.previas, uci) != null) continue;
      final p = posDeEpd(epd);
      final ls = await motor.analizarCon(p.fen, uci, ms: 400);
      final l = ls.firstWhere((x) => x.uci == uci);
      if (perdida(ls, l) < alerta) continue;
      final s = eleccionDeAtaque(p, ls), c = e.value;
      if (await _guardarLeccion(
        p: p, previas: c.previas, ls: ls, modo: 'mejorar', tipo: 'alerta', fuente: 'tatancho',
        referencia: c.ref, solucion: s.uci, jugada: uci, aceptadas: sanas(ls).map((x) => x.uci).toList(),
        apertura: await aperturaDe(c.previas), prioridad: 110, frecuencia: c.n, rendimiento: c.puntos / c.n,
        explicacion: '${san(p, s.uci)} ${Rasgos.de(p, s.uci).idea} (${textoEval(s.cp)}, Stockfish). '
            'En tus partidas recientes jugaste ${san(p, uci)} ${c.n == 1 ? 'una vez' : '${c.n} veces'}: '
            'queda en ${textoEval(l.cp)}.',
      )) {
        creadas++;
      }
    }
    return (todas.length, creadas);
  }

  // ------------------------------------------------------------------ tus errores

  /// Repasa una partida entera, comprueba a fondo cada error tuyo y vuelve lección los tres peores.
  /// Se guarda todo al final: una partida interrumpida no deja datos a medias. Devuelve (errores, lecciones).
  Future<(int, int)> estudiarPartida(PartidaLichess g, String yo, {int ms = 300, int msFondo = 1000, void Function(double)? avance}) async {
    final x = Partida.deLichess(g, yo), js = x.jugadas, lado = x.lado;
    if (lado == null) return (0, 0);
    final rs = <Revisada>[];
    await for (final r in revisar(motor, js, yo: lado, base: base, ms: ms)) {
      rs.add(r);
      avance?.call(rs.length / js.length);
    }
    int mio(int cp) => lado == Side.white ? cp : -cp;
    bool apuro(int i) => enApuro(i < g.relojes.length ? g.relojes[i] : null, g.inicial);
    final mias = rs.where((r) => r.antes.turn == lado).toList();
    final graves = <(Revisada, Pensado, TipoError)>[];
    for (final r in mias.where((r) => r.clase.index >= Clase.error.index)) {
      // La primera lectura solo sospecha. Lo que se enseña se comprueba con tres segundos.
      final f = await revisar(motor, js.sublist(0, r.indice + 1), yo: lado, base: base, ms: msFondo, msCritico: msFondo * 3, desde: r.indice).first;
      if (f.clase.index < Clase.error.index) continue;
      final p = await base.pensado(epdDe(f.antes));
      if (p == null) continue;
      graves.add((f, p, tipoDe(f.antes, f.linea, mio(f.cp), f.lineaMejor, p.lineas.first.cp)));
    }
    final curso = lado == Side.white ? ramas.where((r) => r.contiene(js)).firstOrNull?.slug : null;
    final apertura = curso ?? await aperturaDe(js.take(20).toList());
    // Los tres peores, y la misma idea una sola vez aunque se te pasara en varias jugadas.
    final peores = <int>{}, ideas = <String>{};
    for (final (r, p, _) in [...graves]..sort((a, b) => b.$1.cede.compareTo(a.$1.cede))) {
      if (peores.length < 3 && ideas.add(p.lineas.first.uci)) peores.add(r.indice);
    }
    final f = g.fecha.toLocal(), rival = lado == Side.white ? g.negras : g.blancas;
    final fichas = <int, String>{};
    var lecciones = 0;
    for (final (r, p, t) in graves.where((e) => peores.contains(e.$1.indice))) {
      final epd = epdDe(r.antes), b = p.lineas.first;
      // Si esa posición ya tiene lección, el error la señala en vez de repetirla.
      final ya = await base.db.rawQuery(
          "SELECT l.id FROM lessons l JOIN positions p ON p.id=l.position_id WHERE p.epd=? AND l.active=1 AND l.mode='mejorar' "
          "AND l.solution_uci=? LIMIT 1", [epd, b.uci]);
      final id = ya.isNotEmpty ? ya.first['id'] as String : ident(['error', epd]);
      fichas[r.indice] = id;
      if (ya.isNotEmpty) continue;
      if (await _guardarLeccion(
        p: r.antes, previas: js.sublist(0, r.indice), ls: p.lineas, modo: 'mejorar', tipo: 'alerta', fuente: 'tatancho',
        clave: id, referencia: g.ritmo == 'local' ? null : 'https://lichess.org/${g.id}', solucion: b.uci, jugada: r.uci,
        aceptadas: [for (final y in sanas(p.lineas)) if (y.uci != r.uci) y.uci],
        apertura: apertura, prioridad: 130 + r.cede / 5, frecuencia: 1, rendimiento: g.puntos(yo),
        explicacion: 'En tu partida contra $rival (${f.day}/${f.month}/${f.year}) jugaste ${san(r.antes, r.uci)}: '
            '${t.nombre.toLowerCase()}${apuro(r.indice) ? ', con poco tiempo' : ''}. ${r.texto.skip(1).take(2).join(' ')} ${t.consejo}',
      )) {
        lecciones++;
      }
    }
    // Si no ganaste y estuviste claramente mejor, esa posición vuelve para que la ganes.
    final v = g.puntos(yo) < 1 ? primeraVentaja(rs, lado) : null;
    await base.db.transaction((t) async {
      if (v != null) {
        await t.insert('advantages', {'epd': epdDe(v.antes), 'game_id': g.id, 'rival': rival, 'cp': mio(rs[v.indice - 1].cp), 'due_day': hoy},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await t.insert('studied_games', {
        'game_id': g.id, 'played_ms': g.fecha.millisecondsSinceEpoch, 'speed': g.ritmo, 'side': lado == Side.white ? 'w' : 'b',
        'rival': rival, 'points': g.puntos(yo), 'ending': g.estado, 'course': curso,
        'moves': [
          for (final r in mias)
            '${faseDe(r.antes, r.indice).index}:${(r.clase == Clase.gambito ? 0 : r.cede).toStringAsFixed(1)}:${apuro(r.indice) ? 1 : 0}'
        ].join(' '),
        // Una ventaja cuenta si duró: tenerla tras tu jugada significa que la viste.
        'best_cp': mias.isEmpty ? 0 : mias.map((r) => mio(r.cp)).reduce(math.max), 'last_cp': rs.isEmpty ? 0 : mio(rs.last.cp),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      for (final (r, _, k) in graves) {
        await t.insert('mistakes', {
          'game_id': g.id, 'ply': r.indice, 'type': k.name, 'phase': faseDe(r.antes, r.indice).name, 'loss': r.cede,
          'played': r.uci, 'hurry': apuro(r.indice) ? 1 : 0, 'lesson_id': fichas[r.indice],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
    return (graves.length, lecciones);
  }

  // Estático a propósito: un cierre dentro del método arrastraría el motor, que no cruza de hilo.
  static Future<_Arbol> _contarAparte(List<PartidaLichess> ps, String u) =>
      Isolate.run(() => _contar(ps, u));

  static String _utc(DateTime d) {
    final f = d.toUtc().toIso8601String();
    return '${f.substring(0, 10).replaceAll('-', '.')} ${f.substring(11, 19)}';
  }

  static List<String> _ucis(List<String> sans, int n) {
    Position p = Chess.initial;
    final out = <String>[];
    for (final s in sans.take(n)) {
      final m = p.parseSan(s);
      if (m == null) break;
      out.add(uciDe(p, m));
      p = p.playUnchecked(m);
    }
    return out;
  }

  /// Suma qué se jugó en las primeras [plies] medias jugadas. Llave: (posición, jugada, ¿la hizo [u]?).
  static _Arbol _contar(
      List<PartidaLichess> ps, String u, {int plies = 20}) {
    final jugadas = <(String, String, bool), _Conteo>{};
    final aperturas = <(String, String), _Conteo>{};
    for (final g in ps) {
      final blancas = g.esBlancas(u), pts = g.puntos(u);
      final a = aperturas.putIfAbsent((familia(g.apertura).$2, blancas ? 'w' : 'b'), _Conteo.new);
      a.n++;
      a.puntos += pts;
      Position p = Chess.initial;
      final previas = <String>[];
      for (final s in g.sans.take(plies)) {
        final m = p.parseSan(s);
        if (m == null) break;
        final uci = uciDe(p, m);
        final c = jugadas.putIfAbsent((epdDe(p), uci, (p.turn == Side.white) == blancas), _Conteo.new);
        if (c.n == 0) {
          c.previas = [...previas];
          c.apertura = g.apertura;
        }
        c.n++;
        c.puntos += pts;
        if (pts == 1) c.victorias++;
        c.ref = 'https://lichess.org/${g.id}';
        previas.add(uci);
        p = p.playUnchecked(m);
      }
    }
    return (jugadas, aperturas);
  }

  // ------------------------------------------------------------------ 4. rivales

  static const pliesRival = 30; // 15 jugadas de cada lado

  /// Baja las [max] partidas más recientes del rival y arma su árbol de 15 jugadas.
  Future<String> agregarRival(Lichess api, String texto, {int max = 1000, Avance? avance}) async {
    final u = Lichess.usuarioDe(texto);
    avance?.call('Buscando a $u', null);
    final d = await api.usuario(u);
    if (d['disabled'] == true) throw ErrorLichess('La cuenta $u está cerrada en Lichess.');
    final nombre = d['username'] as String;
    // La fuerza se toma del ritmo que más juega.
    var ritmo = '', rating = 1500, mas = -1;
    for (final k in ['bullet', 'blitz', 'rapid', 'classical']) {
      final f = (d['perfs'] as Map?)?[k] as Map?;
      if (f != null && (f['games'] as int) > mas) {
        mas = f['games'] as int;
        rating = f['rating'] as int;
        ritmo = k;
      }
    }
    final ps = await api.partidas(nombre,
        max: max,
        avance: (n) => avance?.call('$n partidas de $nombre', math.min(1, n / max)));
    if (ps.isEmpty) throw ErrorLichess('$nombre no tiene partidas estándar que se puedan usar.');
    avance?.call('Armando el árbol de ${ps.length} partidas', null);
    final arbol = await _arbol(ps, nombre);
    (double, double)? h2h;
    try {
      h2h = await base.sinLichess() ? null : await api.historial(await base.meta('lichess_user') ?? 'Tatancho', nombre);
    } on ErrorLichess {
      h2h = null; // sin historial el módulo funciona igual
    }
    await base.db.transaction((t) async {
      final fila = {
        'username': nombre, 'rating': rating, 'speed': ritmo, 'h2h_me': h2h?.$1, 'h2h_rival': h2h?.$2,
        'fetched_ms': DateTime.now().millisecondsSinceEpoch,
      };
      // Actualizar y no reemplazar: así no se pierden las otras cuentas que ya le sumaste.
      if (await t.update('rivals', fila, where: 'username=?', whereArgs: [nombre]) == 0) {
        await t.insert('rivals', fila);
      }
      await _guardarCuenta(t, nombre, nombre, ps.length, arbol, 'lichess');
    });
    try {
      await traerDuelos(api, nombre, avance: avance);
    } on ErrorLichess {
      // Se vuelve a intentar al simular la primera partida.
    }
    return nombre;
  }

  /// Baja las partidas del rival contra quien usa la app. Devuelve cuántas hay.
  Future<int> traerDuelos(Lichess api, String rival, {Avance? avance}) async {
    if (await base.sinLichess()) {
      await _guardarDuelos(rival, rival, const []);
      return 0;
    }
    final yo = await base.meta('lichess_user') ?? 'Tatancho';
    avance?.call('Buscando sus partidas contra ti', null);
    final ps = await api.partidas(rival, max: 1000, cortas: true, contra: yo, avance: (n) => avance?.call('$n partidas contra ti', null));
    await _guardarDuelos(rival, rival, ps);
    return ps.length;
  }

  Future<void> _guardarDuelos(String rival, String cuenta, List<PartidaLichess> ps) async {
    final (jugadas, _) = await _arbol(ps, cuenta);
    await base.db.transaction((t) async {
      for (final x in ['duels', 'duel_moves']) {
        await t.delete(x, where: 'username=? AND account=?', whereArgs: [rival, cuenta]);
      }
      final lote = t.batch()..insert('duels', {'username': rival, 'account': cuenta, 'n_games': ps.length});
      for (final MapEntry(key: (epd, uci, suya), value: c) in jugadas.entries) {
        if (suya) lote.insert('duel_moves', {'username': rival, 'account': cuenta, 'epd': epd, 'uci': uci, 'n': c.n});
      }
      await lote.commit(noResult: true);
    });
  }

  /// Suma a [rival] las partidas de otra cuenta suya desde un PGN. Sirve para cuentas cerradas, que
  /// Lichess ya no entrega. Devuelve cuántas partidas encontró.
  Future<int> sumarPgn(String rival, String cuenta, String pgn) async {
    final u = Lichess.usuarioDe(cuenta), clave = u.toLowerCase();
    final ps = <PartidaLichess>[];
    for (final g in PgnGame.parseMultiGamePgn(pgn)) {
      final h = g.headers;
      final b = h['White'] ?? '', n = h['Black'] ?? '', r = h['Result'];
      if (b.toLowerCase() != clave && n.toLowerCase() != clave) continue;
      if ((h['Variant'] ?? 'Standard') != 'Standard' || h.containsKey('FEN')) continue;
      if (r != '1-0' && r != '0-1' && r != '1/2-1/2') continue;
      ps.add(PartidaLichess(h['GameId'] ?? '', b, n, g.moves.mainline().map((m) => m.san).toList(),
          h['Opening'] ?? '', r == '1-0' ? 'white' : (r == '0-1' ? 'black' : null), DateTime.now()));
    }
    if (ps.isEmpty) throw ErrorLichess('El archivo no tiene partidas de $u.');
    final arbol = await _arbol(ps, u);
    await base.db.transaction((t) => _guardarCuenta(t, rival, u, ps.length, arbol, 'pgn'));
    final yo = (await base.meta('lichess_user') ?? 'Tatancho').toLowerCase();
    final mias = [for (final g in ps) if (g.blancas.toLowerCase() == yo || g.negras.toLowerCase() == yo) g];
    if (mias.isNotEmpty) await _guardarDuelos(rival, u, mias);
    return ps.length;
  }

  /// En otro hilo: miles de partidas congelarían la pantalla varios segundos.
  static Future<_Arbol> _arbol(List<PartidaLichess> ps, String u) => Isolate.run(() {
        final r = _contar(ps, u, plies: pliesRival);
        // Con muchas partidas, lo que pasó una sola vez pasada la jugada 7 no es un hábito: es ruido
        // y llenaría la base.
        if (ps.length > 1500) r.$1.removeWhere((_, c) => c.n == 1 && c.previas.length >= 14);
        return r;
      });

  Future<void> _guardarCuenta(
      DatabaseExecutor t, String rival, String cuenta, int partidas, _Arbol arbol, String origen) async {
    final (jugadas, aperturas) = arbol;
    await t.delete('rival_accounts', where: 'username=? AND account=?', whereArgs: [rival, cuenta]);
    await t.insert('rival_accounts',
        {'username': rival, 'account': cuenta, 'origin': origen, 'n_games': partidas});
    final lote = t.batch();
    for (final e in jugadas.entries) {
      lote.insert('rival_moves', {
        'username': rival, 'account': cuenta, 'epd': e.key.$1, 'uci': e.key.$2, 'mine': e.key.$3 ? 1 : 0,
        'n': e.value.n, 'points': e.value.puntos, 'lead': e.value.previas.join(' '),
      });
    }
    for (final e in aperturas.entries) {
      lote.insert('rival_openings', {
        'username': rival, 'account': cuenta, 'opening': e.key.$1, 'color': e.key.$2,
        'n': e.value.n, 'points': e.value.puntos,
      });
    }
    await lote.commit(noResult: true);
  }

  /// Elige los puntos de quiebre del rival: posiciones que repite y donde rinde menos de lo normal.
  ///
  /// El rendimiento se ajusta como si cada posición tuviera 10 partidas más con su promedio. Así un
  /// 0 de 3 no parece una debilidad, y un 35 % en 40 partidas sí. Máximo 3 por línea.
  Future<List<Map<String, Object?>>> puntosDeQuiebre(String u, {int max = 45}) async {
    final filas = await base.db.rawQuery(
        'SELECT epd, uci, MIN(lead) lead, SUM(n) n, SUM(points) points FROM rival_moves '
        'WHERE username=? AND mine=1 AND length(lead)>=14 GROUP BY epd, uci HAVING SUM(n)>=2', [u]);
    final t = (await base.db.rawQuery(
        'SELECT SUM(n) n, SUM(points) p FROM rival_openings WHERE username=?', [u])).first;
    if (filas.isEmpty || t['n'] == null) return const [];
    final total = t['n'] as int, media = (t['p'] as num) / total;
    // Con más partidas se exige más repetición, para que sea un hábito y no una casualidad.
    final minimo = math.max(2, total ~/ 400);
    double peso(Map<String, Object?> f) {
      final n = f['n'] as int;
      final ajustado = ((f['points'] as num) + 10 * media) / (n + 10);
      return math.sqrt(n) * (1 + 12 * math.max(0, media - ajustado));
    }

    final orden = filas.where((f) => (f['n'] as int) >= minimo).toList()
      ..sort((a, b) => peso(b).compareTo(peso(a)));
    final porLinea = <String, int>{}, porColor = <bool, int>{};
    return orden
        .where((f) {
          final linea = partir(f['lead'] as String).take(6).join(' ');
          return (porLinea[linea] = (porLinea[linea] ?? 0) + 1) <= 3;
        })
        .where((f) {
          // Mitad para cada color: si no, el color que más juega se lleva todo el cupo.
          final blancas = partir(f['lead'] as String).length.isEven;
          return (porColor[blancas] = (porColor[blancas] ?? 0) + 1) <= (max + 1) ~/ 2;
        })
        .map((f) => {
              ...f,
              'debil': (f['n'] as int) >= 10 &&
                  ((f['points'] as num) + 10 * media) / ((f['n'] as int) + 10) < media - .05,
            })
        .toList();
  }

  /// Quién jugó ya en esta posición exacta: primero los ídolos, después tú.
  Future<Map<String, String>> _precedentes(Position p) async => {
        for (final f in (await base.db.rawQuery(
            'SELECT m.uci, m.source FROM moves m JOIN positions q ON q.id=m.position_id WHERE q.epd=? '
            "AND (m.source IN ('tal','marshall','morphy') OR (m.source='tatancho' AND m.n_wins>=2 AND m.score>=0.5)) "
            "ORDER BY m.source='tatancho' DESC, m.n_wins", [epdDe(p)])))
          f['uci'] as String: f['source'] as String
      };

  /// Convierte los puntos de quiebre en lecciones: castigar un error repetido, o entrar donde sufre.
  Future<int> prepararContra(String u, {Avance? avance}) async {
    final puntos = await puntosDeQuiebre(u);
    var creadas = 0;
    for (final (i, f) in puntos.indexed) {
      avance?.call('Buscando los puntos de quiebre de $u', i / puntos.length);
      final antes = posDeEpd(f['epd'] as String);
      final suya = f['uci'] as String, n = f['n'] as int;
      final l0 = await motor.analizarCon(antes.fen, suya, ms: 300);
      final cede = perdida(l0, l0.firstWhere((x) => x.uci == suya));
      final error = cede >= 7, debil = f['debil'] as bool;
      if (!error && !debil) continue;
      final p = jugar(antes, suya);
      if (p.isGameOver) continue;
      final ls = await motor.analizar(p.fen);
      if (ls.isEmpty) continue;
      // Si un ídolo o tú ya jugaron aquí algo sano, esa es la respuesta; si no, la de más ataque.
      final buenas = sanas(ls), antecedentes = await _precedentes(p);
      final conocida = buenas.where((x) => antecedentes[x.uci] != null).toList()
        ..sort((a, b) => (antecedentes[a.uci] == 'tatancho' ? 1 : 0) - (antecedentes[b.uci] == 'tatancho' ? 1 : 0));
      final s = conocida.firstOrNull ?? eleccionDeAtaque(p, ls);
      final quien = antecedentes[s.uci];
      final previas = [...partir(f['lead'] as String), suya];
      final rinde = (100 * (f['points'] as num) / n).round();
      if (await _guardarLeccion(
        p: p, previas: previas, ls: ls, modo: 'rival', tipo: 'rival', fuente: 'rival', referencia: u,
        solucion: s.uci, aceptadas: buenas.map((x) => x.uci).toList(),
        apertura: await aperturaDe(previas), prioridad: 40 + math.sqrt(n) * 5 + cede + (debil ? 15 : 0),
        frecuencia: n,
        explicacion: '${san(p, s.uci)} ${Rasgos.de(p, s.uci).idea} (${textoEval(s.cp)}, Stockfish). '
            '${quien == null ? '' : quien == 'tatancho' ? 'Ya la has ganado tú. ' : 'La jugó ${_autor[quien]}. '}'
            '$u llega aquí con ${san(antes, suya)}: $n veces y rinde $rinde%.',
      )) {
        creadas++;
      }
    }
    return creadas;
  }

  static const _autor = {'tal': 'Tal', 'marshall': 'Marshall', 'morphy': 'Morphy'};

  /// Rival de práctica en una línea maestra: contesta como te contestan de verdad, con las mismas
  /// frecuencias. Fuera de tus partidas contesta como otros jugadores, y después sigue Stockfish al nivel pedido.
  /// El número dice cuántas partidas la respaldan: positivo si son tuyas, negativo si son de otros, 0 si es Stockfish.
  Future<(String, int)> jugadaDeRama(int elo, Position p, math.Random azar) async {
    final libro = (await base.arbolPropio(epdDe(p), mio: false)).where((f) => (f['n'] as int) >= 2).toList();
    final total = libro.fold(0, (s, f) => s + (f['n'] as int));
    if (total > 0) {
      var k = azar.nextInt(total);
      for (final f in libro) {
        k -= f['n'] as int;
        if (k < 0) return (f['uci'] as String, total);
      }
    }
    // Sin partidas tuyas, contesta como contesta la gente.
    final gente = (await Gente.obtener()).usuales(epdDe(p)), suma = gente.fold(0, (s, c) => s + c.n);
    if (suma > 0) {
      var k = azar.nextInt(suma);
      for (final c in gente) {
        if ((k -= c.n) < 0) return (c.uci, -suma);
      }
    }
    return (await motor.jugadaConElo(p.fen, elo), 0);
  }

  /// Jugada del bot: su libro real mientras exista; después, Stockfish a su nivel.
  Future<(String, int)> jugadaDelRival(String u, int elo, Position p, math.Random azar) async {
    // Si ya se han enfrentado, solo cuenta lo que jugó contra ti. Si no, lo que juega contra todos.
    final libro = (await base.duelos(u) ?? 0) > 0 ? await base.libroDuelo(u, epdDe(p)) : await base.libroRival(u, epdDe(p));
    final total = libro.fold(0, (s, f) => s + (f['n'] as int));
    if (total > 0) {
      var k = azar.nextInt(total);
      for (final f in libro) {
        k -= f['n'] as int;
        if (k < 0) return (f['uci'] as String, total);
      }
    }
    return (await motor.jugadaConElo(p.fen, elo), 0);
  }
}
