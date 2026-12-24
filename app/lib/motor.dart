import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

const canalNativo = MethodChannel('tatancho/nativo');

class Linea {
  final String uci, pv;
  final int cp, profundidad;
  const Linea(this.uci, this.cp, this.pv, this.profundidad);
}

/// Stockfish como proceso aparte, por UCI. Las peticiones hacen fila: el motor atiende una a la vez.
class Motor {
  Motor._(this._ruta);
  static Motor? _unico;

  /// En el celular la ruta la da Android; en las pruebas de escritorio se pasa a mano.
  static Future<Motor> obtener({String? ruta}) async =>
      _unico ??= Motor._(ruta ?? (await canalNativo.invokeMethod<String>('rutaMotor'))!);

  final String _ruta;
  Process? _proceso;
  StreamSubscription<String>? _lectura;
  void Function(String)? _oyente;
  void Function(Object)? _alFallar;
  Future<void> _fila = Future.value();
  String nombre = 'Stockfish';

  Future<T> _enFila<T>(Future<T> Function() f) {
    final r = _fila.then((_) => f());
    _fila = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  void _enviar(String s) => _proceso!.stdin.writeln(s);

  /// Envía órdenes y junta la salida hasta la línea que cumple [fin].
  Future<List<String>> _hasta(List<String> ordenes, bool Function(String) fin,
      {Duration limite = const Duration(seconds: 40), void Function(String)? cada}) async {
    final c = Completer<List<String>>();
    final lineas = <String>[];
    _oyente = (l) {
      lineas.add(l);
      cada?.call(l);
      if (fin(l) && !c.isCompleted) c.complete(lineas);
    };
    _alFallar = (e) {
      if (!c.isCompleted) c.completeError(e);
    };
    ordenes.forEach(_enviar);
    try {
      return await c.future.timeout(limite);
    } catch (_) {
      cerrar(); // un motor que no responde se reinicia en la próxima petición
      rethrow;
    } finally {
      _oyente = null;
      _alFallar = null;
    }
  }

  Future<void> _asegurar() async {
    if (_proceso != null) return;
    final p = _proceso = await Process.start(_ruta, const []);
    _lectura = p.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) => _oyente?.call(l));
    p.stderr.drain<void>();
    p.stdin.done.ignore();
    p.exitCode.then((c) {
      if (_proceso == p) {
        _proceso = null;
        _alFallar?.call(StateError('Stockfish se cerró con código $c'));
      }
    });
    final id = await _hasta(['uci'], (l) => l == 'uciok');
    nombre = id
        .firstWhere((l) => l.startsWith('id name '), orElse: () => 'id name Stockfish')
        .substring(8);
    final hilos = (Platform.numberOfProcessors ~/ 2).clamp(1, 4);
    await _hasta(
        ['setoption name Threads value $hilos', 'setoption name Hash value 64', 'isready'],
        (l) => l == 'readyok');
  }

  static final _info = RegExp(r'depth (\d+) .*?multipv (\d+) score (cp|mate) (-?\d+) .*? pv (.+)$');

  Future<List<Linea>> analizar(String fen,
          {int multipv = 3, int ms = 700, List<String> solo = const [], void Function(List<Linea>)? alAvanzar}) =>
      _enFila(() async {
        await _asegurar();
        _cortada = false;
        final porRango = <int, Linea>{};
        List<Linea> orden() => porRango.values.toList()..sort((a, b) => b.cp.compareTo(a.cp));
        final aviso = Stopwatch()..start();
        await _hasta([
          'setoption name UCI_LimitStrength value false',
          'setoption name MultiPV value ${solo.isEmpty ? multipv : solo.length}',
          'position fen $fen',
          'go movetime $ms${solo.isEmpty ? '' : ' searchmoves ${solo.join(' ')}'}',
        ], (l) => l.startsWith('bestmove'), limite: Duration(milliseconds: ms + 40000), cada: (l) {
          if (!l.startsWith('info ') || l.contains('bound ')) return;
          final m = _info.firstMatch(l);
          if (m == null) return;
          final v = int.parse(m[4]!);
          final cp = m[3] == 'cp' ? v : (v > 0 ? 10000 - v : -10000 - v);
          final pv = m[5]!.trim();
          porRango[int.parse(m[2]!)] =
              Linea(pv.split(' ').first, cp, pv.split(' ').take(8).join(' '), int.parse(m[1]!));
          // Para verlo pensar basta con unas pocas novedades por segundo.
          if (alAvanzar != null && aviso.elapsedMilliseconds >= 250) {
            aviso.reset();
            alAvanzar(orden());
          }
        });
        if (_cortada) throw const BusquedaCortada();
        return orden();
      });

  /// Analiza y garantiza que [jugada] aparezca, aunque no esté entre las mejores.
  Future<List<Linea>> analizarCon(String fen, String jugada, {int ms = 700}) async {
    final ls = await analizar(fen, ms: ms);
    if (ls.any((l) => l.uci == jugada)) return ls;
    return [...ls, ...await analizar(fen, ms: ms, solo: [jugada])]
      ..sort((a, b) => b.cp.compareTo(a.cp));
  }

  /// Jugada con la fuerza limitada. Stockfish admite de 1320 a 3190.
  Future<String> jugadaConElo(String fen, int elo, {int ms = 500}) => _enFila(() async {
        await _asegurar();
        final s = await _hasta([
          'setoption name MultiPV value 1',
          'setoption name UCI_LimitStrength value true',
          'setoption name UCI_Elo value ${elo.clamp(1320, 3190)}',
          'position fen $fen',
          'go movetime $ms',
        ], (l) => l.startsWith('bestmove'));
        return s.last.split(' ')[1];
      });

  bool _cortada = false;

  /// Corta la búsqueda en curso, que termina con [BusquedaCortada]: un cálculo a medias no se usa ni se guarda.
  void detener() {
    if (_oyente == null) return;
    _cortada = true;
    _enviar('stop');
  }

  void cerrar() {
    final p = _proceso;
    _proceso = null;
    _lectura?.cancel();
    p?.kill();
  }
}

class BusquedaCortada implements Exception {
  const BusquedaCortada();
  @override
  String toString() => 'La búsqueda se detuvo.';
}
