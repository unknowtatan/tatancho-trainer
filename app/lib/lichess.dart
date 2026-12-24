import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ErrorLichess implements Exception {
  ErrorLichess(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

/// Una partida ya reducida a lo que la app necesita.
class PartidaLichess {
  PartidaLichess(this.id, this.blancas, this.negras, this.sans, this.apertura, this.ganador, this.fecha,
      {this.corta = false, this.ritmo = '', this.eloBlancas, this.eloNegras,
      this.estado = '', this.relojes = const [], this.inicial});
  final String estado; // cómo terminó: mate, resign, outoftime…
  final List<int> relojes; // centésimas que le quedan a quien mueve, tras cada jugada
  final int? inicial; // segundos al empezar
  final bool corta; // menos de 10 jugadas sin mate: solo cuenta para el Elo de rendimiento
  final String ritmo; // vacío si no fue clasificatoria
  final int? eloBlancas, eloNegras;
  final String id, blancas, negras, apertura;
  final List<String> sans;
  final String? ganador; // 'white', 'black' o null si fue tablas
  final DateTime fecha;

  bool esBlancas(String u) => blancas.toLowerCase() == u.toLowerCase();
  double puntos(String u) => ganador == null ? 0.5 : ((ganador == 'white') == esBlancas(u) ? 1 : 0);

  static PartidaLichess? deJson(Map<String, dynamic> j, {bool completa = false}) {
    if (j['variant'] != 'standard' || j['initialFen'] != null) return null;
    const fuera = {'created', 'started', 'aborted', 'noStart', 'cheat', 'unknownFinish'};
    if (fuera.contains(j['status'])) return null;
    final sans = ((j['moves'] ?? '') as String).split(' ').where((s) => s.isNotEmpty).toList();
    // Igual que el pipeline: menos de 10 jugadas solo cuentan si hubo mate.
    final corta = sans.length < 20 && j['status'] != 'mate';
    if (sans.isEmpty) return null;
    int? elo(String c) => ((j['players'] as Map?)?[c] as Map?)?['rating'] as int?;
    String nombre(String c) =>
        ((j['players'] as Map?)?[c] as Map?)?['user']?['name'] as String? ?? 'Anónimo';
    return PartidaLichess(j['id'] as String, nombre('white'), nombre('black'), completa ? sans : sans.take(30).toList(),
        (j['opening'] as Map?)?['name'] as String? ?? '', j['winner'] as String?,
        DateTime.fromMillisecondsSinceEpoch(j['createdAt'] as int, isUtc: true),
        corta: corta, ritmo: j['rated'] == true ? j['speed'] as String? ?? '' : '',
        eloBlancas: elo('white'), eloNegras: elo('black'), estado: j['status'] as String? ?? '',
        relojes: [for (final c in j['clocks'] as List? ?? const []) (c as num).toInt()],
        inicial: ((j['clock'] as Map?)?['initial'] as num?)?.toInt());
  }
}

/// API pública de Lichess, sin cuenta ni token. Solo se usa cuando la persona lo pide.
class Lichess {
  static final _nombre = RegExp(r'^[A-Za-z0-9_-]{2,30}$');

  /// Acepta "usuario" o un enlace de perfil completo.
  static String usuarioDe(String texto) {
    final t = texto.trim();
    final m = RegExp(r'lichess\.org/@/([A-Za-z0-9_-]+)').firstMatch(t);
    final u = m?[1] ?? t.replaceFirst('@', '');
    if (!_nombre.hasMatch(u)) throw ErrorLichess('Escribe un usuario de Lichess o pega su enlace.');
    return u;
  }

  Future<T> _pedir<T>(String camino, Map<String, String> q, String acepta,
      Future<T> Function(HttpClientResponse) leer) async {
    final c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'TatanchoTrainer';
    try {
      final r = await c.getUrl(Uri.https('lichess.org', camino, q.isEmpty ? null : q));
      r.headers.set('Accept', acepta);
      final s = await r.close();
      if (s.statusCode == 429) throw ErrorLichess('Lichess pidió esperar un minuto. Intenta de nuevo luego.');
      if (s.statusCode == 404) throw ErrorLichess(camino.startsWith('/game/') ? 'Lichess no encontró esa partida.' : 'Lichess no entrega datos de esa cuenta: no existe o está cerrada.');
      if (s.statusCode != 200) throw ErrorLichess('Lichess respondió con el error ${s.statusCode}.');
      return await leer(s);
    } on SocketException {
      throw ErrorLichess('Sin conexión con Lichess. Revisa internet y el permiso de red de la app.');
    } on TimeoutException {
      throw ErrorLichess('Lichess dejó de responder. Intenta de nuevo.');
    } on HandshakeException {
      throw ErrorLichess('No se pudo establecer una conexión segura con Lichess.');
    } finally {
      c.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _json(String camino) => _pedir(
      camino, const {}, 'application/json',
      (r) async => jsonDecode(await r.transform(utf8.decoder).join().timeout(const Duration(seconds: 20)))
          as Map<String, dynamic>);

  Future<Map<String, dynamic>> usuario(String u) => _json('/api/user/$u');

  Future<(double, double)?> historial(String yo, String otro) async {
    final u = (await _json('/api/crosstable/$yo/$otro'))['users'] as Map<String, dynamic>;
    final a = u[yo.toLowerCase()], b = u[otro.toLowerCase()];
    return a == null || b == null ? null : ((a as num).toDouble(), (b as num).toDouble());
  }

  /// Una partida entera, con todas sus jugadas.
  Future<PartidaLichess> partida(String id) async {
    final Map<String, dynamic> j;
    try {
      j = await _json('/game/export/$id');
    } on FormatException {
      throw ErrorLichess('Lichess no entregó esa partida.');
    }
    return PartidaLichess.deJson(j, completa: true) ??
        (throw ErrorLichess('Esa partida no es de ajedrez estándar o no se jugó.'));
  }

  Future<List<PartidaLichess>> partidas(String u,
          {int max = 400, DateTime? desde, bool cortas = false, bool completas = false, String? contra,
          void Function(int)? avance}) =>
      _pedir('/api/games/user/$u', {
        'max': '$max',
        'perfType': 'bullet,blitz,rapid,classical',
        'opening': 'true',
        if (completas) 'clocks': 'true',
        'vs': ?contra,
        if (desde != null) 'since': '${desde.millisecondsSinceEpoch + 1000}',
      }, 'application/x-ndjson', (r) async {
        final out = <PartidaLichess>[];
        try {
          await for (final l in r
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .timeout(const Duration(seconds: 30))) {
            if (l.trim().isEmpty) continue;
            final p = PartidaLichess.deJson(jsonDecode(l) as Map<String, dynamic>, completa: completas);
            if (p == null || (p.corta && !cortas)) continue;
            out.add(p);
            if (out.length % 20 == 0) avance?.call(out.length);
          }
        } on Exception {
          // Llegan de la más nueva a la más vieja: si la red se corta en una descarga larga, lo que
          // ya bajó sirve. Con `desde` no: faltarían partidas y no se volverían a pedir.
          if (desde != null || out.length < 200) rethrow;
        }
        return out;
      });
}
