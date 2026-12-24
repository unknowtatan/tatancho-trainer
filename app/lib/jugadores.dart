import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as ruta;

/// Quién usa la app en este celular. Cada persona tiene su propia base: nada de una llega a la otra.
class Jugadores {
  Jugadores._(this.dir, this._nombres, this.activo, this.cerrada);
  static const primero = 'tatancho.db'; // la base de siempre, de antes de que hubiera varios

  final String dir;
  final Map<String, String> _nombres; // archivo → usuario de Lichess
  String activo;
  bool cerrada; // cerró sesión: al abrir se pregunta quién entrena

  File get _lista => File(ruta.join(dir, 'jugadores.json'));
  String rutaDe(String archivo) => ruta.join(dir, archivo);

  static bool _valido(Object? a) => a is String && (a == primero || RegExp(r'^jugador-\d+\.db$').hasMatch(a));

  /// Lee la lista. Si falta o se dañó, la rehace con las bases que hay: nadie pierde su progreso por eso.
  static Future<Jugadores> leer(String dir) async {
    var nombres = <String, String>{}, activo = primero, cerrada = false;
    try {
      final j = jsonDecode(await File(ruta.join(dir, 'jugadores.json')).readAsString()) as Map<String, Object?>;
      nombres = {
        for (final MapEntry(:key, :value) in (j['nombres']! as Map<String, Object?>).entries)
          if (_valido(key) && value is String && await File(ruta.join(dir, key)).exists()) key: value,
      };
      if (_valido(j['activo'])) activo = j['activo']! as String;
      cerrada = j['cerrada'] == true;
    } catch (_) {
      // Primera vez con esta versión, o archivo ilegible: se sigue con lo que haya en disco.
    }
    final d = Directory(dir);
    if (await d.exists()) {
      await for (final f in d.list()) {
        final a = ruta.basename(f.path);
        if (f is File && a != primero && _valido(a)) nombres.putIfAbsent(a, () => 'Jugador guardado');
      }
    }
    if (activo != primero && !await File(ruta.join(dir, activo)).exists()) activo = nombres.keys.firstOrNull ?? primero;
    return Jugadores._(dir, nombres, activo, cerrada);
  }

  Future<void> _guardar() async {
    await Directory(dir).create(recursive: true);
    final t = File('${_lista.path}.nueva');
    await t.writeAsString(jsonEncode({'activo': activo, 'cerrada': cerrada, 'nombres': _nombres}), flush: true);
    await t.rename(_lista.path);
  }

  /// (archivo, usuario), con el que está activo de primero.
  List<(String, String)> get guardados => [
        for (final e in _nombres.entries) if (e.key == activo) (e.key, e.value),
        for (final e in _nombres.entries) if (e.key != activo) (e.key, e.value),
      ];

  String? archivoDe(String usuario) =>
      _nombres.entries.where((e) => e.value.toLowerCase() == usuario.toLowerCase()).firstOrNull?.key;

  /// La persona activa ya se presentó con [usuario].
  Future<void> anotar(String usuario) async {
    if (_nombres[activo] == usuario) return;
    _nombres[activo] = usuario;
    await _guardar();
  }

  Future<void> abrir(String archivo) async {
    activo = archivo;
    cerrada = false;
    await _guardar();
  }

  Future<void> cerrar() async {
    cerrada = true;
    await _guardar();
  }

  /// Un nombre libre para alguien nuevo. No crea nada hasta que se abre.
  Future<String> libre() async {
    if (_nombres.isEmpty && !await File(rutaDe(primero)).exists()) return primero;
    var n = 2;
    while (_nombres.containsKey('jugador-$n.db') || await File(rutaDe('jugador-$n.db')).exists()) {
      n++;
    }
    return 'jugador-$n.db';
  }

  /// Borra para siempre a alguien que no está activo.
  Future<void> borrar(String archivo) async {
    if (archivo == activo || !_valido(archivo)) throw ArgumentError('No se puede borrar $archivo');
    for (final x in ['', '-wal', '-shm', '-journal']) {
      final f = File('${rutaDe(archivo)}$x');
      if (await f.exists()) await f.delete();
    }
    _nombres.remove(archivo);
    await _guardar();
  }
}
