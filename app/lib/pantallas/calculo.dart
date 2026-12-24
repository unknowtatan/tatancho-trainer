import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../calculo.dart';
import '../ejercicios.dart';
import '../plan.dart';
import '../tablero.dart';
import '../tema.dart';

const ejerciciosPorCalculo = 5;

Future<void> abrirCalculo(BuildContext c) async {
  final nav = Navigator.of(c), b = App.i.base, col = await App.i.coleccion();
  await nav.push(MaterialPageRoute<void>(builder: (_) => PantallaCalculo(
      siguiente: () => b.paraCalcular(col), responder: (e, bien) => b.anotarCalculo(e, acierto: bien))));
  App.i.refrescar();
}

/// La línea completa se calcula con las piezas quietas: la primera jugada se señala en el tablero y las demás se
/// eligen de una lista.
class PantallaCalculo extends StatefulWidget {
  const PantallaCalculo({super.key, required this.siguiente, required this.responder, this.azar});
  final Future<Ejercicio?> Function() siguiente;
  final Future<Hondura> Function(Ejercicio, bool) responder;
  final math.Random? azar;
  @override
  State<PantallaCalculo> createState() => _PantallaCalculoState();
}

enum _Paso { esperando, primera, sinVer, resuelto, fin }

class _PantallaCalculoState extends State<PantallaCalculo> {
  final _t = TableroControl();
  late final _azar = widget.azar ?? math.Random();
  Ejercicio? _e;
  late Position _vista, _mente; // lo que se ve y lo que ya se calculó
  var _paso = _Paso.esperando;
  var _k = 1, _hechos = 0, _aciertos = 0, _turno = 0;
  List<String> _ops = const [];
  bool _bien = false;
  String _falla = '';
  Hondura? _h;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _seguir());
  }

  @override
  void dispose() {
    _turno++;
    _t.dispose();
    super.dispose();
  }

  Side get _lado => _e!.antes.turn.opposite;

  Future<void> _seguir() async {
    final turno = ++_turno;
    final e = _hechos >= ejerciciosPorCalculo ? null : await widget.siguiente();
    if (!mounted || turno != _turno) return;
    if (e == null) {
      if (_hechos > 0) {
        await App.i.base.cerrarSesion();
        await App.i.base.anotarActividad(Area.tactica);
      }
      if (mounted) setState(() => _paso = _Paso.fin);
      return;
    }
    _vista = _mente = jugar(e.antes, e.jugadas.first);
    setState(() {
      _e = e;
      _k = 1;
      _paso = _Paso.primera;
      _falla = '';
    });
    _t.poner(_vista, ultima: e.jugadas.first, quien: _lado == Side.white ? PlayerSide.white : PlayerSide.black, animar: false);
  }

  void _elegir(String uci) {
    if (_paso != _Paso.primera && _paso != _Paso.sinVer) return;
    final e = _e!;
    // Las piezas vuelven a su sitio: lo demás pasa en la cabeza.
    _t.poner(_vista, ultima: e.jugadas.first, quien: PlayerSide.none);
    if (!resuelve(_mente, uci, e.jugadas[_k])) {
      App.i.tacto(fuerte: true);
      _falla = '${san(_mente, uci)} no era. La buena: ${san(_mente, e.jugadas[_k])}.';
      _cerrar(false);
      return;
    }
    App.i.tacto();
    final p = jugar(_mente, uci);
    if (_k + 1 >= e.jugadas.length || p.isCheckmate) {
      _cerrar(true);
      return;
    }
    setState(() {
      _mente = jugar(p, e.jugadas[_k + 1]);
      _k += 2;
      _ops = opciones(_mente, e.jugadas[_k], _azar);
      _paso = _Paso.sinVer;
    });
  }

  Future<void> _cerrar(bool bien) async {
    final turno = ++_turno, e = _e!;
    setState(() {
      _paso = _Paso.resuelto;
      _bien = bien;
      _hechos++;
      if (bien) _aciertos++;
    });
    final h = await widget.responder(e, bien);
    if (!mounted) return;
    setState(() => _h = h);
    await _repetir(turno);
  }

  Future<void> _repetir(int turno) async {
    final e = _e!;
    _t.poner(_vista, ultima: e.jugadas.first, quien: PlayerSide.none);
    for (final u in e.jugadas.skip(1)) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted || turno != _turno) return;
      _t.jugada(u);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), e = _e;
    if (_paso == _Paso.fin) return _final();
    if (e == null) return const Pagina(titulo: 'Calcula sin mover', child: SizedBox());
    final propias = e.jugadas.length ~/ 2;
    return Pagina(
      titulo: 'Calcula sin mover',
      child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), child: Barra(_hechos / ejerciciosPorCalculo)),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Txt(switch (_paso) {
                _Paso.primera => 'Juegan ${_lado == Side.white ? 'blancas' : 'negras'}. Calcula $propias jugadas tuyas y empieza por la primera.',
                _Paso.sinVer => '¿Y ahora? Las piezas siguen quietas: míralas en tu cabeza.',
                _ => _bien ? '¡Línea completa!' : 'Aquí se te fue la línea',
              }, t: 19, fuerte: true, color: _paso != _Paso.resuelto ? null : _bien ? p.acento : p.ambar),
              const SizedBox(height: 10),
              AspectRatio(aspectRatio: 1, child: Tablero(_t, lado: _lado, alJugar: _elegir)),
              const SizedBox(height: 12),
              if (_paso == _Paso.sinVer) ...[
                Txt('Va: ${lineaSan(_vista, e.jugadas.sublist(1, _k))}', color: p.primario, fuerte: true),
                const SizedBox(height: 10),
                for (final u in _ops) Padding(padding: const EdgeInsets.only(bottom: 8), child: Boton(san(_mente, u), () => _elegir(u), principal: false)),
              ],
              if (_paso == _Paso.resuelto)
                Tarjeta(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_falla.isNotEmpty) ...[Txt(_falla, color: p.ambar), const SizedBox(height: 8)],
                    Txt(lineaSan(_vista, e.jugadas.skip(1)), fuerte: true), const SizedBox(height: 8),
                    Txt('${e.tema.nombre}. ${e.tema.idea}', t: 14, suave: true),
                    if (_h case final h? when h.jugadas != propias) ...[
                      const SizedBox(height: 8),
                      Txt(h.jugadas > propias ? 'Vas bien: ahora serán ${h.jugadas} jugadas.' : 'Bajamos a ${h.jugadas} jugadas para afirmar.', color: p.primario),
                    ],
                    const SizedBox(height: 10),
                    Boton('Ver la línea', () => _repetir(++_turno), principal: false, icono: Icons.play_arrow),
                  ]),
                ),
              const SizedBox(height: 16),
            ]),
          ),
        ),
        if (_paso == _Paso.resuelto)
          Padding(padding: const EdgeInsets.fromLTRB(18, 6, 18, 14), child: SizedBox(width: double.infinity, child: Boton('Continuar', _seguir))),
      ]),
    );
  }

  Widget _final() => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(children: [
              const Spacer(),
              const Logo(t: 84), const SizedBox(height: 20),
              Txt(_hechos == 0 ? 'No quedan ejercicios de este largo' : 'Cálculo terminado', t: 26, fuerte: true, centro: true),
              const SizedBox(height: 6),
              if (_hechos > 0) Txt('$_aciertos de $_hechos líneas completas sin mover una pieza.', suave: true, centro: true),
              const Spacer(),
              SizedBox(width: double.infinity, child: Boton('Listo', () => Navigator.pop(context))),
            ]),
          ),
        ),
      );
}
