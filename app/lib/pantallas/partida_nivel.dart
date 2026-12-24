import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../motor.dart';
import '../perfil.dart';
import '../revision.dart';
import '../tablero.dart';
import '../tema.dart';
import 'inicio.dart' show conAvance;
import 'revision.dart';

/// Diez niveles: los cinco primeros se equivocan como quien empieza; los demás son Stockfish con la fuerza limitada.
const nivelesBot = 10;
int? eloBot(int nivel) => nivel <= 5 ? null : 1320 + 170 * (nivel - 6);

/// Entre las jugadas posibles elige una razonable, con más descuidos cuanto más bajo es el nivel.
Future<String> jugadaFacil(Motor m, Position p, int nivel, math.Random azar) async {
  if (nivel == 1 && azar.nextDouble() < .25) {
    final todas = [for (final MapEntry(:key, :value) in p.legalMoves.entries) for (final a in value.squares) (key, a)];
    final (de, a) = todas[azar.nextInt(todas.length)];
    final corona = p.board.roleAt(de) == Role.pawn && (a.rank == Rank.first || a.rank == Rank.eighth);
    return '${de.name}${a.name}${corona ? 'q' : ''}';
  }
  final ls = await m.analizar(p.fen, multipv: 12, ms: 150);
  final t = const [420, 280, 180, 115, 70][nivel - 1];
  final pesos = [for (final l in ls) math.exp(-(math.min(ls.first.cp - l.cp, 3000)) / t)];
  var x = azar.nextDouble() * pesos.fold(0.0, (a, b) => a + b);
  for (final (i, w) in pesos.indexed) {
    if ((x -= w) <= 0) return ls[i].uci;
  }
  return ls.first.uci;
}

/// Una partida entera dentro de la app: sube de nivel quien gana, y al terminar se aprende de ella.
class PantallaPartidaNivel extends StatefulWidget {
  const PantallaPartidaNivel({super.key, required this.nivel, required this.yo});
  final int nivel;
  final Side yo;

  static Future<void> abrir(BuildContext c) async {
    final nav = Navigator.of(c), b = App.i.base;
    final n = int.tryParse(await b.meta('nivel_bot') ?? '') ?? 3, k = (await b.partidasLocales(100000)).length;
    await nav.push(MaterialPageRoute<void>(builder: (_) => PantallaPartidaNivel(nivel: n.clamp(1, nivelesBot), yo: k.isEven ? Side.white : Side.black)));
    App.i.refrescar();
  }

  @override
  State<PantallaPartidaNivel> createState() => _PantallaPartidaNivelState();
}

class _PantallaPartidaNivelState extends State<PantallaPartidaNivel> {
  final _t = TableroControl(), _js = <String>[], _sans = <String>[], _azar = math.Random();
  String _estado = 'Tu turno.';
  bool _fin = false, _vivo = true;
  int? _nuevo;

  String get _rival => 'Nivel ${widget.nivel}';
  PlayerSide get _mio => widget.yo == Side.white ? PlayerSide.white : PlayerSide.black;

  @override
  void initState() {
    super.initState();
    _t.permitir(_mio);
    if (widget.yo == Side.black) WidgetsBinding.instance.addPostFrameCallback((_) => _responder());
  }

  @override
  void dispose() {
    _vivo = false;
    _t.dispose();
    super.dispose();
  }

  void _poner(String u) {
    _sans.add(san(_t.pos, u));
    _js.add(u);
    _t.poner(jugar(_t.pos, u), ultima: u, quien: _mio);
    App.i.tacto();
  }

  /// Tres veces la misma posición, o 50 jugadas sin avanzar, también son tablas.
  bool get _tablas {
    if (_t.pos.halfmoves >= 100) return true;
    final n = <String, int>{};
    var p = Chess.initial as Position;
    n[epdDe(p)] = 1;
    for (final u in _js) {
      p = jugar(p, u);
      n[epdDe(p)] = (n[epdDe(p)] ?? 0) + 1;
    }
    return n[epdDe(p)]! >= 3;
  }

  void _jugar(String u) {
    if (_fin || _t.pos.turn != widget.yo) return;
    _poner(u);
    if (_t.pos.isGameOver || _tablas) {
      _terminar();
    } else {
      _responder();
    }
  }

  Future<void> _responder() async {
    setState(() => _estado = '$_rival piensa…');
    final p = _t.pos, e = eloBot(widget.nivel);
    try {
      final pausa = Future<void>.delayed(const Duration(milliseconds: 500));
      final u = await (e == null ? jugadaFacil(App.i.motor, p, widget.nivel, _azar) : App.i.motor.jugadaConElo(p.fen, e));
      await pausa;
      if (!_vivo || _fin) return;
      _poner(u);
      if (_t.pos.isGameOver || _tablas) return await _terminar();
      setState(() => _estado = _t.pos.isCheck ? 'Jaque. Tu turno.' : 'Tu turno.');
    } catch (x) {
      if (_vivo) setState(() => _estado = 'Stockfish no respondió: $x');
    }
  }

  Future<void> _terminar({bool rendirse = false}) async {
    if (_fin) return;
    _fin = true;
    final g = rendirse ? widget.yo.opposite : _t.pos.outcome?.winner;
    final gane = g == widget.yo, n = (widget.nivel + (g == null ? 0 : gane ? 1 : -1)).clamp(1, nivelesBot);
    final b = App.i.base;
    setState(() {
      _nuevo = n;
      _estado = g == null ? 'Tablas.' : gane ? '¡Ganaste!' : rendirse ? 'Te rendiste. Lo importante es ver qué pasó.' : 'Jaque mate. Ahora miremos por qué.';
    });
    await b.ponerMeta('nivel_bot', '$n');
    if (_sans.length >= 2) {
      await b.guardarLocal(_sans, widget.yo, _rival,
          ganador: g == null ? null : g == Side.white ? 'white' : 'black', estado: rendirse ? 'resign' : g == null ? 'draw' : 'mate');
    }
  }

  Future<void> _aprender() async {
    final b = App.i.base, g = (await b.partidasLocales(1)).single, yo = await b.meta('lichess_user') ?? 'Jugador';
    if (!mounted) return;
    final r = await conAvance(context, (a) {
      a('Buscando qué aprender', 0);
      return App.i.evolucion.estudiarPartida(g, yo, avance: (f) => a('Buscando qué aprender', f));
    });
    if (r == null || !mounted) return;
    aviso(context, r.$2 == 0 ? 'Sin errores graves: buena partida.' : 'Salieron ${r.$2} ${r.$2 == 1 ? 'lección' : 'lecciones'} de esta partida. Están en «Mis errores».');
  }

  @override
  Widget build(BuildContext context) {
    final e = eloBot(widget.nivel);
    return Pagina(
      titulo: 'Partida · $_rival',
      child: Column(children: [
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: AspectRatio(aspectRatio: 1, child: Tablero(_t, lado: widget.yo, alJugar: _jugar))),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 10), children: [
            Txt(_estado, t: 18, fuerte: true),
            const SizedBox(height: 4),
            if (_nuevo case final int n)
              Txt(n > widget.nivel ? 'Subes al nivel $n.' : n < widget.nivel ? 'La próxima será contra el nivel $n.' : 'Sigues en el nivel $n.', suave: true)
            else
              Txt(e == null ? 'Tu rival se equivoca a menudo. Busca qué deja sin defensa.' : 'Stockfish con fuerza $e.', t: 14, suave: true),
            const SizedBox(height: 8),
            Txt(lineaSan(Chess.initial, _js), t: 14, suave: true),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
          child: _fin
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_js.length >= 20) ...[Boton('Aprender de esta partida', _aprender, icono: Icons.school_outlined), const SizedBox(height: 8)],
                  Row(children: [
                    Expanded(child: Boton('Verla paso a paso', _js.isEmpty ? null : () => Navigator.push(context, MaterialPageRoute<void>(
                        builder: (_) => PantallaRevision(Partida('Contra $_rival', [..._js], lado: widget.yo)))), principal: false)),
                    const SizedBox(width: 8),
                    Expanded(child: Boton('Otra partida', () {
                      Navigator.pushReplacement(context, MaterialPageRoute<void>(
                          builder: (_) => PantallaPartidaNivel(nivel: _nuevo!, yo: widget.yo.opposite)));
                    }, principal: false)),
                  ]),
                ])
              : SizedBox(width: double.infinity, child: Boton('Rendirme', _js.length < 2 ? null : () => _terminar(rendirse: true), principal: false)),
        ),
      ]),
    );
  }
}
