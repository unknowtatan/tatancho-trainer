import 'dart:async';

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../libro.dart';
import '../tablero.dart';
import '../tema.dart';
import 'analisis.dart';

const _tamanos = [20, 60, 120, 240];
String _tiempo(int posiciones) {
  final min = (posiciones * msLibro / 60000).ceil();
  return min < 60 ? '$min min' : min % 60 == 0 ? '${min ~/ 60} h' : '${min ~/ 60} h ${min % 60} min';
}

/// Pregunta cuánto calcular y abre el libro.
Future<void> crearLibro(BuildContext c, String id, String nombre, List<String> inicio, Side lado) async {
  final n = await showModalBottomSheet<int>(
    context: c,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Txt('¿Qué tan grande?', t: 20, fuerte: true),
          const SizedBox(height: 4),
          const Txt('Stockfish piensa 30 segundos por posición. Puedes pausar y ampliar cuando quieras.', t: 14, suave: true),
          const SizedBox(height: 12),
          for (final n in _tamanos)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(width: double.infinity, child: Boton('$n posiciones · ${_tiempo(n)}', () => Navigator.pop(c, n), principal: n == 60)),
            ),
        ]),
      ),
    ),
  );
  if (n == null || !c.mounted) return;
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
  List<(Libro, int)> _ls = const [];

  @override
  void initState() {
    super.initState();
    _leer();
  }

  Future<void> _leer() async {
    final b = App.i.base;
    final r = [for (final l in await b.libros()) (l, await b.recorrer(l).length)];
    if (mounted) setState(() => _ls = r);
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), ya = _ls.map((x) => x.$1.id).toSet();
    return Pagina(
      titulo: 'Mis libros',
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), children: [
        const Txt('Stockfish piensa 30 segundos cada posición y la guarda. Después, el análisis de tus partidas la consulta sin volver a calcularla.', t: 14, suave: true),
        for (final (l, n) in _ls)
          Tarjeta(
            alTocar: () async {
              await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PantallaLibro(l)));
              _leer();
            },
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Txt(l.nombre, t: 17, fuerte: true), const SizedBox(height: 2),
              Txt(lineaSan(Chess.initial, l.inicio), t: 14, suave: true), const SizedBox(height: 8),
              Barra(n / l.meta, color: p.acento), const SizedBox(height: 4),
              Txt(n >= l.meta ? '$n posiciones listas' : '$n de ${l.meta} posiciones · faltan ${_tiempo(l.meta - n)}', t: 12, suave: true),
            ]),
          ),
        const SizedBox(height: 18),
        const Txt('Empezar uno', t: 17, fuerte: true),
        for (final r in ramas.where((r) => !ya.contains(r.slug)))
          Tarjeta(
            alTocar: () async {
              await crearLibro(context, r.slug, r.nombre, r.inicio, Side.white);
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
              Txt('Llega a ella en el tablero y toca «Hacer un libro desde aquí».', t: 14, suave: true)])),
          ]),
        ),
      ]),
    );
  }
}

/// Un libro: se recorre en el tablero mientras Stockfish lo va llenando.
class PantallaLibro extends StatefulWidget {
  const PantallaLibro(this.libro, {super.key, this.calcular = false, this.ms = msLibro});
  final Libro libro;
  final bool calcular;
  final int ms; // las pruebas lo acortan
  @override
  State<PantallaLibro> createState() => _PantallaLibroState();
}

class _PantallaLibroState extends State<PantallaLibro> {
  late Libro _l = widget.libro;
  late final _js = [..._l.inicio];
  late final _t = TableroControl(jugarTodas(_js));
  StreamSubscription<(int, List<String>)>? _trabajo;
  int _n = 0;
  List<String>? _ultima; // la línea que se acaba de guardar
  Pensado? _aqui;
  String? _fallo;

  @override
  void initState() {
    super.initState();
    _t.poner(jugarTodas(_js), ultima: _js.lastOrNull, quien: PlayerSide.both, animar: false);
    _leer();
    widget.calcular ? _calcular() : App.i.base.recorrer(_l, ms: widget.ms).length.then((n) => mounted ? setState(() => _n = n) : null);
  }

  void _calcular() {
    setState(() => _fallo = null);
    pantallaDespierta(true);
    _trabajo = App.i.base.recorrer(_l, motor: App.i.motor, ms: widget.ms).listen(
      (x) {
        setState(() {
          _n = x.$1;
          _ultima = x.$2;
        });
        _leer();
      },
      onError: (Object e) {
        _pausar();
        setState(() => _fallo = '$e');
      },
      onDone: () => setState(() {
        _trabajo = null;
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
  }

  @override
  void dispose() {
    _pausar();
    _t.dispose();
    super.dispose();
  }

  Future<void> _leer() async {
    final n = _js.length, x = await App.i.base.pensado(epdDe(_t.pos));
    if (mounted && n == _js.length) setState(() => _aqui = x != null && x.ms >= widget.ms ? x : null);
  }

  void _mover(List<String> js) {
    App.i.tacto();
    _js..clear()..addAll(js);
    _t.poner(jugarTodas(_js), ultima: _js.lastOrNull, quien: PlayerSide.both);
    setState(() => _aqui = null);
    _leer();
  }

  Future<void> _ampliar() async {
    final l = await App.i.base.guardarLibro(Libro(_l.id, _l.nombre, _l.inicio, _l.lado, _l.meta + 60));
    if (!mounted) return;
    _l = l;
    _calcular();
  }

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
    final p = Tema.de(context), listo = _n >= _l.meta, activo = _trabajo != null;
    final mio = _t.pos.turn == _l.lado, mejor = _aqui?.lineas.firstOrNull;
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
            if (_aqui == null)
              Txt(activo ? 'Stockfish todavía no llega aquí.' : 'Esta posición no está en el libro.', suave: true)
            else ...[
              Txt(mio ? 'Te toca a ti' : 'Le toca a tu rival', fuerte: true),
              for (final x in _aqui!.lineas)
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
              Txt('30 segundos, profundidad ${mejor!.profundidad}. La cifra va siempre desde tu lado.', t: 12, suave: true),
            ],
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Txt(listo ? '$_n posiciones listas' : '$_n de ${_l.meta} posiciones · faltan ${_tiempo(_l.meta - _n)}', fuerte: true),
                const SizedBox(height: 8),
                Barra((_n / _l.meta).clamp(0, 1), color: p.acento),
                if (_ultima != null) ...[
                  const SizedBox(height: 8),
                  Txt('Última guardada: ${lineaSan(Chess.initial, _ultima!)}', t: 12, suave: true),
                ],
                if (activo) const Padding(padding: EdgeInsets.only(top: 8),
                    child: Txt('Deja esta pantalla abierta y, si es largo, el celular cargando. Si sales, retoma donde iba.', t: 12, suave: true)),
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
                  : listo ? Boton('Ampliar 60 más · ${_tiempo(60)}', _ampliar) : Boton('Seguir calculando', _calcular),
            ),
          ]),
        ),
      ]),
    );
  }
}
