import 'dart:math' as math;

import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/services.dart' show rootBundle;
import 'package:sqflite/sqflite.dart';

import 'ajedrez.dart';
import 'base.dart';
import 'cursos.dart';
import 'ejercicios.dart';
import 'errores.dart';
import 'lichess.dart';

/// Las aristas del diagrama, en el orden en que se dibujan.
enum Eje {
  tactica('Táctica'), apertura('Apertura'), blancas('Blancas'), medio('Medio juego'), negras('Negras'), finales('Finales');
  const Eje(this.nombre);
  final String nombre;
}

class Arista {
  const Arista(this.eje, this.elo, this.margen, this.detalle, {this.firme = false});
  const Arista.vacia(this.eje, this.detalle) : elo = null, margen = 0, firme = false;
  final Eje eje;
  final int? elo;
  final int margen; // al 95 %; 0 = sin margen conocido
  final String detalle; // de dónde sale, o qué falta
  final bool firme; // con muestra suficiente para premiar
}

/// Una partida ya reducida a lo que mide el perfil.
typedef Jugada = ({bool blancas, String ritmo, String apertura, String nombre, int mia, int rival, double puntos});

// ---------------------------------------------------------------- Elo a partir de lo que se cede

/// Puntos de % de victoria que cede por jugada alguien de 1800, cuánto cambia por cada 100 de Elo y cuánto varía
/// de una partida a otra. Sale de pipeline/calibrar_fases.py con partidas reales de blitz entre 1400 y 2500.
/// Solo blitz: en bullet lo que se cede casi no cambia con el Elo, así que ahí no se estima nada. Los finales
/// tampoco se distinguen lo suficiente, y por eso salen de los ejercicios.
const _curva = <Fase, (double, double, double)>{Fase.apertura: (3.7, -.11, 1.9), Fase.medio: (6.2, -.37, 3.4)};

/// Cuánto se aleja una fase del nivel general de la misma persona. Es una suposición: evita que pocas partidas
/// muestren saltos enormes.
const _entreFases = 200.0;

/// Elo y margen de quien cede [cede] puntos por jugada en [n] partidas, partiendo de su nivel [general].
(int, int) eloPorLoQueCede(Fase f, double cede, int n, int general, {double previo = _entreFases}) {
  final (a, b, s) = _curva[f]!;
  final medido = (1800 + 100 * (cede - a) / b).clamp(800.0, 2800.0);
  final v = math.pow(100 * s / b, 2) / n, w = previo * previo;
  final peso = w / (w + v);
  return ((general + peso * (medido - general)).round(), (1.96 * math.sqrt(w * v / (w + v))).round());
}

// ---------------------------------------------------------------- premios

enum Prenda {
  gafas('Gafas de cálculo', 'cara'), cadena('Cadena del rey', 'cuello'), tenis('Tenis de iniciativa', 'pies'),
  capa('Capa de apertura', 'espalda'), audifonos('Audífonos blancos', 'orejas'), mochila('Mochila negra', 'espalda'),
  cachucha('Cachucha', 'cabeza'), guantes('Guantes', 'manos'), hoodie('Hoodie', 'torso'), camiseta('Camiseta', 'torso');

  const Prenda(this.nombre, this.lugar);
  final String nombre, lugar; // dos del mismo lugar no se llevan a la vez

  static Prenda deEje(Eje e) => switch (e) {
        Eje.tactica => gafas, Eje.finales => cadena, Eje.medio => tenis, Eje.apertura => capa,
        Eje.blancas => audifonos, Eje.negras => mochila,
      };
  static const deCursos = [cachucha, guantes, hoodie, camiseta];
}

class Premio {
  const Premio(this.id, this.prenda, this.titulo, this.nivel, this.avance, this.falta, {this.puesta = false, this.color = 0});
  final String id, titulo, falta; // [falta]: qué hacer para el siguiente nivel
  final Prenda prenda;
  final int nivel; // 0 a 3
  final double avance; // hacia el siguiente nivel, de 0 a 1
  final bool puesta;
  final int color; // índice en la paleta de los cursos
}

const nivelesPremio = 3;

/// Lo que pide cada nivel de un curso: (líneas, caja del repaso). Caja 2 = recordada dos veces; 4 = dominada.
const _cursoPide = [(10, 2), (30, 4), (80, 4)];
const _crecer = [50, 120, 200], _llegar = [1600, 1900, 2200];

/// Nivel de una arista: por crecer desde donde empezó o por ser bueno en ella. Devuelve también lo que falta.
(int, double, String) nivelDeArista(Arista a, int? inicio) {
  final e = a.elo;
  if (e == null || !a.firme || inicio == null) return (0, 0, a.elo == null ? a.detalle : 'Todavía faltan datos para confiar en este número.');
  var n = 0;
  while (n < nivelesPremio && (e >= inicio + _crecer[n] || e >= _llegar[n])) {
    n++;
  }
  if (n == nivelesPremio) return (n, 1, 'Completa');
  final meta = math.min(inicio + _crecer[n], _llegar[n]), desde = n == 0 ? meta - 100 : math.min(inicio + _crecer[n - 1], meta - 1);
  return (n, ((e - desde) / (meta - desde)).clamp(0.0, 1.0), 'Llega a $meta. Vas en $e.');
}

(int, double, String) nivelDeCurso(int total, int recordadas, int dominadas) {
  if (total == 0) return (0, 0, 'Calcula el libro de este curso para tener lecciones.');
  var n = 0;
  for (final (pide, caja) in _cursoPide) {
    final meta = math.min(pide, total), van = caja == 2 ? recordadas : dominadas;
    if (van < meta) {
      return (n, van / meta, caja == 2 ? 'Recuerda $meta líneas dos veces. Van $van.' : 'Domina $meta líneas en el repaso. Van $van.');
    }
    n++;
  }
  return (n, 1, 'Completa');
}

const etapas = [(0, 'Potrillo'), (3, 'Aprendiz'), (8, 'Caballero'), (15, 'Maestro del ataque'), (24, 'Leyenda')];

class Perfil {
  const Perfil(this.nombre, this.general, this.ritmo, this.aristas, this.inicio, this.premios, {this.local = false, this.faltanPartidas = false});
  final String nombre, ritmo;
  final int? general;
  final List<Arista> aristas;
  final Map<Eje, int> inicio;
  final List<Premio> premios;
  final bool local, faltanPartidas;

  int get puntos => premios.fold(0, (s, p) => s + p.nivel);
  String get etapa => etapas.lastWhere((e) => puntos >= e.$1).$2;
  int get numeroEtapa => etapas.lastIndexWhere((e) => puntos >= e.$1);
  (int, String)? get siguienteEtapa => etapas.where((e) => e.$1 > puntos).map((e) => (e.$1 - puntos, e.$2)).firstOrNull;

  /// El premio que está más cerca.
  Premio? get cerca {
    final r = premios.where((p) => p.nivel < nivelesPremio && p.avance > 0).toList()..sort((a, b) => b.avance.compareTo(a.avance));
    return r.firstOrNull;
  }
}

Future<void> prepararPerfil(DatabaseExecutor d) async {
  await d.execute('CREATE TABLE IF NOT EXISTS played_games ('
      "id TEXT PRIMARY KEY, played_utc TEXT NOT NULL, speed TEXT NOT NULL, side TEXT NOT NULL CHECK (side IN ('w','b')), "
      'opening TEXT NOT NULL, name TEXT NOT NULL, my_elo INTEGER NOT NULL, rival_elo INTEGER NOT NULL, points REAL NOT NULL)');
  await d.execute('CREATE TABLE IF NOT EXISTS skill_start (axis TEXT PRIMARY KEY, elo INTEGER NOT NULL, day INTEGER NOT NULL)');
  await d.execute('CREATE TABLE IF NOT EXISTS rewards (id TEXT PRIMARY KEY, level INTEGER NOT NULL, day INTEGER NOT NULL, worn INTEGER NOT NULL)');
  // Partidas jugadas dentro de la app, para quien no tiene Lichess.
  await d.execute('CREATE TABLE IF NOT EXISTS local_games ('
      'id TEXT PRIMARY KEY, played_ms INTEGER NOT NULL, side TEXT NOT NULL, rival TEXT NOT NULL, moves TEXT NOT NULL, winner TEXT, status TEXT NOT NULL)');
}

extension Perfiles on Base {
  /// ¿Entrena alguien sin cuenta de Lichess conectada?
  Future<bool> sinLichess() async => await meta('sin_lichess') == '1';

  static Future<void> anotarPartidas(DatabaseExecutor t, Iterable<PartidaLichess> ps, String yo) async {
    for (final g in ps) {
      if (g.ritmo.isEmpty || g.eloBlancas == null || g.eloNegras == null) continue;
      final w = g.esBlancas(yo);
      final (slug, nombre, _) = familia(g.apertura);
      await t.insert('played_games', {
        'id': g.id, 'played_utc': utcDe(g.fecha), 'speed': g.ritmo, 'side': w ? 'w' : 'b', 'opening': slug, 'name': nombre,
        'my_elo': w ? g.eloBlancas : g.eloNegras, 'rival_elo': w ? g.eloNegras : g.eloBlancas, 'points': g.puntos(yo),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  /// Las partidas recientes de quien trae el paquete ya vienen adentro.
  Future<void> sembrarPartidas([String? texto]) async {
    if (await meta('ajeno') == '1' || (await db.query('played_games', limit: 1)).isNotEmpty) return;
    final t = texto ?? await rootBundle.loadString('assets/partidas.txt');
    final b = db.batch();
    for (final l in t.split('\n')) {
      final c = l.split('\t');
      if (c.length != 9) continue;
      b.insert('played_games', {
        'id': c[0], 'played_utc': c[1], 'speed': c[2], 'side': c[3], 'opening': c[4], 'name': c[5],
        'my_elo': int.parse(c[6]), 'rival_elo': int.parse(c[7]), 'points': double.parse(c[8]),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await b.commit(noResult: true);
  }

  Future<Perfil> perfil() async {
    final local = await sinLichess();
    final js = <Jugada>[
      for (final f in await db.query('played_games', orderBy: 'played_utc DESC', limit: 2000))
        (blancas: f['side'] == 'w', ritmo: f['speed'] as String, apertura: f['opening'] as String, nombre: f['name'] as String,
         mia: f['my_elo'] as int, rival: f['rival_elo'] as int, puntos: (f['points'] as num).toDouble())
    ];
    // El ritmo que más juegas últimamente: mezclar bullet y blitz mezclaría dos escalas.
    final cuenta = <String, int>{};
    for (final j in js.take(200)) {
      cuenta[j.ritmo] = (cuenta[j.ritmo] ?? 0) + 1;
    }
    final ritmo = cuenta.isEmpty ? 'blitz' : cuenta.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    final mias = js.where((j) => j.ritmo == ritmo).toList();
    final estudiadas = (await diagnostico()).partidas;
    int? general = mias.isEmpty ? null : mias.first.mia;
    if (general == null && local) {
      // Sin cuenta, el nivel sale de cómo juega aquí, partiendo de lo que dijo al entrar.
      general = int.tryParse(await meta('nivel_dicho') ?? '') ?? 1100;
      for (final f in _curva.keys) {
        final (c, n) = _juntas(estudiadas, f);
        if (c != null && n > 0) general = eloPorLoQueCede(f, c, n, general!, previo: 300).$1;
      }
    }

    Arista porFase(Eje e, Fase f, {bool? blancas}) {
      // Bullet no: ahí ceder más o menos por jugada no dice de qué nivel eres.
      final (c, n) = _juntas([for (final g in estudiadas) if (g.ritmo != 'bullet' && (blancas == null || g.blancas == blancas)) g], f);
      if (c == null || n < 5 || general == null) {
        return Arista.vacia(e, local ? 'Juega y estudia al menos 5 partidas. Van $n.' : 'Estudia al menos 5 partidas de blitz en «Mis errores». Van $n.');
      }
      final (elo, m) = eloPorLoQueCede(f, c, n, general);
      return Arista(e, elo, m, '$n partidas estudiadas', firme: n >= 20);
    }

    Arista porColor(Eje e, bool blancas) {
      if (local) {
        final gs = estudiadas.where((g) => g.blancas == blancas).toList();
        if (gs.length < 5) return Arista.vacia(e, 'Juega y estudia 5 partidas con ${blancas ? 'blancas' : 'negras'}. Van ${gs.length}.');
        final a = porFase(e, Fase.medio, blancas: blancas);
        return a.elo == null ? a : Arista(e, a.elo, a.margen, '${gs.length} partidas en la app', firme: gs.length >= 20);
      }
      final n = <String, int>{};
      final del = mias.where((j) => j.blancas == blancas && j.apertura != 'otras').toList();
      for (final j in del) {
        n[j.apertura] = (n[j.apertura] ?? 0) + 1;
      }
      if (n.isEmpty) return Arista.vacia(e, 'Faltan partidas clasificatorias con ${blancas ? 'blancas' : 'negras'}.');
      final m = n.entries.reduce((a, b) => b.value > a.value ? b : a);
      final gs = del.where((j) => j.apertura == m.key).take(100).toList();
      if (gs.length < Rendimiento.minimo) return Arista.vacia(e, '${gs.first.nombre}: van ${gs.length} de ${Rendimiento.minimo} partidas.');
      final (elo, margen) = Rendimiento.elo([for (final j in gs) (j.puntos, j.rival)]);
      return Arista(e, elo, margen, '${gs.first.nombre} · últimas ${gs.length}', firme: gs.length >= 50);
    }

    final niv = await niveles();
    Arista porEjercicios(Eje e, Grupo g) {
      final ns = [for (final x in niv.entries) if (x.key.grupo == g) x.value];
      if (ns.isEmpty) return Arista.vacia(e, 'Haz el examen de táctica y finales: son 12 ejercicios.');
      final n = ns.fold(0, (s, x) => s + x.n);
      return Arista(e, (ns.fold(0, (s, x) => s + x.rating) / ns.length).round(), 0,
          n == 0 ? 'Punto de partida del examen' : '$n ejercicios', firme: n >= 20);
    }

    final aristas = [
      porEjercicios(Eje.tactica, Grupo.tactica), porFase(Eje.apertura, Fase.apertura), porColor(Eje.blancas, true),
      porFase(Eje.medio, Fase.medio), porColor(Eje.negras, false),
      porEjercicios(Eje.finales, Grupo.finales),
    ];
    final inicio = {
      for (final f in await db.query('skill_start')) Eje.values.byName(f['axis'] as String): f['elo'] as int,
    };
    final ganados = {for (final f in await db.query('rewards')) f['id'] as String: (f['level'] as int, f['worn'] == 1)};
    Premio premio(String id, Prenda p, String titulo, (int, double, String) x, int color) {
      final (ya, puesta) = ganados[id] ?? (0, false);
      // Lo ganado no se quita aunque después baje el número.
      return Premio(id, p, titulo, math.max(ya, x.$1), x.$1 < ya ? 0 : x.$2, x.$3, puesta: puesta, color: color);
    }

    final cs = await cursos();
    return Perfil(await meta('lichess_user') ?? '', general, ritmo, aristas, inicio, [
      for (final (i, c) in cs.take(Prenda.deCursos.length).indexed)
        premio('curso:${c.slug}', Prenda.deCursos[_prendaDe(cs, i)], c.nombre, nivelDeCurso1(await _avance(c)), _colorDe(c.slug, i)),
      for (final a in aristas) premio('eje:${a.eje.name}', Prenda.deEje(a.eje), a.eje.nombre, nivelDeArista(a, inicio[a.eje]), 0),
    ], local: local, faltanPartidas: !local && js.isEmpty);
  }

  /// Cada curso maestro tiene su prenda; los demás toman las que queden libres.
  static int _prendaDe(List<Curso> cs, int i) {
    int fija(Curso c) => ramas.indexWhere((r) => r.slug == c.slug);
    if (fija(cs[i]) >= 0) return fija(cs[i]);
    final visibles = cs.take(4).toList();
    final libres = [for (var k = 0; k < 4; k++) if (!visibles.any((c) => fija(c) == k)) k];
    return libres[visibles.take(i).where((c) => fija(c) < 0).length];
  }

  static int _colorDe(String slug, int i) {
    final k = ramas.indexWhere((r) => r.slug == slug);
    return k >= 0 ? k : 4 + i % 4;
  }

  static (int, double, String) nivelDeCurso1((int, int, int) x) => nivelDeCurso(x.$1, x.$2, x.$3);

  Future<(int, int, int)> _avance(Curso c) async {
    final f = (await db.rawQuery('SELECT COUNT(*) t, COALESCE(SUM(s.box>=2),0) r, COALESCE(SUM(s.box>=4),0) d FROM lessons l '
        'JOIN positions p ON p.id=l.position_id LEFT JOIN srs_progress s ON s.lesson_id=l.id '
        'WHERE l.active=1 AND ${Base.delBando} AND NOT ${Base.fueraDeCurso} AND l.opening_id=?', [c.slug])).single;
    return (f['t'] as int, f['r'] as int, f['d'] as int);
  }

  /// Fija el punto de partida de lo que ya se puede medir, entrega lo ganado y devuelve lo nuevo.
  Future<List<Premio>> repartirPremios() async {
    await sembrarPartidas();
    var x = await perfil();
    final faltan = x.aristas.where((a) => a.firme && a.elo != null && !x.inicio.containsKey(a.eje)).toList();
    for (final a in faltan) {
      await db.insert('skill_start', {'axis': a.eje.name, 'elo': a.elo, 'day': hoy}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    if (faltan.isNotEmpty) x = await perfil();
    final antes = {for (final f in await db.query('rewards')) f['id'] as String: f['level'] as int};
    final nuevos = x.premios.where((p) => p.nivel > (antes[p.id] ?? 0)).toList();
    for (final p in nuevos) {
      await db.insert('rewards', {'id': p.id, 'level': p.nivel, 'day': hoy, 'worn': 0}, conflictAlgorithm: ConflictAlgorithm.replace);
      await vestir(p, x.premios, true);
    }
    return nuevos;
  }

  /// Se pone o se quita. Lo que ocupa el mismo lugar se guarda.
  Future<void> vestir(Premio p, List<Premio> todos, bool si) async {
    if (si) {
      for (final o in todos.where((o) => o.id != p.id && o.prenda.lugar == p.prenda.lugar)) {
        await db.update('rewards', {'worn': 0}, where: 'id=?', whereArgs: [o.id]);
      }
    }
    await db.update('rewards', {'worn': si ? 1 : 0}, where: 'id=?', whereArgs: [p.id]);
  }

  Future<PartidaLichess> guardarLocal(List<String> sans, Side lado, String rival, {required String? ganador, required String estado}) async {
    final ahora = DateTime.now(), id = 'app-${ahora.millisecondsSinceEpoch}';
    await db.insert('local_games', {
      'id': id, 'played_ms': ahora.millisecondsSinceEpoch, 'side': lado == Side.white ? 'w' : 'b', 'rival': rival,
      'moves': sans.join(' '), 'winner': ganador, 'status': estado,
    });
    return (await partidasLocales(1)).single;
  }

  Future<List<PartidaLichess>> partidasLocales(int max) async {
    final yo = await meta('lichess_user') ?? 'Jugador';
    return [
      for (final f in await db.query('local_games', orderBy: 'played_ms DESC', limit: max))
        () {
          final w = f['side'] == 'w', r = f['rival'] as String, js = partir(f['moves'] as String);
          return PartidaLichess(f['id'] as String, w ? yo : r, w ? r : yo, js, '', f['winner'] as String?,
              DateTime.fromMillisecondsSinceEpoch(f['played_ms'] as int, isUtc: true),
              corta: js.length < 20 && f['status'] != 'mate', ritmo: 'local', estado: f['status'] as String);
        }()
    ];
  }
}

/// Lo que se cede por jugada en una fase, y en cuántas partidas se vio. Cada partida pesa por sus jugadas.
(double?, int) _juntas(List<Estudiada> gs, Fase f) {
  var s = 0.0, n = 0, g = 0;
  for (final x in gs) {
    final js = x.jugadas.where((j) => j.$1 == f).toList();
    if (js.length < 3) continue;
    g++;
    n += js.length;
    s += js.fold(0.0, (a, j) => a + j.$2);
  }
  return (n == 0 ? null : s / n, g);
}

String utcDe(DateTime d) {
  final f = d.toUtc().toIso8601String();
  return '${f.substring(0, 10).replaceAll('-', '.')} ${f.substring(11, 19)}';
}
