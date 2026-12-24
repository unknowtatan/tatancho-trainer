import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../plan.dart';
import '../tablero.dart';
import '../tema.dart';
import '../ventajas.dart';

/// Jugar hasta ganar una posición propia que ya estaba mejor.
class PantallaVentaja extends StatefulWidget {
  const PantallaVentaja(this.v, {super.key});
  final Ventaja v;
  @override
  State<PantallaVentaja> createState() => _PantallaVentajaState();
}

class _PantallaVentajaState extends State<PantallaVentaja> {
  final _t = TableroControl();
  late final Position _inicio = widget.v.posicion;
  late final Side _yo = _inicio.turn;
  final _js = <String>[];
  late int _cp = widget.v.cp;
  Marcha _marcha = Marcha.sigue;
  bool _piensa = false, _anotada = false, _tablas = false;
  String? _mejor, _error;
  Position? _antes; // donde se escapó

  PlayerSide get _mio => _yo == Side.white ? PlayerSide.white : PlayerSide.black;
  int get _mias => (_js.length + 1) ~/ 2;

  @override
  void initState() {
    super.initState();
    _t.poner(_inicio, quien: _mio, animar: false);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  Future<void> _anotar(bool ganada) async {
    if (_anotada) return; // vale el primer intento
    _anotada = true;
    await App.i.base.anotarVentaja(widget.v, ganada: ganada);
    await App.i.base.anotarActividad(Area.errores);
    App.i.refrescar();
  }

  void _fin(Marcha c, {bool tablas = false}) {
    _anotar(c == Marcha.ganada).ignore();
    App.i.tacto(fuerte: c == Marcha.escapo);
    setState(() {
      _marcha = c;
      _tablas = tablas;
      _piensa = false;
    });
  }

  Future<void> _jugar(String u) async {
    if (_piensa || _marcha != Marcha.sigue) return;
    final antes = _t.pos, p = jugar(antes, u);
    _js.add(u);
    _t.poner(p, ultima: u, quien: PlayerSide.none);
    App.i.tacto();
    if (p.isGameOver) {
      _antes = antes;
      return _fin(p.outcome?.winner == _yo ? Marcha.ganada : Marcha.escapo, tablas: p.outcome?.winner == null);
    }
    setState(() {
      _piensa = true;
      _error = null;
    });
    try {
      final cp = -(await App.i.motor.analizar(p.fen, ms: 500)).first.cp, c = marchaDe(cp, _mias);
      if (!mounted) return;
      _cp = cp;
      if (c != Marcha.sigue) {
        if (c == Marcha.escapo) {
          _antes = antes;
          _mejor = (await App.i.motor.analizar(antes.fen, ms: 1000)).first.uci;
          if (!mounted) return;
        }
        return _fin(c);
      }
      final r = await App.i.motor.jugadaConElo(p.fen, widget.v.elo);
      if (!mounted) return;
      _js.add(r);
      final q = jugar(p, r);
      _t.poner(q, ultima: r, quien: _mio);
      if (q.isGameOver) {
        _antes = antes;
        return _fin(Marcha.escapo, tablas: q.outcome?.winner == null);
      }
      setState(() => _piensa = false);
    } catch (e) {
      if (!mounted) return;
      // Tu jugada se devuelve: el tablero nunca queda sin turno.
      _js.length = _js.length - (_js.length.isEven ? 2 : 1);
      _t.poner(antes, quien: _mio);
      setState(() {
        _piensa = false;
        _error = 'Stockfish no respondió. Repite tu jugada.';
      });
    }
  }

  /// Vuelve a la posición donde se escapó, para jugarla bien. No cambia lo anotado.
  void _corregir() {
    final n = math.max(0, _js.length - (_js.length.isOdd ? 1 : 2));
    setState(() {
      _js.length = n;
      _marcha = Marcha.sigue;
      _tablas = false;
      _mejor = null;
      _cp = widget.v.cp;
      _t.poner(_antes!, quien: _mio);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), v = widget.v, a = _antes;
    return Pagina(
      titulo: 'Ganar lo ganado',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: AspectRatio(
            aspectRatio: 1,
            child: Tablero(_t, lado: _yo, alJugar: _jugar),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), children: [
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Txt(switch (_marcha) {
                  Marcha.sigue => _js.isEmpty ? 'Estás mejor. Ahora gánala.' : _piensa ? 'Tu rival piensa…' : 'Mantén la ventaja.',
                  Marcha.escapo => _tablas ? 'Terminó en tablas' : 'Aquí se escapó',
                  Marcha.ganada => '¡La ganaste!',
                }, t: 20, fuerte: true, color: switch (_marcha) { Marcha.sigue => null, Marcha.escapo => p.ambar, Marcha.ganada => p.acento }),
                const SizedBox(height: 6),
                Txt(switch (_marcha) {
                  Marcha.sigue => _js.isEmpty
                      ? 'Contra ${v.rival} no la ganaste. Stockfish juega con fuerza ${v.elo}, y sube cada vez que lo logres.'
                      : 'Ventaja ${textoEval(_cp)} · jugada ${_js.length ~/ 2 + 1}. Cambia piezas, frena su contrajuego y no corras.',
                  Marcha.escapo => _tablas
                      ? 'Antes de rematar, revisa que tu rival tenga jugadas y que no se repita la posición.'
                      : 'La ventaja quedó en ${textoEval(_cp)}.${_mejor == null || a == null ? '' : ' Conservaba más ${san(a, _mejor!)}.'} Vuelve mañana.',
                  Marcha.ganada => 'Llegaste a ${textoEval(_cp)} en $_mias jugadas. La próxima vez tu rival será más fuerte.',
                }, suave: true),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Txt(_error!, color: p.rojo)),
                if (_js.isNotEmpty) ...[const SizedBox(height: 8), Txt(lineaSan(_inicio, _js), t: 13, suave: true)],
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
          child: Row(children: [
            if (_marcha == Marcha.escapo && a != null) ...[
              Expanded(child: Boton('Corregir aquí', _corregir, principal: false)),
              const SizedBox(width: 10),
            ],
            if (_marcha != Marcha.sigue) Expanded(child: Boton('Listo', () => Navigator.pop(context))),
          ]),
        ),
      ]),
    );
  }
}
