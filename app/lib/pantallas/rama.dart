import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../base.dart';
import '../tablero.dart';
import '../tema.dart';
import 'analisis.dart';
import 'laboratorio.dart' show actualizarLichess;
import 'leccion.dart';
import 'rivales.dart';

const ritmos = {'bullet': 'Bullet', 'blitz': 'Blitz'};

/// Una línea maestra: tu árbol real con las dos verdades (tu rendimiento y la evaluación fría),
/// la sesión de esa línea y la partida de práctica desde su posición.
class PantallaRama extends StatefulWidget {
  const PantallaRama(this.rama, {super.key});
  final Rama rama;
  @override
  State<PantallaRama> createState() => _PantallaRamaState();
}

class _PantallaRamaState extends State<PantallaRama> {
  final _t = TableroControl();
  late final _js = <String>[...widget.rama.inicio];
  List<Map<String, Object?>> _op = const [];
  Map<String, Rendimiento?> _elo = const {};
  List<(int, int, int)> _unidades = const [];
  String _bando = 'w';

  bool get _mio => _t.pos.turn == Side.white;

  @override
  void initState() {
    super.initState();
    _t.poner(jugarTodas(_js), ultima: _js.last, quien: PlayerSide.both, animar: false);
    _leer();
    _leerMarcas();
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  Future<void> _leerMarcas() async {
    final b = App.i.base, s = widget.rama.slug;
    final e = {for (final v in ['bullet', 'blitz']) v: await b.rendimiento(s, v)};
    final l = await b.avanceCurso(s), bando = await b.bando(s);
    if (!mounted) return;
    setState(() {
      _elo = e;
      _unidades = l;
      _bando = bando;
    });
  }

  Future<void> _leer() async {
    final n = _js.length;
    final o = await App.i.base.arbolPropio(epdDe(_t.pos), mio: _mio);
    if (mounted && n == _js.length) setState(() => _op = o);
  }

  void _jugar(String u) {
    App.i.tacto();
    _js.add(u);
    _t.poner(jugar(_t.pos, u), ultima: u, quien: PlayerSide.both);
    setState(() => _op = const []);
    _leer();
  }

  void _atras() {
    _js.removeLast();
    _t.poner(jugarTodas(_js), ultima: _js.lastOrNull, quien: PlayerSide.both);
    setState(() => _op = const []);
    _leer();
  }

  Future<void> _practicar() async {
    final elo = await showModalBottomSheet<int>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Txt('¿Contra qué nivel?', t: 20, fuerte: true),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in [1600, 1800, 2000, 2200, 2400])
                Boton('$e', () => Navigator.pop(c, e), principal: e == 2000),
            ]),
          ]),
        ),
      ),
    );
    if (elo == null || !mounted) return;
    Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => PantallaPartida('Stockfish', elo, Side.white, rama: widget.rama)));
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    final total = _op.fold(0, (s, x) => s + (x['n'] as int));
    // Fría: la mejor según Stockfish. Práctica: tu mejor porcentaje con al menos 4 partidas.
    final conCp = _op.where((x) => x['cp'] != null).toList();
    final fria = conCp.isEmpty ? null : conCp.reduce((a, b) => (a['cp'] as int) >= (b['cp'] as int) ? a : b)['uci'];
    final jugadas = _op.where((x) => (x['n'] as int) >= 4 && x['score'] != null).toList();
    final practica = !_mio || jugadas.isEmpty
        ? null
        : jugadas.reduce((a, b) => (a['score'] as num) >= (b['score'] as num) ? a : b)['uci'];
    return Pagina(
      titulo: widget.rama.nombre,
      child: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), children: [
            AspectRatio(
              aspectRatio: 1,
              child: Tablero(_t, lado: Side.white, alJugar: _jugar, flechas: {
                if (fria != null) flecha(fria as String, p.azul),
                if (practica != null && practica != fria) flecha(practica as String, p.acento),
              }),
            ),
            const SizedBox(height: 10),
            Txt(lineaSan(Chess.initial, _js), t: 14, suave: true),
            const SizedBox(height: 8),
            Txt(total == 0 ? 'Aún no has llegado aquí. Analízala con Stockfish.' : '${_mio ? 'Lo que juegas' : 'Lo que te responden'} · $total partidas', fuerte: true),
            for (final x in _op) _fila(p, x, total, fria: x['uci'] == fria, practica: x['uci'] == practica),
            if (_op.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Txt('El porcentaje es lo que rindes tú. La cifra es Stockfish en frío, siempre desde tu lado.', t: 12, suave: true),
              ),
            const SizedBox(height: 8),
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Txt('Tu Elo en esta línea', t: 17, fuerte: true),
                for (final MapEntry(key: v, value: e) in _elo.entries) ...[
                  const SizedBox(height: 10),
                  if (e == null)
                    Txt('${ritmos[v]}: menos de ${Rendimiento.minimo} partidas', suave: true)
                  else ...[
                    Txt(ritmos[v]!, fuerte: true),
                    Row(children: [
                      Expanded(child: _cifra('Histórico', e.total, '${e.partidas} partidas')),
                      Expanded(child: _cifra('Últimas ${e.partidas < Rendimiento.bloque ? e.partidas : Rendimiento.bloque}', e.reciente, 'margen ±${e.reciente.$2}')),
                    ]),
                    Txt(e.veredicto, color: e.veredicto.startsWith('Sub') ? p.acento : e.veredicto.startsWith('Baj') ? p.rojo : p.suave),
                    if (e.bloques.length > 1)
                      Txt('Cada ${Rendimiento.bloque} partidas: ${e.bloques.skip(e.bloques.length > 6 ? e.bloques.length - 6 : 0).join(' → ')}', t: 13, suave: true),
                  ],
                ],
                const SizedBox(height: 12),
                SizedBox(width: double.infinity, child: Boton('Actualizar desde Lichess', () async {
                  await actualizarLichess(context);
                  _leerMarcas();
                  _leer();
                }, principal: false, icono: Icons.cloud_download_outlined)),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [
              const Expanded(child: Txt('Unidades', t: 17, fuerte: true)),
              Boton('Estudias: ${bandos[_bando]!.toLowerCase()}', () async {
                await elegirBando(context, widget.rama.slug, widget.rama.nombre);
                _leerMarcas();
              }, principal: false, icono: Icons.swap_vert),
            ]),
            for (final (i, x) in _unidades.indexed)
              if (x.$1 > 0)
                Tarjeta(
                  alTocar: () async {
                    await abrirSesion(context, apertura: widget.rama.slug, unidad: i);
                    _leerMarcas();
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Txt('${i + 1}. ${unidades[i].$1}', fuerte: true)),
                      Txt('${x.$2} de ${x.$1} vistas', t: 13, suave: true),
                    ]),
                    const SizedBox(height: 8),
                    Barra(x.$2 / x.$1, color: x.$3 == x.$1 ? p.primario : p.acento),
                    const SizedBox(height: 4),
                    Txt('${x.$3} dominadas', t: 12, suave: true),
                  ]),
                ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
          child: Column(children: [
            Row(children: [
              Boton('Atrás', _js.length > widget.rama.previas.length ? _atras : null, principal: false),
              const SizedBox(width: 10),
              Expanded(
                child: Boton('Analizar', () => Navigator.push(context,
                    MaterialPageRoute<void>(builder: (_) => PantallaAnalisis(jugadas: [..._js], lado: Side.white))),
                    principal: false, icono: Icons.memory),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Boton('Entrenar', () async {
                  await abrirSesion(context, apertura: widget.rama.slug);
                  _leerMarcas();
                }),
              ),
              const SizedBox(width: 10),
              Expanded(child: Boton('Jugarla', _practicar)),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _cifra(String t, (int, int) e, String pie) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Txt(t, t: 13, suave: true), Txt('${e.$1}', t: 26), Txt(pie, t: 12, suave: true)]);

  Widget _fila(Tema p, Map<String, Object?> x, int total, {required bool fria, required bool practica}) {
    final u = x['uci'] as String, n = x['n'] as int, s = x['score'] as num?;
    final crudo = x['cp'] as int?;
    final cp = crudo == null ? null : (_mio ? crudo : -crudo);
    return InkWell(
      onTap: () => _jugar(u),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          SizedBox(width: 64, child: Txt(san(_t.pos, u), t: 16, fuerte: true, color: practica ? p.acento : fria ? p.azul : null)),
          Expanded(child: Barra(n / total, color: p.acento)),
          SizedBox(width: 48, child: Txt('  $n', t: 13, suave: true)),
          SizedBox(width: 46, child: Txt(s == null ? '–' : '${(100 * s).round()} %', t: 14, fuerte: true)),
          Etiqueta(cp == null ? '  –  ' : textoEval(cp),
              cp == null ? p.suave : cp < -150 ? p.rojo : cp < -60 ? p.ambar : p.acento),
        ]),
      ),
    );
  }
}
