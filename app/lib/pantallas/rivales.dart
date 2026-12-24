import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../motor.dart';
import '../tablero.dart';
import '../tema.dart';
import '../revision.dart';
import 'analisis.dart';
import 'inicio.dart' show conAvance;
import 'leccion.dart';
import 'revision.dart';

String _pct(num puntos, num n) => '${(100 * puntos / n).round()}%';
String _puntos(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1).replaceAll('.', ',');

/// Cuántas partidas bajar. El tiempo sale de lo que entrega Lichess sin cuenta: unas 24 por segundo.
Future<int?> _pedirProfundidad(BuildContext c) => showDialog<int>(
      context: c,
      builder: (c) => SimpleDialog(title: const Text('¿Cuántas partidas recientes?'), children: [
        for (final (n, t) in const [
          (1000, '1.000 · menos de un minuto'),
          (5000, '5.000 · unos 4 minutos'),
          (10000, '10.000 · unos 7 minutos'),
        ])
          SimpleDialogOption(
              onPressed: () => Navigator.pop(c, n),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Txt(t, t: 16))),
        const Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Txt('Más partidas dan un árbol más hondo. Deja la app abierta mientras baja.', t: 13, suave: true)),
      ]),
    );

class Rivales extends StatefulWidget {
  const Rivales(this.lista, {super.key});
  final List<Map<String, Object?>> lista;
  @override
  State<Rivales> createState() => _RivalesState();
}

class _RivalesState extends State<Rivales> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _buscar() async {
    if (_texto.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final max = await _pedirProfundidad(context);
    if (max == null || !mounted) return;
    final u = await conAvance(context,
        (a) => App.i.evolucion.agregarRival(App.i.api, _texto.text, max: max, avance: a));
    if (u == null || !mounted) return;
    _texto.clear();
    _abrir(u);
  }

  void _abrir(String u) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PantallaRival(u)));

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Txt('Agregar un rival', t: 18, fuerte: true),
          const SizedBox(height: 4),
          const Txt('Escribe su usuario de Lichess o pega el enlace. La app baja sus partidas públicas y arma su árbol de 15 jugadas.', t: 14, suave: true),
          const SizedBox(height: 14),
          TextField(
            controller: _texto,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _buscar(),
            decoration: InputDecoration(
              hintText: 'usuario o lichess.org/@/usuario',
              filled: true, fillColor: p.tarjetaAlt,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: Boton('Buscar en Lichess', _buscar, icono: Icons.search)),
        ]),
      ),
      if (widget.lista.isEmpty)
        const Padding(padding: EdgeInsets.all(28), child: Center(child: Txt('Aún no guardas rivales.', suave: true)))
      else ...[
        const SizedBox(height: 22),
        Txt('Tus rivales · ${widget.lista.length}', t: 20, fuerte: true),
      ],
      for (final r in widget.lista)
        Tarjeta(
          alTocar: () => _abrir(r['username'] as String),
          child: Row(children: [
            CircleAvatar(
                radius: 23, backgroundColor: p.azul.withValues(alpha: .15),
                child: Txt((r['username'] as String)[0].toUpperCase(), t: 18, fuerte: true, color: p.azul)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Txt(r['username'] as String, t: 17, fuerte: true),
                Txt('${r['rating']} ${r['speed']} · ${r['n_games']} partidas', t: 13, suave: true),
              ]),
            ),
            if (r['h2h_me'] != null)
              Etiqueta('Tú ${_puntos(r['h2h_me'] as double)} – ${_puntos(r['h2h_rival'] as double)}',
                  (r['h2h_me'] as double) >= (r['h2h_rival'] as double) ? p.acento : p.rojo),
          ]),
        ),
    ]);
  }
}

class PantallaRival extends StatefulWidget {
  const PantallaRival(this.usuario, {super.key});
  final String usuario;
  @override
  State<PantallaRival> createState() => _PantallaRivalState();
}

class _PantallaRivalState extends State<PantallaRival> {
  Map<String, Object?>? r;
  List<Map<String, Object?>> _ap = const [];
  Map<String, (int, double)> _cursos = const {};
  String get u => widget.usuario;

  @override
  void initState() {
    super.initState();
    _leer();
  }

  Future<void> _leer() async {
    final rs = await App.i.base.rivales();
    final a = await App.i.base.aperturasRival(u), k = await App.i.base.cursosContra(u);
    if (!mounted) return;
    setState(() {
      r = rs.where((x) => (x['username'] as String).toLowerCase() == u.toLowerCase()).firstOrNull;
      _ap = a;
      _cursos = k;
    });
  }

  Future<Side?> _color(String titulo) => showDialog<Side>(
        context: context,
        builder: (c) => SimpleDialog(title: Text(titulo), children: [
          for (final (s, t) in const [(Side.white, 'Blancas'), (Side.black, 'Negras')])
            SimpleDialogOption(
                onPressed: () => Navigator.pop(c, s),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Txt(t, t: 16))),
        ]),
      );

  Future<void> _castigar() async {
    if ((r!['lecciones'] as int) == 0) {
      final n = await conAvance(context, (a) => App.i.evolucion.prepararContra(u, avance: a));
      if (n == null || !mounted) return;
      await _leer();
      if (!mounted) return;
      if (n == 0) {
        return aviso(context, 'No encontré puntos de quiebre claros. Prueba con más partidas o usa el árbol.');
      }
    }
    final s = await _color('¿Qué color vas a preparar?');
    if (s == null || !mounted) return;
    await abrirSesion(context, rival: u, lado: s == Side.white ? 'w' : 'b');
    _leer();
  }

  Future<void> _jugar() async {
    final s = await _color('¿Con qué color juegas tú?');
    if (s == null || !mounted) return;
    // Los rivales guardados antes de existir los duelos los traen la primera vez.
    final n = await App.i.base.duelos(u) ?? (mounted ? await conAvance(context, (a) => App.i.evolucion.traerDuelos(App.i.api, u, avance: a)) : null) ?? 0;
    if (!mounted) return;
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PantallaPartida(u, r!['rating'] as int, s, duelos: n)));
  }

  Future<void> _verArbol() async {
    final s = await _color('¿Con qué color juegas tú?');
    if (s == null || !mounted) return;
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PantallaArbol(u, s)));
  }

  Future<void> _actualizar() async {
    final max = await _pedirProfundidad(context);
    if (max == null || !mounted) return;
    await conAvance(context, (a) => App.i.evolucion.agregarRival(App.i.api, u, max: max, avance: a));
    _leer();
  }

  Future<void> _sumarCuenta() async {
    final t = TextEditingController();
    final cuenta = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sumar otra cuenta'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Para una cuenta cerrada, que Lichess ya no entrega. Escribe el usuario que tenía y elige el archivo PGN con sus partidas.'),
          TextField(controller: t, autofocus: true, autocorrect: false, decoration: const InputDecoration(labelText: 'Usuario de esa cuenta')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, t.text), child: const Text('Elegir archivo')),
        ],
      ),
    );
    if (cuenta == null || cuenta.trim().isEmpty) return;
    try {
      final pgn = await canalNativo.invokeMethod<String>('abrirPgn');
      if (pgn == null || !mounted) return;
      final n = await conAvance(context, (_) => App.i.evolucion.sumarPgn(u, cuenta, pgn));
      if (n != null && mounted) aviso(context, 'Se sumaron $n partidas de $cuenta.');
      _leer();
    } catch (e) {
      if (mounted) aviso(context, 'No se pudo leer el archivo: $e');
    }
  }

  Future<void> _borrar() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('¿Quitar a $u?'),
        content: const Text('Se borran su árbol y sus lecciones de este celular.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Quitar')),
        ],
      ),
    );
    if (si != true) return;
    await App.i.base.borrarRival(u);
    App.i.refrescar();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    if (r == null) return Pagina(titulo: u, child: const SizedBox());
    final h = r!['h2h_me'] as double?;
    return Pagina(
      titulo: u,
      acciones: [
        PopupMenuButton<VoidCallback>(
          tooltip: 'Más opciones',
          onSelected: (f) => f(),
          itemBuilder: (_) => [
            PopupMenuItem(value: _actualizar, child: const Text('Bajar partidas de nuevo')),
            PopupMenuItem(value: _sumarCuenta, child: const Text('Sumar otra cuenta (PGN)')),
            PopupMenuItem(
                value: () => canalNativo.invokeMethod('abrirEnlace', 'https://lichess.org/@/$u'),
                child: const Text('Ver en Lichess')),
            PopupMenuItem(value: _borrar, child: const Text('Quitar rival')),
          ],
        ),
      ],
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
        Row(children: [
          Expanded(child: Tarjeta(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Txt('Fuerza ${r!['speed']}', t: 14, suave: true), Cifra('${r!['rating']}', 'Lichess')]))),
          const SizedBox(width: 12),
          Expanded(child: Tarjeta(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Txt('Historial, tú primero', t: 14, suave: true),
            Cifra(h == null ? '–' : '${_puntos(h)}–${_puntos(r!['h2h_rival'] as double)}', '')]))),
        ]),
        Padding(padding: const EdgeInsets.only(top: 10), child: Txt('Árbol con ${r!['n_games']} partidas · ${r!['cuentas']}', t: 13, suave: true)),
        _accion(p, Icons.sports_esports, p.acento, 'Simular partida', 'Responde con sus jugadas reales y te avisa en qué momento sigue Stockfish a su nivel.', _jugar),
        _accion(p, Icons.gpp_bad_outlined, p.rojo, 'Puntos de quiebre', (r!['lecciones'] as int) > 0
            ? '${r!['lecciones']} lecciones listas: errores que repite y posiciones donde sufre.'
            : 'Stockfish busca los errores que repite y las posiciones donde rinde menos.', _castigar),
        _accion(p, Icons.account_tree_outlined, p.azul, 'Ver su árbol', 'Recorre sus primeras 15 jugadas y busca dónde rinde menos.', _verArbol),
        Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Txt('Tus líneas contra este rival', t: 18, fuerte: true),
            const SizedBox(height: 4),
            const Txt('Cuántas veces se las jugaron y cuánto rindió.', t: 13, suave: true),
            for (final x in ramas)
              if (_cursos[x.slug] case (final n, final s))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [
                    Expanded(child: Txt(x.nombre)),
                    Txt(n == 0 ? 'nunca' : '$n · rinde ${_pct(s, n)}', t: 14,
                        color: n >= 10 && s / n < .45 ? p.acento : null, suave: n == 0, fuerte: n > 0),
                  ]),
                ),
          ]),
        ),
        for (final (c, t) in const [('w', 'Con blancas'), ('b', 'Con negras')]) _aperturas(p, c, t),
      ]),
    );
  }

  Widget _accion(Tema p, IconData i, Color c, String a, String b, VoidCallback f) => Tarjeta(
        alTocar: f,
        child: Row(children: [
          Icon(i, color: c, size: 28), const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Txt(a, t: 16, fuerte: true), Txt(b, t: 14, suave: true)])),
        ]),
      );

  Widget _aperturas(Tema p, String color, String titulo) {
    final a = _ap.where((x) => x['color'] == color).toList();
    if (a.isEmpty) return const SizedBox();
    final total = a.fold(0, (s, x) => s + (x['n'] as int));
    final media = a.fold(0.0, (s, x) => s + (x['points'] as num)) / total;
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Txt(titulo, t: 18, fuerte: true)), Txt('rinde ${_pct(media, 1)}', t: 14, suave: true)]),
        for (final x in a.take(6))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Txt(x['opening'] as String), const SizedBox(height: 5), Barra((x['n'] as int) / total, color: p.azul, alto: 5)])),
              const SizedBox(width: 12),
              // Solo se señala como punto débil con partidas suficientes para no confundir azar y hábito.
              Etiqueta(_pct(x['points'] as num, x['n'] as int),
                  (x['n'] as int) >= 20 && (x['points'] as num) / (x['n'] as int) < media - .05 ? p.rojo : p.suave),
            ]),
          ),
        const SizedBox(height: 10),
        const Txt('En rojo, donde rinde claramente menos que su promedio.', t: 12, suave: true),
      ]),
    );
  }
}

/// Árbol navegable de las primeras 15 jugadas del rival.
class PantallaArbol extends StatefulWidget {
  const PantallaArbol(this.rival, this.yo, {super.key});
  final String rival;
  final Side yo;
  @override
  State<PantallaArbol> createState() => _PantallaArbolState();
}

class _PantallaArbolState extends State<PantallaArbol> {
  final _t = TableroControl();
  final _js = <String>[];
  List<Map<String, Object?>> _op = const [];

  @override
  void initState() {
    super.initState();
    _t.permitir(PlayerSide.both);
    _leer();
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  bool get _suyo => _t.pos.turn != widget.yo;

  Future<void> _leer() async {
    final n = _js.length;
    final o = await App.i.base.arbolRival(widget.rival, epdDe(_t.pos), turnoSuyo: _suyo);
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
    _leer();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    final total = _op.fold(0, (s, x) => s + (x['n'] as int));
    return Pagina(
      titulo: 'Árbol de ${widget.rival}',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: AspectRatio(
            aspectRatio: 1,
            child: Tablero(_t, lado: widget.yo, alJugar: _jugar, flechas: {
              for (final x in _op.take(3)) flecha(x['uci'] as String, (_suyo ? p.azul : p.acento).withValues(alpha: 1)),
            }),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 10), children: [
            Txt(_js.isEmpty ? 'Toca una jugada para avanzar.' : lineaSan(Chess.initial, _js), t: 14, suave: _js.isEmpty),
            const SizedBox(height: 8),
            Txt(total == 0 ? 'Sin partidas suyas en esta posición.' : '${_suyo ? 'Lo que juega ${widget.rival}' : 'Lo que le juegan'} · $total partidas', fuerte: true),
            for (final x in _op)
              InkWell(
                onTap: () => _jugar(x['uci'] as String),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(children: [
                    SizedBox(width: 62, child: Txt(san(_t.pos, x['uci'] as String), t: 16, fuerte: true)),
                    Expanded(child: Barra((x['n'] as int) / total, color: _suyo ? p.azul : p.acento)),
                    SizedBox(width: 52, child: Txt('  ${x['n']}', t: 13, suave: true)),
                    Etiqueta('rinde ${_pct(x['points'] as num, x['n'] as int)}',
                        (x['n'] as int) >= 5 && (x['points'] as num) / (x['n'] as int) < .45 ? p.rojo : p.suave),
                  ]),
                ),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
          child: Row(children: [
            Boton('Atrás', _js.isEmpty ? null : _atras, principal: false),
            const SizedBox(width: 10),
            Expanded(
              child: Boton('Preparar línea aquí', _js.length < 2 ? null : () => Navigator.push(context,
                  MaterialPageRoute<void>(builder: (_) => PantallaAnalisis(jugadas: [..._js], lado: widget.yo)))),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Partida contra el estilo del rival.
class PantallaPartida extends StatefulWidget {
  const PantallaPartida(this.rival, this.elo, this.yo, {super.key, this.rama, this.duelos = 0});
  final int duelos; // partidas suyas contra ti de las que sale su libro; 0 = usa las que jugó contra todos
  final Rama? rama; // si viene, la partida arranca en esa línea maestra
  final String rival;
  final int elo;
  final Side yo;
  @override
  State<PantallaPartida> createState() => _PantallaPartidaState();
}

class _PantallaPartidaState extends State<PantallaPartida> {
  final _t = TableroControl();
  late final _js = <String>[...?widget.rama?.inicio];
  late final _base = _js.length;
  final _azar = math.Random();
  String _estado = '';
  var _turno = 0;
  // Por cada jugada del bot (índice en _js): cuántas partidas la respaldan; negativo = de otros jugadores;
  // 0 = la eligió Stockfish.
  final _origen = <int, int>{};

  PlayerSide get _mio => widget.yo == Side.white ? PlayerSide.white : PlayerSide.black;
  bool get _miTurno => _t.pos.turn == widget.yo;

  @override
  void initState() {
    super.initState();
    if (_js.isNotEmpty) _t.poner(jugarTodas(_js), ultima: _js.last, quien: _mio, animar: false);
    _t.permitir(_mio);
    _base; // fija el punto de partida antes de la primera jugada
    if (_miTurno) {
      _estado = 'Tu turno.';
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _responder());
    }
  }

  @override
  void dispose() {
    _turno++;
    _t.dispose();
    super.dispose();
  }

  void _poner(String u) {
    _js.add(u);
    _t.poner(jugar(_t.pos, u), ultima: u, quien: _mio);
    App.i.tacto();
  }

  void _jugar(String u) {
    if (!_miTurno) return;
    _poner(u);
    _t.pos.isGameOver ? _terminar() : _responder();
  }

  Future<void> _responder() async {
    final yo = ++_turno;
    setState(() => _estado = '${widget.rival} piensa…');
    try {
      final r = await Future.wait([
        widget.rama == null
            ? App.i.evolucion.jugadaDelRival(widget.rival, widget.elo, _t.pos, _azar)
            : App.i.evolucion.jugadaDeRama(widget.elo, _t.pos, _azar),
        Future<(String, int)>.delayed(const Duration(milliseconds: 500), () => ('', 0)),
      ]);
      if (yo != _turno || !mounted) return;
      final (u, n) = r.first;
      _origen[_js.length] = n;
      _poner(u);
      if (_t.pos.isGameOver) return _terminar();
      setState(() => _estado = 'Tu turno.');
    } catch (e) {
      if (mounted) setState(() => _estado = 'El bot no respondió: $e');
    }
  }

  void _terminar() => setState(() {
        final g = _t.pos.outcome?.winner;
        _estado = g == null ? 'Tablas.' : (g == widget.yo ? 'Jaque mate. ¡Ganaste!' : 'Jaque mate. Ganó ${widget.rival}.');
      });

  void _deshacer() {
    _turno++;
    _js.removeLast();
    if (_js.isNotEmpty && (_js.length.isEven) != (widget.yo == Side.white)) _js.removeLast();
    _origen.removeWhere((i, _) => i >= _js.length);
    _t.poner(jugarTodas(_js), ultima: _js.lastOrNull, quien: _mio);
    if (_miTurno) {
      setState(() => _estado = 'Tu turno.');
    } else {
      _responder();
    }
  }

  /// Quién mueve las piezas de enfrente: el libro real o Stockfish, y desde cuándo.
  Widget _procedencia(BuildContext c) {
    final p = Tema.de(c), libro = widget.rama != null ? 'Así te responden' : widget.duelos > 0 ? 'Así te jugó' : 'Así juega contra otros';
    final claves = _origen.keys.toList()..sort();
    final o = _origen[claves.last]!, n = o.abs(), reales = _origen.values.where((x) => x != 0).length;
    // Primera jugada de la racha final de Stockfish: por transposición se puede volver al libro.
    var desde = claves.last;
    for (final k in claves.reversed) {
      if (_origen[k]! != 0) break;
      desde = k;
    }
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(n > 0 ? Icons.menu_book : Icons.memory, color: n > 0 ? p.acento : p.ambar),
          const SizedBox(width: 10),
          Expanded(
            child: Txt(n > 0 ? '${o < 0 ? 'Así responden otros jugadores' : libro} · $n ${n == 1 ? 'partida' : 'partidas'}'
                : 'Stockfish ${widget.elo.clamp(1320, 3190)} desde la jugada ${desde ~/ 2 + 1}',
                fuerte: true, color: n > 0 ? p.acento : p.ambar),
          ),
        ]),
        const SizedBox(height: 8),
        Barra(reales / _origen.length, color: p.acento),
        const SizedBox(height: 4),
        Txt('$reales de ${_origen.length} respuestas salieron de partidas reales', t: 12, suave: true),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Pagina(
        titulo: 'Contra ${widget.rival}',
        child: Column(children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: AspectRatio(aspectRatio: 1, child: Tablero(_t, lado: widget.yo, alJugar: _jugar))),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 10), children: [
              if (_origen.isNotEmpty) _procedencia(context),
              if (_origen.isEmpty && widget.rama == null)
                Txt(widget.duelos > 0
                    ? 'Copia las aperturas de sus ${widget.duelos} partidas contra ti. Al salir de ellas sigue Stockfish con fuerza ${widget.elo.clamp(1320, 3190)}.'
                    : 'No hay partidas suyas contra ti, así que usa las que jugó contra otros. Después sigue Stockfish con fuerza ${widget.elo.clamp(1320, 3190)}.', t: 14, suave: true),
              Txt(_estado, fuerte: true),
              const SizedBox(height: 8),
              Txt(lineaSan(Chess.initial, _js), t: 14, suave: true),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
            child: Row(children: [
              Boton('Deshacer', _js.length > _base + (widget.yo == Side.white && _base.isEven ? 0 : 1) ? _deshacer : null, principal: false),
              const SizedBox(width: 10),
              Expanded(
                child: Boton('Explicar la partida', _js.isEmpty ? null : () => Navigator.push(context,
                    MaterialPageRoute<void>(builder: (_) => PantallaRevision(
                        Partida('Contra ${widget.rival}', [..._js], lado: widget.yo))))),
              ),
            ]),
          ),
        ]),
      );
}
