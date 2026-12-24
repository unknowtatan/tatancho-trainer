import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../base.dart';
import '../estilo.dart';
import '../libro.dart';
import '../motor.dart';
import '../plan.dart';
import '../tablero.dart';
import '../tema.dart';
import 'analisis.dart';

const titulosModo = {
  'mejorar': 'Mejorar mis líneas', 'idolos': 'Escuela de ídolos', 'refutacion': 'Refutación',
  'rival': 'Contra el rival',
};

/// Abre una sesión con los filtros dados, o avisa si no hay lecciones.
const bandos = {'w': 'Blancas', 'b': 'Negras', 'ambos': 'Ambos'};

/// Con qué bando estudias una apertura: solo salen lecciones de ese lado.
Future<void> elegirBando(BuildContext c, String apertura, String nombre) async {
  final ahora = await App.i.base.bando(apertura);
  if (!c.mounted) return;
  final b = await showModalBottomSheet<String>(
    context: c,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Txt('$nombre: ¿con qué bando?', t: 20, fuerte: true),
          const SizedBox(height: 4),
          const Txt('Solo te saldrán lecciones de ese lado. Lo que ya aprendiste del otro se conserva.', t: 14, suave: true),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final MapEntry(:key, :value) in bandos.entries)
              Boton(value, () => Navigator.pop(c, key), principal: key == ahora),
          ]),
        ]),
      ),
    ),
  );
  if (b == null) return;
  await App.i.base.ponerBando(apertura, b);
  App.i.refrescar();
}

Future<void> abrirSesion(BuildContext c, {String? modo, String? apertura, int? unidad, String? rival, String? lado, bool errores = false}) async {
  final ls = await App.i.base.sesion(modo: modo, apertura: apertura, unidad: unidad, rival: rival, lado: lado, errores: errores);
  if (!c.mounted) return;
  if (ls.isEmpty) return aviso(c, 'Todavía no hay lecciones aquí.');
  await Navigator.push(c, MaterialPageRoute<void>(builder: (_) => PantallaLeccion(ls)));
  App.i.refrescar();
}

enum _Fase { preparando, jugando, revisando, bien, mal, fin }

class PantallaLeccion extends StatefulWidget {
  const PantallaLeccion(this.lecciones, {super.key});
  final List<Leccion> lecciones;
  @override
  State<PantallaLeccion> createState() => _PantallaLeccionState();
}

class _PantallaLeccionState extends State<PantallaLeccion> {
  late final List<Leccion> _cola = [...widget.lecciones];
  final _falladas = <String>{};
  final _tablero = TableroControl();
  var _i = 0, _aciertos = 0, _xp = 0, _intentos = 0, _turno = 0;
  var _fase = _Fase.preparando;
  String _mensaje = '';
  String? _error; // jugada equivocada que se está mostrando
  bool _pista = false;
  late Position _inicio;
  int? _racha;

  Leccion get l => _cola[_i];
  bool get _repeticion => _i >= widget.lecciones.length;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _preparar());
  }

  @override
  void dispose() {
    _turno++;
    _tablero.dispose();
    super.dispose();
  }

  /// Muestra las dos últimas jugadas antes de preguntar, para dar contexto.
  Future<void> _preparar() async {
    final turno = ++_turno;
    final previas = l.previas;
    final n = math.max(0, previas.length - 2);
    _inicio = jugarTodas(previas);
    setState(() {
      _fase = _Fase.preparando;
      _intentos = 0;
      _pista = false;
      _error = null;
      _mensaje = '';
    });
    _tablero.poner(jugarTodas(previas.take(n)), quien: PlayerSide.none, animar: false);
    for (final u in previas.skip(n)) {
      await Future<void>.delayed(const Duration(milliseconds: 550));
      if (turno != _turno) return;
      _tablero.jugada(u);
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (turno != _turno) return;
    setState(() => _fase = _Fase.jugando);
    _tablero.permitir(_mio);
  }

  PlayerSide get _mio => _inicio.turn == Side.white ? PlayerSide.white : PlayerSide.black;

  void _volver() => _tablero.poner(_inicio, ultima: l.previas.lastOrNull, quien: _mio);

  Future<void> _jugar(String uci) async {
    if (_fase != _Fase.jugando) return;
    final turno = _turno;
    _tablero.poner(jugar(_inicio, uci), ultima: uci, quien: PlayerSide.none);
    App.i.tacto();
    if (l.aceptadas.contains(uci) || uci == l.solucion) return _acierto(uci);
    setState(() => _fase = _Fase.revisando);
    final (vale, texto) = await _juzgar(uci);
    if (turno != _turno || !mounted) return;
    if (vale && l.tipo != 'idolo' && l.tipo != 'propia') return _acierto(uci);
    if (vale) {
      // Jugada sana, pero la lección pide la del ídolo o la de tu línea: no cuenta como fallo.
      setState(() {
        _mensaje = texto;
        _error = null;
        _fase = _Fase.jugando;
      });
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (turno == _turno && _fase == _Fase.jugando) _volver();
      return;
    }
    App.i.tacto(fuerte: true);
    _intentos++;
    if (_intentos >= 2) return _fallo(texto);
    setState(() {
      _mensaje = '$texto Te queda un intento.';
      _error = uci;
      _fase = _Fase.jugando;
    });
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (turno != _turno || _fase != _Fase.jugando) return;
    setState(() => _error = null);
    _volver();
  }

  /// ¿Es una buena jugada aunque no sea la esperada? Mira la base y, si no está, pregunta a Stockfish.
  Future<(bool, String)> _juzgar(String uci) async {
    final nombre = san(_inicio, uci);
    var ls = [
      for (final f in await App.i.base.lineasMotor(l.epd))
        Linea(f['uci'] as String, f['cp'] as int, f['pv'] as String, 0)
    ];
    // Si está en tu libro, manda el libro: aquí ya se pensó mucho más.
    final libro = await App.i.base.enLibro(l.epd) ? await App.i.base.pensado(l.epd) : null;
    if (libro?.de(uci) != null) {
      ls = libro!.lineas;
    } else if (!ls.any((x) => x.uci == uci)) {
      try {
        ls = await App.i.motor.analizarCon(_inicio.fen, uci, ms: 350);
      } catch (_) {
        return (false, '$nombre no es la jugada.');
      }
    }
    if (libro != null) ls = conLibro(libro, uci, ls.firstWhere((x) => x.uci == uci)) ?? ls;
    final x = ls.firstWhere((x) => x.uci == uci), per = perdida(ls, x);
    final curso = l.modo == 'refutacion' ? null : cursoDe(l.previas, uci);
    if (curso != null) {
      return (true, '$nombre es tu ${curso.nombre}: riesgo ${riesgo(x.cp)} (${textoEval(x.cp)}). Aquí la lección pide otra jugada.');
    }
    if (per <= 3 || (l.tipo == 'idolo' && per <= sana)) {
      return (
        true,
        l.tipo == 'idolo'
            ? '$nombre es sana (${textoEval(x.cp)}), pero ${nombres[l.fuente]} eligió otra. Busca más ataque.'
            : '$nombre también vale (${textoEval(x.cp)}). Ahora juega la de tu línea.'
      );
    }
    final pv = x.pv.split(' ');
    final castigo = pv.length > 1 ? ', por ${san(jugar(_inicio, uci), pv[1])}' : '';
    return (false, '$nombre queda en ${textoEval(x.cp)}$castigo.');
  }

  Future<void> _acierto(String uci) async {
    final limpio = _intentos == 0 && !_pista;
    setState(() {
      _error = null;
      _mensaje = uci == l.solucion ? '' : '${san(_inicio, uci)} también es válida. ';
      _fase = _Fase.bien;
      if (limpio && !_repeticion) _aciertos++;
      _xp += limpio ? 10 : 2;
    });
    if (!_repeticion || limpio) await App.i.base.responder(l, acierto: limpio);
    if (!limpio) _repetirLuego();
  }

  Future<void> _fallo(String texto) async {
    _tablero.poner(jugar(_inicio, l.solucion), ultima: l.solucion, quien: PlayerSide.none);
    setState(() {
      _error = null;
      _mensaje = '$texto ';
      _fase = _Fase.mal;
      _xp += 2;
    });
    await App.i.base.responder(l, acierto: false);
    _repetirLuego();
  }

  void _repetirLuego() {
    if (_falladas.add(l.id)) _cola.add(l); // vuelve una sola vez al final de la sesión
  }

  Future<void> _seguir() async {
    if (_i + 1 < _cola.length) {
      setState(() => _i++);
      return _preparar();
    }
    await App.i.base.cerrarSesion();
    await App.i.base.anotarActividad(widget.lecciones.every((l) => l.deMiPartida) ? Area.errores : Area.aperturas);
    final r = await App.i.base.resumen();
    if (!mounted) return;
    setState(() {
      _racha = r.racha;
      _fase = _Fase.fin;
    });
    // Auto-evolución: cada sesión alarga una línea que ya dominas.
    App.i.evolucion.profundizar(max: 1).then((n) {
      if (n > 0) App.i.refrescar();
    }).ignore();
  }

  Future<void> _verIdea() async {
    final turno = ++_turno;
    _tablero.poner(_inicio, quien: PlayerSide.none);
    for (final u in [l.solucion, ...l.continuacion]) {
      await Future<void>.delayed(const Duration(milliseconds: 750));
      if (turno != _turno || !mounted) return;
      _tablero.jugada(u);
    }
  }

  String get _pregunta => switch (l.tipo) {
        'dorada' => 'Repite tu línea ganadora',
        'maestro' => l.modo == 'refutacion'
            ? 'Eres el rival: encuentra la refutación fría'
            : l.explicacion.contains('Tu libro:') ? 'De tu libro: juega la mejor' : 'Línea maestra: sigue el ataque',
        'propia' => 'Juega la línea que armaste',
        'profunda' => 'Un paso más en tu línea',
        'alerta' when l.deMiPartida => 'Aquí te equivocaste. ¿Qué era lo mejor?',
        'alerta' => l.jugada == null
            ? 'Encuentra la mejora'
            : 'Aquí sueles jugar ${san(jugarTodas(l.previas), l.jugada!)}. Encuentra algo mejor',
        'idolo' => '¿Qué jugó ${nombres[l.fuente]}?',
        'refutacion' => 'Eres el rival: refuta la trampa',
        'rival' => 'Punto de quiebre de ${l.referencia}: ataca',
        _ => 'Encuentra la jugada',
      };

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    if (_fase == _Fase.fin) return _final(p);
    final resuelta = _fase == _Fase.bien || _fase == _Fase.mal;
    final lado = jugarTodas(l.previas).turn;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 18, 6),
            child: Row(children: [
              IconButton(
                  tooltip: 'Salir de la sesión',
                  onPressed: () => Navigator.pop(context), icon: Icon(Icons.close, color: p.texto)),
              Expanded(child: Barra((_i + (resuelta ? 1 : 0)) / _cola.length)),
              const SizedBox(width: 12),
              Txt('$_xp XP', fuerte: true, color: p.primario),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 8, runSpacing: 6, children: [
                  Etiqueta(l.apertura, p.suave),
                  if (l.fuente != 'tatancho') Etiqueta(nombres[l.fuente]!, p.fuente(l.fuente)),
                  if (l.puente) Etiqueta('Posición puente', p.violeta),
                  // Riesgo objetivo: se ve antes de jugar, para elegir a conciencia.
                  if (l.modo != 'refutacion' && l.modo != 'rival' && l.cp != null && l.cp! < -60)
                    Etiqueta('Riesgo ${riesgo(l.cp!)} (${textoEval(l.cp!)})', l.cp! < -150 ? p.rojo : p.ambar),
                  if (_repeticion) Etiqueta('Repaso', p.ambar),
                ]),
                const SizedBox(height: 10),
                Txt(_pregunta, t: 22, fuerte: true),
                const SizedBox(height: 2),
                Txt('Juegan ${lado == Side.white ? 'blancas' : 'negras'} · jugada ${l.previas.length ~/ 2 + 1}',
                    t: 13, suave: true),
                const SizedBox(height: 12),
                AspectRatio(
                  aspectRatio: 1,
                  child: Tablero(_tablero,
                      lado: lado,
                      alJugar: _jugar,
                      flechas: {
                        if (_pista && _fase == _Fase.jugando)
                          Circle(color: p.ambar.withValues(alpha: .8), orig: NormalMove.fromUci(l.solucion).from),
                      },
                      marcas: {
                        if (_error != null)
                          NormalMove.fromUci(_error!).to: Annotation(symbol: '?', color: p.rojo),
                        if (resuelta && _tablero.control.lastMove?.uci == l.solucion)
                          NormalMove.fromUci(l.solucion).to: Annotation(symbol: '!', color: p.acento),
                      }),
                ),
                if (!resuelta && _mensaje.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 12), child: Txt(_mensaje, color: p.ambar)),
                if (resuelta) _respuesta(p),
                const SizedBox(height: 16),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
            child: resuelta
                ? SizedBox(width: double.infinity, child: Boton('Continuar', _seguir))
                : SizedBox(
                    width: double.infinity,
                    child: Boton(_fase == _Fase.revisando ? 'Stockfish revisa…' : 'Pista',
                        _fase == _Fase.jugando && !_pista ? () => setState(() => _pista = true) : null,
                        principal: false, icono: Icons.lightbulb_outline)),
          ),
        ]),
      ),
    );
  }

  Widget _respuesta(Tema p) {
    final bien = _fase == _Fase.bien;
    final color = bien ? p.acento : p.rojo;
    final ref = l.referencia;
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(bien ? Icons.check_circle : Icons.cancel, color: color, size: 22),
          const SizedBox(width: 8),
          Expanded(child: Txt(bien ? 'Correcto' : 'La jugada era ${san(_inicio, l.solucion)}', t: 17, fuerte: true, color: color)),
          Etiqueta('Ataque ${l.ataque}', l.ataque >= 40 ? p.rojo : p.ambar),
        ]),
        const SizedBox(height: 8),
        Txt('$_mensaje${l.explicacion}'),
        if (ref != null && l.fuente != 'rival' && !ref.startsWith('http'))
          Padding(padding: const EdgeInsets.only(top: 6), child: Txt(ref, t: 13, suave: true)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (l.continuacion.isNotEmpty)
            Boton('Ver la idea', _verIdea, principal: false, icono: Icons.play_arrow),
          Boton('Analizar', () {
            _turno++;
            Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => PantallaAnalisis(jugadas: [...l.previas, l.solucion], lado: _inicio.turn)));
          }, principal: false, icono: Icons.memory),
        ]),
      ]),
    );
  }

  Widget _final(Tema p) {
    final n = widget.lecciones.length;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            const Spacer(),
            const Logo(t: 84),
            const SizedBox(height: 20),
            Txt(_aciertos == n ? 'Sesión perfecta' : 'Sesión terminada', t: 26, fuerte: true, centro: true),
            const SizedBox(height: 6),
            Txt(_falladas.isEmpty
                ? 'Todo a la primera. Estas líneas vuelven más tarde.'
                : 'Lo que fallaste vuelve pronto para que se quede.', suave: true, centro: true),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: Tarjeta(child: _dato('$_aciertos/$n', 'a la primera'))),
              const SizedBox(width: 10),
              Expanded(child: Tarjeta(child: _dato('$_xp', 'XP'))),
              const SizedBox(width: 10),
              Expanded(child: Tarjeta(child: _dato('${_racha ?? 0}', _racha == 1 ? 'día' : 'días'))),
            ]),
            const Spacer(),
            SizedBox(width: double.infinity, child: Boton('Listo', () => Navigator.pop(context))),
          ]),
        ),
      ),
    );
  }

  Widget _dato(String a, String b) => Column(children: [Txt(a, t: 24), Txt(b, t: 12, suave: true, centro: true)]);
}
