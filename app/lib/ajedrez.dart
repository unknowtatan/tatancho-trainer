import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

/// FEN sin contadores: la misma llave de transposición que usa el pipeline.
String epdDe(Position p) => p.fen.split(' ').take(4).join(' ');

Position posDeEpd(String epd) => Chess.fromSetup(Setup.parseFen('$epd 0 1'));

/// UCI estándar. dartchess escribe el enroque como rey a torre (e1h1); Stockfish y el pipeline, e1g1.
String uciDe(Position p, Move m) {
  final n = p.normalizeMove(m);
  if (n is NormalMove &&
      p.board.roleAt(n.from) == Role.king &&
      p.board.sideAt(n.to) == p.turn) {
    final destino = n.to > n.from ? n.from + 2 : n.from - 2;
    return '${n.from.name}${Square(destino).name}';
  }
  return m.uci;
}

Position jugar(Position p, String uci) => p.play(NormalMove.fromUci(uci));

Position jugarTodas(Iterable<String> ucis, [Position? desde]) =>
    ucis.fold(desde ?? Chess.initial, jugar);

List<String> partir(String s) => s.isEmpty ? const [] : s.split(' ');

const _piezas = {'K': 'R', 'Q': 'D', 'R': 'T', 'B': 'A', 'N': 'C'};

/// Notación algebraica en español: Cf3, Axf7+, Dh5.
String san(Position p, String uci) => p
    .makeSan(NormalMove.fromUci(uci))
    .$2
    .replaceAllMapped(RegExp('[KQRBN]'), (m) => _piezas[m[0]]!);

/// "3.Cf3 g5 4.h4" a partir de una lista de jugadas.
String lineaSan(Position p, Iterable<String> ucis) {
  final b = StringBuffer();
  var primera = true;
  for (final u in ucis) {
    if (p.turn == Side.white) {
      b.write('${p.fullmoves}.');
    } else if (primera) {
      b.write('${p.fullmoves}...');
    }
    b.write('${san(p, u)} ');
    p = jugar(p, u);
    primera = false;
  }
  return b.toString().trim();
}

/// Centipeones a % de victoria esperado (fórmula pública de Lichess).
double victoria(int cp) =>
    50 + 50 * (2 / (1 + math.exp(-0.00368208 * cp.clamp(-1500, 1500))) - 1);

/// Jugadas que faltan para el mate. UCI ya las cuenta en jugadas completas, no en medias.
int mateEn(int cp) => math.max(1, 10000 - cp.abs());

String textoEval(int cp) {
  if (cp.abs() > 9000) {
    final n = mateEn(cp);
    return cp > 0 ? 'mate en $n' : 'recibe mate en $n';
  }
  if (cp.abs() < 5) return '0,0';
  final s = (cp / 100).toStringAsFixed(1).replaceAll('.', ',');
  return cp >= 0 ? '+$s' : s;
}

/// Nombres en español. Mantener igual que ESPANOL en el pipeline.
const _espanol = {
  'French Defense': 'Defensa Francesa',
  'Sicilian Defense': 'Defensa Siciliana',
  'Three Knights Opening': 'Tres Caballos',
  'Four Knights Game': 'Cuatro Caballos',
  "Queen's Gambit": 'Gambito de Dama',
  'Caro-Kann Defense': 'Caro-Kann',
  'Indian Defense': 'Defensa India',
  'Ruy Lopez': 'Ruy López',
  'Philidor Defense': 'Defensa Philidor',
  'English Opening': 'Apertura Inglesa',
  "Petrov's Defense": 'Defensa Petrov',
  'Italian Game': 'Italiana',
  'Grünfeld Defense': 'Grünfeld',
  'Scotch Game': 'Escocesa',
  'Modern Defense': 'Defensa Moderna',
  'Slav Defense': 'Defensa Eslava',
  "King's Indian Defense": 'India de Rey',
  'Owen Defense': 'Defensa Owen',
  'Nimzo-Indian Defense': 'Nimzoindia',
  "Queen's Pawn Game": 'Peón de Dama',
  'Pirc Defense': 'Defensa Pirc',
  "King's Pawn Game": 'Peón de Rey',
  'Scandinavian Defense': 'Escandinava',
  "Queen's Indian Defense": 'India de Dama',
  'Dutch Defense': 'Defensa Holandesa',
  'Benoni Defense': 'Benoni',
  'Alekhine Defense': 'Defensa Alekhine',
  'Vienna Game': 'Vienesa',
  "Bishop's Opening": 'Apertura de Alfil',
  'Zukertort Opening': 'Apertura Zukertort',
  "King's Knight Opening": 'Caballo de Rey',
  'Nimzowitsch Defense': 'Defensa Nimzowitsch',
  'Semi-Slav Defense': 'Semieslava',
  'Tarrasch Defense': 'Defensa Tarrasch',
  "King's Indian Attack": 'Ataque Indio de Rey',
  'Réti Opening': 'Apertura Réti',
  'Bird Opening': 'Apertura Bird',
  'Evans Gambit': 'Gambito Evans',
  'Danish Gambit': 'Gambito Danés',
  'Hungarian Opening': 'Apertura Húngara',
  'Nimzo-Larsen Attack': 'Ataque Nimzo-Larsen',
  'Ponziani Opening': 'Ponziani',
  'Bogo-Indian Defense': 'Bogoindia',
  'Englund Gambit': 'Gambito Englund',
  'Benko Gambit': 'Gambito Benko',
  'Catalan Opening': 'Catalana',
  'London System': 'Sistema Londres',
  'Trompowsky Attack': 'Trompowsky',
  'Center Game': 'Apertura del Centro',
  'Latvian Gambit': 'Gambito Letón',
  'Elephant Gambit': 'Gambito Elefante',
  'Rapport-Jobava System': 'Rapport-Jobava',
  "Van't Kruijs Opening": "Van't Kruijs",
  'Polish Opening': 'Apertura Polaca',
};

/// Familia de apertura a partir del nombre de Lichess. Igual que familia() del pipeline.
(String, String, bool) familia(String nombre) {
  const nucleo = [
    ('Halloween', 'halloween', 'Gambito Halloween'),
    ('French Defense: Chigorin', 'chigorin', 'Chigorin (Francesa)'),
    ("King's Gambit", 'gambito-de-rey', 'Gambito de Rey'),
    ('Blackmar', 'blackmar-diemer', 'Blackmar-Diemer'),
    ('Grand Prix', 'grand-prix', 'Grand Prix'),
    ('McDonnell Attack', 'grand-prix', 'Grand Prix'),
  ];
  for (final (clave, slug, visible) in nucleo) {
    if (nombre.contains(clave)) return (slug, visible, true);
  }
  final base = nombre
      .split(RegExp('[:,]'))
      .first
      .replaceAll(' Accepted', '')
      .replaceAll(' Declined', '')
      .trim();
  if (base.isEmpty) return ('otras', 'Otras', false);
  final slug = base
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return (slug.isEmpty ? 'otras' : slug, _espanol[base] ?? base, false);
}

/// Las cuatro líneas de blancas que se entrenan a fondo. Igual que RAMAS del pipeline.
class Rama {
  const Rama(this.slug, this.nombre, this.previas, this.firma, this.hasta, this.inicio, this.idea);
  final String slug, nombre, firma, idea;
  final List<String> previas, inicio;
  final int hasta;

  /// Posición más habitual donde se juega la firma. En casi todos es el inicio del curso.
  List<String> get puerta => switch (slug) {
        'blackmar-diemer' => const ['d2d4', 'd7d5'],
        _ => previas,
      };
  String get puertaJugada => slug == 'blackmar-diemer' ? 'e2e4' : firma;

  /// ¿Una partida con blancas entró en esta línea? Se busca por posición: vale cualquier orden.
  bool contiene(List<String> jugadas) {
    final raiz = epdDe(jugarTodas(previas));
    var p = Chess.initial as Position, dentro = false;
    for (final (i, u) in jugadas.take(hasta + 3).indexed) {
      dentro = dentro || epdDe(p) == raiz;
      if (dentro && i.isEven && u == firma) return true;
      p = jugar(p, u);
    }
    return false;
  }
}

/// ¿Esta jugada es la que define uno de tus cursos? Nunca se trata como error: jugarla es una
/// decisión tuya. El riesgo se muestra, pero la app no te manda a jugar otra cosa.
/// Solo vale en la posición donde nace el curso: la misma jugada en otro momento sí puede ser mala.
Rama? cursoDe(List<String> previas, String uci) {
  final epd = epdDe(jugarTodas(previas));
  bool en(List<String> camino) => epd == epdDe(jugarTodas(camino));
  for (final r in ramas) {
    if (uci == r.puertaJugada && en(r.puerta)) return r;
    if (uci == r.firma && r.inicio.last == uci && en(r.inicio.sublist(0, r.inicio.length - 1))) return r;
  }
  return null;
}

/// Unidades de un curso, por profundidad: (nombre, media jugada inicial, final).
const unidades = [
  ('La entrada', 0, 9), ('El desarrollo', 10, 15), ('El ataque', 16, 21), ('A fondo', 22, 99),
];

const ramas = [
  Rama('halloween', 'Gambito Halloween', ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'b1c3', 'g8f6'], 'f3e5', 6,
      ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'b1c3', 'g8f6', 'f3e5'], '4.Cxe5: un caballo por el centro y el ataque.'),
  Rama('chigorin', 'Chigorin (Francesa)', ['e2e4', 'e7e6'], 'd1e2', 2, ['e2e4', 'e7e6', 'd1e2'],
      '2.De2: frena ...d5 y prepara el ataque al rey.'),
  Rama('grand-prix', 'Grand Prix', ['e2e4', 'c7c5'], 'f2f4', 8, ['e2e4', 'c7c5'],
      'f4 contra la Siciliana: f5 y todo contra el rey.'),
  Rama('blackmar-diemer', 'Blackmar-Diemer', ['d2d4', 'd7d5', 'e2e4'], 'f2f3', 8,
      ['d2d4', 'd7d5', 'e2e4', 'd5e4', 'b1c3', 'g8f6', 'f2f3'], 'f3: un peón por columnas abiertas y desarrollo.'),
];

/// Etiqueta de riesgo objetivo. Igual que riesgo() del pipeline.
String riesgo(int cp) => cp >= -60 ? 'sano' : cp >= -150 ? 'calculado' : cp >= -250 ? 'alto' : 'extremo';
