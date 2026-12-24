import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import 'ajedrez.dart';
import 'base.dart';
import 'estilo.dart';
import 'lichess.dart';
import 'libro.dart';
import 'motor.dart';

/// Una partida lista para revisar. [lado] es el tuyo; null si la jugaron otras personas.
class Partida {
  const Partida(this.titulo, this.jugadas, {this.lado, this.resultado = ''});
  final String titulo, resultado;
  final List<String> jugadas;
  final Side? lado;

  static Partida deLichess(PartidaLichess g, String yo) {
    final mia = [g.blancas, g.negras].any((n) => n.toLowerCase() == yo.toLowerCase());
    return Partida('${g.blancas} – ${g.negras}', ucisDe(g.sans),
        lado: mia ? (g.esBlancas(yo) ? Side.white : Side.black) : null,
        resultado: switch (g.ganador) { 'white' => '1-0', 'black' => '0-1', _ => '½-½' });
  }

  static Partida dePgn(String pgn, String yo) {
    final g = PgnGame.parsePgn(pgn);
    final h = g.headers;
    if (h.containsKey('FEN') || !const {'standard', 'chess', 'from position'}.contains((h['Variant'] ?? 'Standard').toLowerCase())) {
      throw const FormatException('Solo puedo analizar partidas de ajedrez estándar desde la posición inicial.');
    }
    final sans = [for (final n in g.moves.mainline()) n.san];
    if (sans.isEmpty) throw const FormatException('No encontré jugadas en ese texto.');
    String nombre(String k, String si) => const {null, '', '?'}.contains(h[k]) ? si : h[k]!;
    final b = nombre('White', 'Blancas'), n = nombre('Black', 'Negras'), u = yo.toLowerCase();
    final r = h['Result'] ?? '*';
    return Partida('$b – $n', ucisDe(sans),
        lado: b.toLowerCase() == u ? Side.white : (n.toLowerCase() == u ? Side.black : null),
        resultado: r == '*' ? '' : r.replaceAll('1/2-1/2', '½-½'));
  }

  static List<String> ucisDe(List<String> sans) {
    Position p = Chess.initial;
    final out = <String>[];
    for (final s in sans) {
      final m = p.parseSan(s);
      if (m == null) {
        throw FormatException('No entiendo la jugada ${out.length ~/ 2 + 1}${out.length.isEven ? '.' : '...'}$s.');
      }
      out.add(uciDe(p, m));
      p = p.play(m);
    }
    return out;
  }

  static final _enlace = RegExp(r'lichess\.org/(?:game/(?:export/)?)?([A-Za-z0-9]{8})(?:[A-Za-z0-9]{4})?(?:/(white|black))?/?(?:[?#]\S*)?$');

  /// Identificador de la partida si el texto es un enlace de Lichess.
  static String? idDeEnlace(String t) {
    final id = _enlace.firstMatch(t.trim())?[1];
    return const {'analysis', 'training', 'practice', 'learning'}.contains(id) ? null : id;
  }
}

enum Clase {
  gambito('Tu gambito', '!?'),
  mejor('La mejor', '★'),
  buena('Buena', '✓'),
  imprecision('Imprecisión', '?!'),
  error('Error', '?'),
  grave('Error grave', '??');

  const Clase(this.nombre, this.signo);
  final String nombre, signo;
  bool get mala => index >= imprecision.index;
}

/// Una jugada ya explicada. Los centipeones de [cp] se miden desde las blancas.
class Revisada {
  const Revisada(this.indice, this.antes, this.uci, this.clase, this.cp, this.cede, this.mejor, this.lineaMejor,
      this.replica, this.texto, {this.critica = false, this.enLibro = false, this.linea = const []});
  final List<String> linea; // la jugada y cómo sigue según Stockfish
  final bool critica; // recibió la búsqueda larga
  final bool enLibro;
  final int indice, cp;
  final Position antes;
  final String uci, mejor;
  final Clase clase;
  final double cede; // puntos de % de victoria perdidos frente a la mejor
  final List<String> lineaMejor;
  final String? replica;
  final List<String> texto; // qué hace, por qué, qué era mejor, cómo queda
}

const _puntos = {Role.pawn: 1, Role.knight: 3, Role.bishop: 3, Role.rook: 5, Role.queen: 9, Role.king: 0};
const _nombres = {
  Role.pawn: 'el peón', Role.knight: 'el caballo', Role.bishop: 'el alfil', Role.rook: 'la torre',
  Role.queen: 'la dama', Role.king: 'el rey',
};

String _pieza(Board b, Square s) => '${_nombres[b.roleAt(s)]} de ${s.name}';

int _material(Board b, Side yo) {
  var n = 0;
  for (final s in b.occupied.squares) {
    final x = b.pieceAt(s)!;
    n += x.color == yo ? _puntos[x.role]! : -_puntos[x.role]!;
  }
  return n;
}

bool _captura(Position p, String uci) {
  final m = NormalMove.fromUci(uci);
  final d = p.board.pieceAt(m.to);
  return (d != null && d.color != p.turn) ||
      (p.board.roleAt(m.from) == Role.pawn && m.from.file != m.to.file);
}

/// Material que gana [yo] en la línea, medido en su último momento tranquilo: aquel cuya jugada
/// siguiente no captura. Null si la línea se corta en medio de los cambios.
int? saldo(Position p, List<String> linea, Side yo) {
  final base = _material(p.board, yo);
  int? r;
  for (final (i, u) in linea.indexed) {
    p = jugar(p, u);
    if (p.isGameOver || (i + 1 < linea.length && !_captura(p, linea[i + 1]) && !p.isCheck)) {
      r = _material(p.board, yo) - base;
    }
  }
  return r;
}

String _valor(int n) => switch (n) {
      1 => 'un peón', 2 => 'el equivalente a dos peones', 3 || 4 => 'el equivalente a una pieza menor',
      5 || 6 => 'el equivalente a una torre', 8 || 9 || 10 => 'el equivalente a una dama',
      _ => 'el equivalente a $n peones',
    };

/// Piezas de [de] que el bando contrario puede ganar, de la más valiosa a la menos.
Set<Square> _colgadas(Board b, Side de) => {
      for (final s in b.bySide(de).squares)
        if (b.roleAt(s) != Role.king && gananciaCaptura(b, s, de.opposite) > 0) s
    };

String _y(List<String> l) => l.length < 2 ? l.join() : '${l.sublist(0, l.length - 1).join(', ')} y ${l.last}';
String _frase(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

/// Objetivos que la jugada ataca a la vez con la pieza movida (doble ataque).
List<String> _doble(Position p, String uci) {
  final d = jugar(p, uci), a = NormalMove.fromUci(uci).to;
  final x = d.board.pieceAt(a);
  if (x == null) return const [];
  final blancos = attacks(x, a, d.board.occupied).intersect(d.board.bySide(d.turn)).squares.where((s) {
    final r = d.board.roleAt(s)!;
    return r == Role.king || (_puntos[r]! >= 3 && (_puntos[r]! > _puntos[x.role]! || gananciaCaptura(d.board, s, p.turn) >= 3));
  }).toList();
  // Si la pieza que ataca se puede ganar, no es un doble ataque de verdad.
  return blancos.length < 2 || gananciaCaptura(d.board, a, d.turn) > 0 ? const [] : [for (final s in blancos) _pieza(d.board, s)];
}

/// Qué hace la jugada, solo con hechos que se ven en el tablero.
String queHace(Position p, String uci) {
  final m = NormalMove.fromUci(uci), r = Rasgos.de(p, uci), d = jugar(p, uci), yo = p.turn;
  final partes = <String>[];
  if (r.enroque) {
    partes.add('enroca: pone el rey a salvo y activa la torre');
  } else if (r.captura) {
    partes.add(p.board.roleAt(m.to) == null ? 'captura un peón al paso' : 'captura ${_pieza(p.board, m.to)}');
  }
  if (m.promotion != null) partes.add('corona ${_nombres[m.promotion]!.replaceFirst('el ', 'un ').replaceFirst('la ', 'una ')}');
  if (r.mate) return '${san(p, uci)} ${_y([...partes, 'da jaque mate'])}.';
  if (r.jaque) partes.add('da jaque');
  final doble = _doble(p, uci);
  final antes = _colgadas(p.board, yo.opposite);
  final nuevas = _colgadas(d.board, yo.opposite).where((s) => !antes.contains(s)).toList()
    ..sort((a, b) => _puntos[d.board.roleAt(b)]! - _puntos[d.board.roleAt(a)]!);
  if (doble.isNotEmpty) {
    partes.add('ataca a la vez ${_y(doble.take(3).toList())}');
  } else if (nuevas.isNotEmpty) {
    partes.add('amenaza ${_y([for (final s in nuevas.take(2)) _pieza(d.board, s)])}');
  }
  final salvada = _colgadas(p.board, yo).contains(m.from) && gananciaCaptura(d.board, m.to, yo.opposite) == 0;
  if (salvada && !r.captura) partes.add('pone a salvo la pieza atacada');
  if (r.sacrificio >= 2) {
    // Solo las que se pueden capturar ya: con un jaque o una clavada de por medio no siempre se puede.
    final s = _colgadas(d.board, yo).where((s) => d.legalMoves.values.any((x) => x.has(s))).toList()
      ..sort((a, b) => gananciaCaptura(d.board, b, yo.opposite) - gananciaCaptura(d.board, a, yo.opposite));
    if (s.isNotEmpty) partes.add('deja sin protección suficiente ${_pieza(d.board, s.first)}');
  }
  if (partes.length < 2 && r.desarrollo) partes.add('desarrolla una pieza');
  if (partes.length < 2 && r.presion >= 2) partes.add('suma presión sobre el rey');
  if (partes.isEmpty) {
    final x = p.board.pieceAt(m.from)!;
    final columna = x.role == Role.rook && !p.board.pieces.any((e) => e.$2.role == Role.pawn && e.$1.file == m.to.file);
    final centro = x.role == Role.pawn &&
        attacks(x, m.to, d.board.occupied).squares.any((s) => const {'d4', 'e4', 'd5', 'e5'}.contains(s.name));
    partes.add(r.avance ? 'gana espacio'
        : centro ? 'disputa el centro'
        : columna ? 'pone la torre en una columna abierta'
        : x.role == Role.pawn ? 'avanza ${_pieza(p.board, m.from)}'
        : r.retirada ? 'retira ${_pieza(p.board, m.from)}' : 'lleva ${_nombres[x.role]} a ${m.to.name}');
  }
  return '${san(p, uci)} ${_y(partes.take(3).toList())}.';
}

String _bando(Side s) => s == Side.white ? 'las blancas' : 'las negras';

/// Cómo está la partida, en palabras. [cp] desde las blancas.
String situacion(int cp, Side? yo) {
  if (cp.abs() > 9000) {
    final gana = cp > 0 ? Side.white : Side.black, n = mateEn(cp);
    return yo == null ? '${_frase(_bando(gana))} tienen mate en $n.' : gana == yo ? 'Tienes mate en $n.' : 'Tu rival tiene mate en $n.';
  }
  final a = cp.abs(), e = ' (${textoEval(yo == Side.black ? -cp : cp)})';
  if (a < 50) return 'La posición está igualada$e.';
  final g = a < 120 ? 'ligera' : a < 300 ? 'clara' : 'decisiva', quien = cp > 0 ? Side.white : Side.black;
  return yo == null ? 'Ventaja $g de ${_bando(quien)}$e.' : quien == yo ? 'Tienes ventaja $g$e.' : 'Tu rival tiene ventaja $g$e.';
}

Clase _clase(double cede, bool mejor) => mejor
    ? Clase.mejor
    : cede < 5 ? Clase.buena : cede < 10 ? Clase.imprecision : cede < 15 ? Clase.error : Clase.grave;

/// Material que entrega la jugada en la línea del motor, si otra candidata no lo entregaba. Null si no
/// es un sacrificio demostrable: lo que se recupera es táctica, y lo ya perdido no se sacrifica.
int? _entrega(Position p, List<Linea> ls, String u, List<String> linea) {
  if (Rasgos.de(p, u).sacrificio < 2) return null;
  final n = saldo(p, linea, p.turn);
  if (n == null || n > -2) return null;
  final otras = [for (final l in ls) if (l.uci != u) saldo(p, l.pv.split(' '), p.turn)].nonNulls;
  return otras.any((x) => x >= n + 2) ? -n : null;
}

/// Recorre la partida y entrega cada jugada explicada en cuanto está lista. Todo sale de Stockfish
/// y del tablero; si algo no se puede demostrar en la línea del motor, no se afirma.
///
/// Con [msCritico] cada jugada cuesta [ms] y los momentos críticos se comparan otra vez con ese tiempo:
/// sospecha de error, mate que se escapa, sacrificio o una sola jugada buena. Tu gambito no: ya se conoce.
/// [desde] retoma una pasada interrumpida.
Stream<Revisada> revisar(Motor motor, List<String> jugadas, {Side? yo, Base? base, int ms = 300, int? msCritico, int desde = 0}) async* {
  /// Lo ya pensado con igual o más tiempo no se vuelve a calcular: así sirven el libro y las partidas anteriores.
  Future<Pensado> pensar(Position p) async {
    if (p.isGameOver) return const Pensado([], 0);
    final ya = await base?.pensado(epdDe(p));
    if (ya != null && ya.ms >= ms) return ya;
    final ls = await motor.analizar(p.fen, multipv: 2, ms: ms);
    if (msCritico != null) await base?.recordar(epdDe(p), ls, ms);
    return Pensado(ls, ms);
  }

  var p = jugarTodas(jugadas.take(desde));
  var x = await pensar(p);
  for (final (i, u) in jugadas.indexed.skip(desde)) {
    final d = jugar(p, u), mueve = p.turn;
    final y = await pensar(d), siguientes = y.lineas;
    var ls = x.lineas;
    final enLibro = await base?.enLibro(epdDe(p)) ?? false;
    var mejor = ls.first;
    var cp = siguientes.isEmpty ? (d.isCheckmate ? 10000 : 0) : -siguientes.first.cp;
    var linea = [u, if (siguientes.isNotEmpty) ...siguientes.first.pv.split(' ')];
    var cede = u == mejor.uci ? 0.0 : math.max(0.0, victoria(mejor.cp) - victoria(cp));
    final gambito = yo == mueve ? cursoDe(jugadas.sublist(0, i), u) : null;
    final recaptura = i > 0 && _captura(p, u) && u.substring(2, 4) == jugadas[i - 1].substring(2, 4);
    final dudosa = cede >= 4 || (mejor.cp > 9000 && cp < 9000);
    final unica = ls.length > 1 && !recaptura && victoria(ls[0].cp) - victoria(ls[1].cp) >= 12 && victoria(ls[1].cp) < 75;
    final critica = msCritico != null && !d.isGameOver && ls.length > 1 &&
        gambito == null && (dudosa || (!enLibro && (unica || Rasgos.de(p, u).sacrificio >= 2)));
    if ((enLibro || x.ms >= (msCritico ?? ms * 3)) && x.de(u) != null) {
      // Ya se compararon con tiempo de sobra: del libro o de otra partida.
      final l = x.de(u)!;
      mejor = ls.first;
      cp = l.cp;
      linea = l.pv.split(' ');
      cede = u == mejor.uci ? 0.0 : perdida(ls, l);
    } else if (critica || (msCritico == null && gambito == null && dudosa && !d.isGameOver)) {
      // Una segunda mirada más larga que compara las candidatas en la misma posición.
      final a = critica
          ? await motor.analizar(p.fen, ms: msCritico, solo: {u, ls[0].uci, ls[1].uci}.toList())
          : await motor.analizarCon(p.fen, u, ms: ms * 3);
      if (critica) {
        ls = a;
        // En una posición del libro se agrega tu jugada; en las demás queda la comparación.
        final l = a.firstWhere((x) => x.uci == u);
        await base?.recordar(epdDe(p), enLibro ? ([...x.lineas, l]..sort((a, b) => b.cp.compareTo(a.cp))) : a, enLibro ? x.ms : msCritico);
      }
      final l = a.firstWhere((x) => x.uci == u);
      mejor = a.first;
      cp = l.cp;
      linea = l.pv.split(' ');
      cede = u == mejor.uci ? 0.0 : perdida(a, l);
    }
    final esMejor = u == mejor.uci || (cede < .5 && !(mejor.cp > 9000 && cp < 9000));
    // Un mate que se escapa es un error aunque la posición siga ganada.
    final mateIdo = !esMejor && mejor.cp > 9000 && cp < 9000;
    var clase = gambito != null ? Clase.gambito : _clase(cede, esMejor);
    if (mateIdo && clase.index < Clase.error.index) clase = Clase.error;
    final lineaMejor = mejor.pv.split(' ');
    final replica = linea.length > 1 ? linea[1] : null;
    final tu = yo == mueve, texto = [queHace(p, u)];
    String v(String tuyo, String ajeno) => tu ? tuyo : ajeno; // «pierdes» / «las negras pierden»
    final quien = tu ? '' : '${_bando(mueve)} ';

    if (gambito != null) {
      final h = base == null ? null : (await base.arbolPropio(epdDe(p), mio: true)).where((f) => f['uci'] == u).firstOrNull;
      texto.add('Es tu ${gambito.nombre}, riesgo ${riesgo(cp)}.'
          '${h == null || h['score'] == null ? '' : ' La has jugado ${h['n']} veces y rindes ${(100 * (h['score'] as num)).round()} %.'}');
    } else if (clase.mala) {
      final suyo = saldo(p, linea, mueve), otro = saldo(p, lineaMejor, mueve);
      if (cp < -9000) {
        texto.add('Permite mate en ${mateEn(cp)}${replica == null ? '' : ', que empieza con ${san(d, replica)}'}.');
      } else if (mejor.cp > 9000) {
        texto.add('Había mate en ${mateEn(mejor.cp)} y se escapa.');
      } else if (suyo != null && suyo < 0 && replica != null) {
        final doble = _doble(d, replica);
        texto.add('Tras ${san(d, replica)}${doble.isEmpty ? '' : ', que ataca a la vez ${_y(doble.take(3).toList())}'}, '
            '$quien${v('pierdes', 'pierden')} ${_valor(-suyo)}.');
      } else if (otro != null && suyo != null && otro > math.max(0, suyo) && mejor.cp > 0) {
        texto.add('Deja pasar ${_valor(otro - suyo)}.');
      } else if (replica != null) {
        texto.add('${suyo == null || _captura(p, u) ? '' : 'No cuesta material, pero empeora la posición. '}'
            'La réplica más fuerte es ${queHace(d, replica).replaceFirst(' ', ': ')}');
      }
      final fin = saldo(p, lineaMejor, mueve);
      texto.add('Mejor era ${queHace(p, mejor.uci).replaceFirst(' ', ': ')}'
          '${fin != null && suyo != null && fin > math.max(0, suyo) && mejor.cp >= 100 && mejor.cp < 9000 ? ' En su línea ${quien.isEmpty ? 'ganas' : '${quien}ganan'} ${_valor(fin)}.' : ''}');
    } else if (_entrega(p, ls, u, linea) case final n? when cp >= -100 && cp < 9000) {
      texto.add('Es un sacrificio de verdad: $quien${v('entregas', 'entregan')} ${_valor(n)} y Stockfish lo sostiene.');
    } else if (p.legalMoves.values.fold(0, (n, s) => n + s.size) == 1) {
      texto.add('Era la única jugada legal.');
    } else if (esMejor && !recaptura && ls.length > 1 && ls.first.uci == u && !d.isCheckmate &&
        victoria(ls[0].cp) - victoria(ls[1].cp) >= 12 && victoria(ls[1].cp) < 75) {
      // En una recaptura es evidente, y si la segunda también gana no hay nada que destacar.
      texto.add('Era la única que mantenía ${ls[0].cp >= 120 ? 'la ventaja' : 'la posición'}: '
          'con ${san(p, ls[1].uci)}, la siguiente, quedaba en ${textoEval(ls[1].cp)}.');
    } else if (!esMejor) {
      texto.add('Stockfish prefiere ${san(p, mejor.uci)} por poco.');
    }
    final blancas = mueve == Side.white ? cp : -cp;
    texto.add(d.isCheckmate ? 'Fin de la partida.' : d.isGameOver ? 'La partida termina en tablas.' : situacion(blancas, yo));
    yield Revisada(i, p, u, clase, blancas, cede, mejor.uci, lineaMejor, replica, texto, critica: critica, enLibro: enLibro, linea: linea);
    p = d;
    x = y;
  }
}
