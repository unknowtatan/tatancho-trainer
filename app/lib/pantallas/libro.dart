import 'dart:async';

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../libro.dart';
import '../motor.dart';
import '../tablero.dart';
import '../tema.dart';
import 'analisis.dart';
import 'leccion.dart';

/// Segundos por posición: 5 más las críticas a 30. Se ajusta con lo medido mientras calcula.
const _segundos = 8.0;
String _tiempo(int posiciones, [double segundos = _segundos]) {
  final min = (posiciones * segundos / 60).ceil();
  return min < 60 ? '$min min' : '${(min / 60).toStringAsFixed(min < 600 ? 1 : 0).replaceFirst('.', ',')} h';
}

/// Pregunta el tamaño y abre el libro. Sirve desde cualquier posición del taller o de una partida.
Future<void> mejorarLibro(BuildContext c, List<String> inicio, Side lado, {Rama? rama}) async {
  final pos = jugarTodas(inicio);
  if (pos.isGameOver) return aviso(c, 'La partida termina aquí: no hay nada que estudiar.');
  final curso = rama ?? (lado == Side.white ? ramas.where((r) => epdDe(jugarTodas(r.inicio)) == epdDe(pos)).firstOrNull : null);
  final id = curso?.slug ?? '${lado.name} ${epdDe(pos)}';
  final linea = lineaSan(Chess.initial, inicio);
  final nombre = curso?.nombre ?? (linea.length > 34 ? '…${linea.substring(linea.length - 32)}' : linea);
  final n = await showModalBottomSheet<int>(
    context: c,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Txt('Libro con ${lado == Side.white ? 'blancas' : 'negras'}', t: 20, fuerte: true),
          const SizedBox(height: 4),
          const Txt('Las próximas 8 jugadas. En tu turno, solo la mejor; en el del rival, la mejor de Stockfish y las 2 que más te juegan. '
              '5 segundos por jugada y 30 en las críticas.', t: 14, suave: true),
          for (final (i, t) in tamanos.indexed)
            Tarjeta(
              color: Tema.de(c).tarjetaAlt,
              alTocar: () => Navigator.pop(c, i),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Txt(t.$1, t: 17, fuerte: true)),
                  Txt('unas ${_tiempo(topeDe(t.$2, empiezaRival: pos.turn != lado))}', t: 14),
                ]),
                Txt('${t.$3} Hasta ${topeDe(t.$2, empiezaRival: pos.turn != lado)} posiciones.', t: 13, suave: true),
              ]),
            ),
        ]),
      ),
    ),
  );
  if (n == null) return;
  // Pedir un libro con el otro color es elegir estudiarlo también: sus lecciones no quedan ocultas.
  final apertura = curso?.slug ?? await App.i.evolucion.aperturaDe(inicio), b = await App.i.base.bando(apertura);
  if (b != 'ambos' && b != (lado == Side.white ? 'w' : 'b')) await App.i.base.ponerBando(apertura, 'ambos');
  final l = await App.i.base.guardarLibro(Libro(id, nombre, inicio, lado, n));
  if (c.mounted) await Navigator.push(c, MaterialPageRoute<void>(builder: (_) => PantallaLibro(l, calcular: true)));
}

/// La lista de libros, con tus cursos listos para empezar.
class PantallaLibros extends StatefulWidget {
  const PantallaLibros({super.key});
  @override
  State<PantallaLibros> createState() => _PantallaLibrosState();
}

class _PantallaLibrosState extends State<PantallaLibros> {
  List<(Libro, (int, bool))> _ls = const [];

  @override
  void initState() {
    super.initState();
    _leer();
  }

  Future<void> _leer() async {
    final b = App.i.base;
    final r = [for (final l in await b.libros()) (l, await b.avanceLibro(l))];
    if (mounted) setState(() => _ls = r);
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), ya = _ls.map((x) => x.$1.id).toSet();
    return Pagina(
      titulo: 'Mis libros',
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), children: [
        const Txt('Tu mejor jugada contra las respuestas del rival, a 8 jugadas de profundidad. Lo calculado queda guardado y el análisis de tus partidas lo consulta.', t: 14, suave: true),
        for (final (l, (n, listo)) in _ls)
          Tarjeta(
            alTocar: () async {
              await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PantallaLibro(l)));
              _leer();
            },
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Txt(l.nombre, t: 17, fuerte: true), const SizedBox(height: 2),
              Txt(lineaSan(Chess.initial, l.inicio), t: 14, suave: true), const SizedBox(height: 8),
              Barra(listo ? 1 : n / l.tope, color: p.acento), const SizedBox(height: 4),
              Txt('${tamanos[l.tamano].$1} · ${listo ? '$n posiciones, terminado' : '$n de hasta ${l.tope} posiciones'}', t: 12, suave: true),
            ]),
          ),
        const SizedBox(height: 18),
        const Txt('Empezar uno', t: 17, fuerte: true),
        for (final r in ramas.where((r) => App.i.propio && !ya.contains(r.slug)))
          Tarjeta(
            alTocar: () async {
              await mejorarLibro(context, r.inicio, Side.white, rama: r);
              _leer();
            },
            child: Row(children: [
              Icon(Icons.menu_book, color: p.acento), const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Txt(r.nombre, fuerte: true), Txt(lineaSan(Chess.initial, r.inicio), t: 14, suave: true)])),
            ]),
          ),
        Tarjeta(
          alTocar: () async {
            await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PantallaAnalisis()));
            _leer();
          },
          child: Row(children: [
            Icon(Icons.edit_road, color: p.azul), const SizedBox(width: 14),
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Txt('Desde otra posición', fuerte: true),
              Txt('Llega a ella en el tablero y toca «Mejorar libro de aperturas».', t: 14, suave: true)])),
          ]),
        ),
      ]),
    );
  }
}

/// Un libro: se recorre en el tablero mientras Stockfish lo va llenando.
class PantallaLibro extends StatefulWidget {
  const PantallaLibro(this.libro, {super.key, this.calcular = false});
  final Libro libro;
  final bool calcular;
  @override
  State<PantallaLibro> createState() => _PantallaLibroState();
}

class _PantallaLibroState extends State<PantallaLibro> {
  late Libro _l = widget.libro;
  late final _js = [..._l.inicio];
  late final _t = TableroControl(jugarTodas(_js));
  StreamSubscription<(int, List<String>)>? _trabajo;
  int _n = 0;
  bool _listo = false;
  final _reloj = Stopwatch();
  int _desde = 0; // cuántas había al empezar a medir
  List<String>? _ultima; // la línea que se acaba de guardar
  Pensado? _aqui;
  (List<String>, bool)? _piensa; // lo que Stockfish calcula ahora y si es crítica
  List<Linea> _parcial = const [];
  int _lecciones = 0;
  bool _vivo = false; // el tablero sigue al motor; mover una pieza lo suelta
  String? _fallo;

  @override
  void initState() {
    super.initState();
    _t.poner(jugarTodas(_js), ultima: _js.lastOrNull, quien: PlayerSide.both, animar: false);
    _leer();
    _contarLecciones();
    widget.calcular ? _calcular() : App.i.base.avanceLibro(_l).then((x) => mounted ? setState(() {
      _n = x.$1;
      _listo = x.$2;
    }) : null);
  }

  Future<void> _contarLecciones() async {
    final n = await App.i.base.leccionesDelLibro(_l.id);
    if (mounted) setState(() => _lecciones = n);
  }

  Future<void> _calcular() async {
    final (n, _) = await App.i.base.avanceLibro(_l);
    if (!mounted || _trabajo != null) return;
    setState(() {
      _fallo = null;
      _listo = false;
      _n = _desde = n;
      _vivo = true;
    });
    _reloj..reset()..start();
    var fin = false;
    pantallaDespierta(true);
    _trabajo = App.i.base.recorrer(_l, motor: App.i.motor, alTerminar: () => fin = true, alPensar: _alPensar, alAvanzar: (ls) {
      if (mounted && _trabajo != null) setState(() => _parcial = ls);
    }).listen(
      (x) {
        if (x.$1 <= _n) return; // lo que ya estaba guardado
        setState(() {
          _n = x.$1;
          _ultima = x.$2;
        });
        if (!_vivo && _aqui == null) _leer();
        App.i.evolucion.ensenarPosicion(_l, x.$2, x.$1).then((r) {
          if (r.$1 + r.$2 > 0) _contarLecciones();
        }).ignore();
      },
      onError: (Object e) {
        _pausar();
        setState(() => _fallo = '$e');
      },
      onDone: () => setState(() {
        _trabajo = null;
        _listo = fin;
        _soltar();
        pantallaDespierta(false);
      }),
      cancelOnError: true,
    );
  }

  /// Lo guardado se queda; al seguir, retoma en la posición que faltaba.
  void _pausar() {
    if (_trabajo == null) return;
    _trabajo!.cancel().ignore();
    _trabajo = null;
    App.i.motor.detener();
    pantallaDespierta(false);
    _soltar();
  }

  void _alPensar(List<String> js, bool critica) {
    if (!mounted) return;
    setState(() {
      _piensa = (js, critica);
      _parcial = const [];
      if (_vivo) _seguir();
    });
  }

  /// Pone en el tablero la posición que se está calculando.
  void _seguir() {
    _vivo = true;
    final js = _piensa?.$1;
    if (js == null) return;
    _js..clear()..addAll(js);
    _t.poner(jugarTodas(_js), ultima: _js.lastOrNull, quien: PlayerSide.both, animar: false);
  }

  /// Deja el tablero donde está y vuelve a mostrar lo guardado.
  void _soltar() {
    _vivo = false;
    _piensa = null;
    _parcial = const [];
    _aqui = null;
    if (mounted) _leer();
  }

  @override
  void dispose() {
    _pausar();
    App.i.refrescar();
    _t.dispose();
    super.dispose();
  }

  Future<void> _leer() async {
    final n = _js.length, x = await App.i.base.pensado(epdDe(_t.pos));
    if (mounted && n == _js.length) setState(() => _aqui = x != null && x.ms >= msLibro ? x : null);
  }

  void _mover(List<String> js) {
    App.i.tacto();
    _js..clear()..addAll(js);
    _t.poner(jugarTodas(_js), ultima: _js.lastOrNull, quien: PlayerSide.both);
    setState(() {
      _aqui = null;
      _vivo = false;
    });
    _leer();
  }

  Future<void> _ampliar() async {
    final l = await App.i.base.guardarLibro(Libro(_l.id, _l.nombre, _l.inicio, _l.lado, _l.tamano + 1));
    if (!mounted) return;
    _l = l;
    _calcular();
  }

  /// Segundos por posición de esta tanda; antes de tener datos, la estimación general.
  // En pausa no hay nada que medir, y ninguna posición nueva toma menos de 5 segundos.
  double get _ritmo => _trabajo == null || _n - _desde < 5
      ? _segundos
      : (_reloj.elapsedMilliseconds / 1000 / (_n - _desde)).clamp(msLibro / 1000, double.infinity);

  Future<void> _quitar() async {
    final nav = Navigator.of(context);
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Quitar este libro?'),
        content: const Text('Sale de la lista. Lo que Stockfish calculó se conserva y rehacerlo es inmediato.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Quitar')),
        ],
      ),
    );
    if (si != true) return;
    _pausar();
    await App.i.base.quitarLibro(_l.id);
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), listo = _listo, activo = _trabajo != null;
    final vivo = _vivo && _piensa != null, lineas = vivo ? _parcial : _aqui?.lineas ?? const <Linea>[];
    final mio = _t.pos.turn == _l.lado, mejor = lineas.firstOrNull;
    return Pagina(
      titulo: _l.nombre,
      acciones: [IconButton(tooltip: 'Quitar libro', onPressed: _quitar, icon: Icon(Icons.delete_outline, color: p.texto))],
      child: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), children: [
            AspectRatio(
              aspectRatio: 1,
              child: Tablero(_t, lado: _l.lado, alJugar: (u) => _mover([..._js, u]),
                  flechas: {if (mejor != null) flecha(mejor.uci, mio ? p.acento : p.rojo)}),
            ),
            const SizedBox(height: 10),
            Txt(lineaSan(Chess.initial, _js), t: 14, suave: true),
            const SizedBox(height: 8),
            if (vivo) ...[
              Row(children: [
                const Etiqueta('En vivo', Color(0xFFE5484D)), const SizedBox(width: 8),
                Expanded(child: Txt(_piensa!.$2 ? 'Jugada crítica: la piensa 30 segundos' : 'Stockfish piensa 5 segundos', fuerte: true)),
              ]),
              const SizedBox(height: 4),
            ],
            if (!vivo && _aqui == null)
              Txt(activo ? 'Stockfish todavía no llega aquí.' : 'Esta posición no está en el libro.', suave: true)
            else ...[
              Txt(mio ? 'Te toca a ti' : 'Le toca a tu rival', fuerte: true),
              for (final x in lineas)
                InkWell(
                  onTap: () => _mover([..._js, x.uci]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Expanded(child: Txt(lineaSan(_t.pos, x.pv.split(' ').take(6)), t: 14)),
                      const SizedBox(width: 8),
                      Etiqueta(textoEval(mio ? x.cp : -x.cp), x == mejor ? p.acento : p.suave),
                    ]),
                  ),
                ),
              Txt('${vivo ? '' : '${(_aqui!.ms / 1000).round()} segundos, '}profundidad ${mejor?.profundidad ?? 0}. La cifra va siempre desde tu lado.', t: 12, suave: true),
            ],
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Txt(listo ? '$_n posiciones: libro ${tamanos[_l.tamano].$1.toLowerCase()} terminado'
                    : '$_n de hasta ${_l.tope} posiciones · faltan unas ${_tiempo(_l.tope - _n, _ritmo)}', fuerte: true),
                const SizedBox(height: 8),
                Barra(listo ? 1 : _n / _l.tope, color: p.acento),
                if (_lecciones > 0) ...[
                  const SizedBox(height: 8),
                  Txt('$_lecciones lecciones ya enseñan lo que dice este libro.', t: 14),
                ],
                if (activo && !vivo) ...[
                  const SizedBox(height: 10),
                  Boton('Ver en vivo', () => setState(_seguir), principal: false, icono: Icons.visibility),
                ],
                if (_ultima != null && !vivo) ...[
                  const SizedBox(height: 8),
                  Txt('Última guardada: ${lineaSan(Chess.initial, _ultima!)}', t: 12, suave: true),
                ],
                if (activo) const Padding(padding: EdgeInsets.only(top: 8),
                    child: Txt('Deja esta pantalla abierta y, si es largo, el celular cargando. Si sales, retoma donde iba.', t: 12, suave: true)),
                if (_lecciones > 0 && !activo && !_l.id.contains(' ')) ...[
                  const SizedBox(height: 10),
                  Boton('Entrenar ${_l.nombre}', () => abrirSesion(context, apertura: _l.id), principal: false, icono: Icons.school_outlined),
                ],
                if (_fallo != null) Txt('Stockfish se detuvo: $_fallo', color: p.rojo),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
          child: Row(children: [
            Boton('Atrás', _js.length > _l.inicio.length ? () => _mover(_js.sublist(0, _js.length - 1)) : null, principal: false),
            const SizedBox(width: 10),
            Expanded(
              child: activo
                  ? Boton('Pausar', () => setState(_pausar), principal: false)
                  : listo ? Boton(_l.tamano < 2 ? 'Ampliar a ${tamanos[_l.tamano + 1].$1.toLowerCase()}' : 'Libro terminado', _l.tamano < 2 ? _ampliar : null) : Boton('Seguir calculando', _calcular),
            ),
          ]),
        ),
      ]),
    );
  }
}
