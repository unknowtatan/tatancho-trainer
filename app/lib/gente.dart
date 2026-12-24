import 'package:flutter/services.dart';

/// Una jugada en una posición: cuántas partidas la jugaron y cuántos puntos sacaron las blancas.
typedef Costumbre = ({String uci, int n, double puntos});

/// Lo que juega la gente en el Halloween: conteos de una muestra de 45.000 partidas públicas de Lichess, con
/// negras de 1600 a 2500. Completa tus partidas donde te faltan ejemplos.
class Gente {
  Gente(this._m);

  factory Gente.leer(String texto) {
    final m = <String, List<Costumbre>>{};
    for (final f in texto.split('\n')) {
      final i = f.indexOf('|');
      if (i < 0) continue;
      m[f.substring(0, i)] = [
        for (final x in f.substring(i + 1).trim().split(' '))
          if (x.split(':') case [final u, final n, final p]) (uci: u, n: int.parse(n), puntos: double.parse(p)),
      ];
    }
    return Gente(m);
  }

  static Future<Gente>? _una;
  /// Se lee una sola vez. Si falta, todo sigue funcionando con tus partidas y Stockfish.
  static Future<Gente> obtener() => _una ??= rootBundle.loadString('assets/gente.txt').then(Gente.leer).onError((_, _) => Gente(const {}));

  final Map<String, List<Costumbre>> _m;
  int get posiciones => _m.length;

  /// De la más jugada a la menos.
  List<Costumbre> en(String epd) => _m[epd] ?? const [];

  /// Respuestas con peso propio: al menos el 5 % de las partidas de esa posición.
  List<Costumbre> usuales(String epd) {
    final v = en(epd), total = v.fold(0, (s, x) => s + x.n);
    return [for (final x in v) if (x.n * 20 >= total) x];
  }
}
