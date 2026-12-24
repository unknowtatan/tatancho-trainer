import 'package:dartchess/dartchess.dart';
import 'package:chessground/chessground.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../estilo.dart';
import '../motor.dart';
import '../tablero.dart';
import '../tema.dart';
import 'libro.dart';

/// Tablero libre con Stockfish en vivo. También es el taller donde se arman líneas nuevas.
class PantallaAnalisis extends StatefulWidget {
  const PantallaAnalisis({super.key, this.jugadas = const [], this.lado = Side.white});
  final List<String> jugadas;
  final Side lado;
  @override
  State<PantallaAnalisis> createState() => _PantallaAnalisisState();
}

class _PantallaAnalisisState extends State<PantallaAnalisis> {
  late final _jugadas = [...widget.jugadas];
  late var _n = _jugadas.length; // cuántas jugadas de la línea se muestran
  late var _lado = widget.lado;
  late final _t = TableroControl(jugarTodas(_jugadas));
  List<Linea> _ls = const [];
  String? _estado;
  var _pedido = 0;

  @override
  void initState() {
    super.initState();
    _mostrar(animar: false);
  }

  @override
  void dispose() {
    _pedido++;
    _t.dispose();
    super.dispose();
  }

  void _mostrar({bool animar = true}) {
    _t.poner(jugarTodas(_jugadas.take(_n)),
        ultima: _n > 0 ? _jugadas[_n - 1] : null, quien: PlayerSide.both, animar: animar);
    _pensar();
  }

  Future<void> _pensar() async {
    final yo = ++_pedido;
    final pos = _t.pos;
    setState(() {
      _ls = const [];
      _estado = pos.isGameOver ? 'La partida terminó aquí.' : 'Stockfish piensa…';
    });
    if (pos.isGameOver) return;
    // Primero un vistazo rápido y después uno más profundo sobre la misma posición.
    for (final ms in const [250, 1800]) {
      try {
        final r = await App.i.motor.analizar(pos.fen, ms: ms);
        if (yo != _pedido || !mounted) return;
        setState(() {
          _ls = r;
          _estado = null;
        });
      } catch (e) {
        if (yo == _pedido && mounted) setState(() => _estado = 'Stockfish no respondió: $e');
        return;
      }
    }
  }

  void _jugar(String u) {
    App.i.tacto();
    if (_n < _jugadas.length && _jugadas[_n] == u) {
      _n++;
    } else {
      _jugadas
        ..removeRange(_n, _jugadas.length)
        ..add(u);
      _n = _jugadas.length;
    }
    _mostrar();
  }

  void _ir(int n) {
    if (n < 0 || n > _jugadas.length || n == _n) return;
    _n = n;
    _mostrar();
  }

  Future<void> _guardar() async {
    _pedido++;
    final linea = _jugadas.take(_n).toList();
    final nav = Navigator.of(context);
    setState(() => _estado = 'Guardando…');
    try {
      final (n, malas) = await App.i.evolucion
          .guardarLinea(linea, _lado, avance: (s, _) => mounted ? setState(() => _estado = s) : null);
      App.i.refrescar();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(n == 0 ? 'Ya tenías esta línea' : 'Línea guardada: $n ${n == 1 ? 'lección' : 'lecciones'}'),
          content: Text([
            if (n > 0) 'Aparecen primero en «Mejorar mis líneas».',
            if (malas.isNotEmpty) 'Stockfish marca como error: ${malas.join(', ')}. Se guardaron igual, con el aviso.',
          ].join('\n\n')),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendido'))],
        ),
      );
      nav.pop();
    } catch (e) {
      if (mounted) setState(() => _estado = 'No se pudo guardar: $e');
    }
  }

  Future<void> _libro() async {
    final js = _jugadas.take(_n).toList(), curso = ramas.where((r) => r.inicio.join() == js.join()).firstOrNull;
    final mitad = lineaSan(Chess.initial, js);
    final nombre = curso?.nombre ?? (mitad.length > 34 ? '…${mitad.substring(mitad.length - 32)}' : mitad);
    _pedido++; // libera el motor para el libro
    App.i.motor.detener();
    await crearLibro(context, curso?.slug ?? '${_lado.name} ${epdDe(_t.pos)}', nombre, js, _lado);
    if (mounted) _pensar();
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    final pos = _t.pos;
    final e = _ls.isEmpty ? null : eleccionDeAtaque(pos, _ls);
    return Pagina(
      titulo: 'Taller de líneas',
      acciones: [
        IconButton(
            tooltip: 'Girar tablero',
            onPressed: () => setState(() => _lado = _lado.opposite),
            icon: Icon(Icons.swap_vert, color: p.texto)),
      ],
      child: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AspectRatio(
                aspectRatio: 1,
                child: Tablero(_t, lado: _lado, alJugar: _jugar, flechas: {if (e != null) flecha(e.uci, p.rojo)}),
              ),
              const SizedBox(height: 10),
              Txt(_n == 0 ? 'Mueve las piezas para armar la línea. El lado de abajo es el tuyo.'
                  : lineaSan(Chess.initial, _jugadas.take(_n)), t: 14, suave: _n == 0),
              Tarjeta(
                child: _estado != null && _ls.isEmpty
                    ? Txt(_estado!, suave: true)
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Txt('${App.i.motor.nombre} · profundidad ${_ls.firstOrNull?.profundidad ?? 0}', t: 12, suave: true),
                        for (final l in _ls) _linea(p, pos, l, l == e),
                      ]),
              ),
              const SizedBox(height: 10),
              if (_n > 0 && !pos.isGameOver)
                SizedBox(width: double.infinity, child: Boton('Hacer un libro desde aquí', _libro, principal: false, icono: Icons.menu_book)),
              const SizedBox(height: 12),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 18, 14),
          child: Row(children: [
            IconButton(tooltip: 'Jugada anterior', onPressed: _n > 0 ? () => _ir(_n - 1) : null, icon: const Icon(Icons.chevron_left)),
            IconButton(tooltip: 'Jugada siguiente', onPressed: _n < _jugadas.length ? () => _ir(_n + 1) : null, icon: const Icon(Icons.chevron_right)),
            const SizedBox(width: 6),
            Expanded(child: Boton(_estado != null && _estado!.startsWith('Analizando') ? _estado! : 'Guardar como lección',
                _n >= 3 ? _guardar : null)),
          ]),
        ),
      ]),
    );
  }

  Widget _linea(Tema p, Position pos, Linea l, bool elegida) => InkWell(
        onTap: () => _jugar(l.uci),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 58, child: Txt(textoEval(l.cp).replaceFirst('mate en ', '#'), fuerte: true)),
            Expanded(child: Txt(lineaSan(pos, l.pv.split(' ').take(6)), t: 14)),
            const SizedBox(width: 8),
            Etiqueta('${Rasgos.de(pos, l.uci).indice}', elegida ? p.rojo : p.suave),
          ]),
        ),
      );
}
