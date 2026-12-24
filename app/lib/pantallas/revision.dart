import 'dart:async';
import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../lichess.dart';
import '../pensar.dart';
import '../plan.dart';
import '../revision.dart';
import '../tablero.dart';
import '../tema.dart';
import 'analisis.dart';
import 'inicio.dart' show conAvance;
import 'libro.dart';

/// Un toque: trae de Lichess lo último que jugaste y lo abre explicado.
Future<void> analizarUltima(BuildContext c) async {
  final nav = Navigator.of(c);
  final yo = await App.i.base.meta('lichess_user') ?? 'Tatancho';
  if (!c.mounted) return;
  final r = await conAvance(c, (a) {
    a('Trayendo tu última partida', null);
    return App.i.evolucion.misPartidas(App.i.api, max: 1, cortas: true, completas: true);
  });
  if (r == null || !nav.mounted) return; // el aviso de error ya se mostró
  if (r.isEmpty) {
    if (c.mounted) aviso(c, App.i.local ? 'Primero juega una partida: la analizamos juntos.' : 'Tu última partida no es de ajedrez estándar. Elige otra en el Laboratorio.');
    return;
  }
  nav.push(MaterialPageRoute<void>(builder: (_) => PantallaRevision(Partida.deLichess(r.first, yo))));
}

/// Elegir qué partida explicar: una tuya reciente, un enlace de Lichess o un PGN pegado.
class ElegirPartida extends StatefulWidget {
  const ElegirPartida({super.key});
  @override
  State<ElegirPartida> createState() => _ElegirPartidaState();
}

class _ElegirPartidaState extends State<ElegirPartida> {
  final _texto = TextEditingController();
  List<PartidaLichess>? _recientes;
  String _yo = 'Tatancho';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _traer());
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  void _abrir(Partida p) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PantallaRevision(p)));

  Future<void> _traer() async {
    final u = await App.i.base.meta('lichess_user');
    if (!mounted) return;
    if (u != null) setState(() => _yo = u);
    final r = await conAvance(context, (a) {
      a('Buscando tus partidas', null);
      return App.i.evolucion.misPartidas(App.i.api, max: 20, cortas: true, completas: true);
    });
    if (r != null && mounted) setState(() => _recientes = r);
  }

  Future<void> _leer() async {
    final t = _texto.text.trim();
    if (t.isEmpty) return aviso(context, 'Pega un enlace de Lichess o el PGN de la partida.');
    FocusScope.of(context).unfocus();
    try {
      final id = Partida.idDeEnlace(t);
      if (id == null) return _abrir(Partida.dePgn(t, _yo));
      final g = await conAvance(context, (a) {
        a('Trayendo la partida', null);
        return App.i.api.partida(id);
      });
      if (g != null && mounted) _abrir(Partida.deLichess(g, _yo));
    } on FormatException catch (e) {
      if (mounted) aviso(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    return Pagina(
      titulo: 'Analizar una partida',
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
        Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Txt('Tus partidas recientes', t: 18, fuerte: true),
            const SizedBox(height: 4),
            Txt('Las últimas 20 de $_yo. El análisis corre en el celular, sin internet.', t: 14, suave: true),
            const SizedBox(height: 12),
            Boton(_recientes == null ? 'Traer mis últimas 20' : 'Volver a buscar', _traer,
                icono: Icons.cloud_download_outlined, principal: _recientes == null),
          ]),
        ),
        if (_recientes != null && _recientes!.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Txt('No hay partidas para mostrar.', suave: true)),
        for (final g in _recientes ?? const <PartidaLichess>[]) _fila(p, g),
        Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Txt('Otra partida', t: 18, fuerte: true),
            const SizedBox(height: 4),
            const Txt('Pega el enlace de una partida de Lichess o su PGN, venga de donde venga.', t: 14, suave: true),
            const SizedBox(height: 12),
            TextField(
              controller: _texto, minLines: 2, maxLines: 5, autocorrect: false,
              decoration: InputDecoration(
                  hintText: 'lichess.org/… o 1.e4 e5 2.Nf3…', filled: true, fillColor: p.tarjetaAlt,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none)),
            ),
            const SizedBox(height: 12),
            Boton('Analizar', _leer),
          ]),
        ),
      ]),
    );
  }

  Widget _fila(Tema p, PartidaLichess g) {
    final x = g.puntos(_yo), blancas = g.esBlancas(_yo);
    final f = g.fecha.toLocal();
    return Tarjeta(
      relleno: 14,
      alTocar: () => _abrir(Partida.deLichess(g, _yo)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Txt('Contra ${blancas ? g.negras : g.blancas}', fuerte: true),
            Txt('${blancas ? 'Blancas' : 'Negras'} · ${(g.sans.length + 1) ~/ 2} jugadas · ${f.day}/${f.month} · ${familia(g.apertura).$2}', t: 13, suave: true),
          ]),
        ),
        const SizedBox(width: 8),
        Etiqueta(x == 1 ? 'Ganaste' : x == 0 ? 'Perdiste' : 'Tablas', x == 1 ? p.acento : x == 0 ? p.rojo : p.suave),
      ]),
    );
  }
}

Color colorDe(Clase c, Tema p) => switch (c) {
      Clase.gambito => p.violeta, Clase.mejor || Clase.buena => p.acento,
      Clase.imprecision => p.ambar, _ => p.rojo,
    };

const msRapido = 300, msProfundo = 3000, msMomento = 10000;

/// Lo ya analizado de una partida. Vive mientras la app esté abierta: volver a entrar no repite trabajo.
class _Memoria {
  final hechas = <Revisada>[];
  int afinadas = 0;
  bool preguntado = false;
  (int, Pensamiento)? dicho; // jugada señalada y qué pasó ahí
}

final _memorias = <String, _Memoria>{};

/// La partida jugada tras jugada: tablero, gráfica de ventaja y la explicación de cada una.
class PantallaRevision extends StatefulWidget {
  const PantallaRevision(this.partida, {super.key, this.analisis});
  final Partida partida;
  final Stream<Revisada> Function(int ms, int desde)? analisis; // las pruebas lo dan hecho
  @override
  State<PantallaRevision> createState() => _PantallaRevisionState();
}

class _PantallaRevisionState extends State<PantallaRevision> {
  final _t = TableroControl();
  late final _m = widget.analisis != null ? _Memoria()
      : _memorias.putIfAbsent('${widget.partida.lado} ${_js.join(' ')}', _Memoria.new);
  List<Revisada> get _hechas => _m.hechas;
  StreamSubscription<Revisada>? _trabajo;
  late Side _lado = widget.partida.lado ?? Side.white;
  int _n = 0; // jugadas mostradas; 0 es la posición inicial
  bool _verMejor = false;
  String? _fallo;

  /// Mientras la persona piensa, Stockfish trabaja pero no se muestra nada suyo.
  late bool _pensando = App.i.preguntar && widget.partida.lado != null && _js.length >= 20 && !_m.preguntado;
  bool _eligiendo = false; // ya señaló la jugada y dice qué pasó

  List<String> get _js => widget.partida.jugadas;
  bool get _lista => _hechas.length == _js.length;
  bool get _completa => _lista && _m.afinadas >= _js.length;
  /// La jugada que más cambió la partida, de cualquiera de los dos.
  Revisada? get _giro => _hechas.where((r) => r.clase.mala).fold(null, (a, r) => a == null || r.cede > a.cede ? r : a);
  Revisada? get _r => _n > 0 && _n <= _hechas.length ? _hechas[_n - 1] : null;

  @override
  void initState() {
    super.initState();
    _analizar();
  }

  /// Primero una pasada rápida, para leer de una vez; después cada jugada se afina con 3 segundos y los momentos
  /// críticos con 10.
  void _analizar() {
    _trabajo?.cancel().ignore();
    _fallo = null;
    pantallaDespierta(!_completa);
    if (_completa) return;
    final afinar = _lista, desde = afinar ? _m.afinadas : _hechas.length;
    final ms = afinar ? msProfundo : msRapido;
    _trabajo = (widget.analisis?.call(ms, desde) ??
            revisar(App.i.motor, _js, yo: widget.partida.lado, base: App.i.base, ms: ms, msCritico: afinar ? msMomento : null, desde: desde))
        .listen(
      (r) => setState(() {
        if (!afinar) return _hechas.add(r);
        _hechas[r.indice] = r;
        _m.afinadas = r.indice + 1;
        if (_verMejor && r.indice == _n - 1 && r.uci == r.mejor) _alternar();
      }),
      onError: (Object e) {
        pantallaDespierta(false);
        setState(() => _fallo = '$e');
      },
      onDone: () {
        if (!afinar) {
          _guardarMomento();
          if (widget.partida.lado != null && widget.analisis == null) {
            App.i.base.anotarActividad(Area.partidas).then((_) => App.i.refrescar()).ignore();
          }
        }
        setState(_analizar);
      },
      cancelOnError: true,
    );
  }

  /// Se guarda cuando hay con qué comparar: lo dicho y la primera lectura completa.
  void _guardarMomento() {
    if (_m.dicho case (final int n, final Pensamiento x) when _lista && widget.analisis == null) {
      final g = _giro;
      if (g != null) App.i.base.anotarMomento('${widget.partida.lado!.name} ${_js.join(' ')}', n, x, g.indice + 1).ignore();
    }
  }

  void _responder([Pensamiento? x]) {
    _m.preguntado = true;
    if (x != null) _m.dicho = (_n, x);
    _guardarMomento();
    setState(() => _pensando = false);
    _ir(0);
  }

  /// Suelta el motor ya mismo; lo analizado queda guardado y se retoma donde iba.
  void _pausar() {
    _trabajo?.cancel().ignore();
    _trabajo = null;
    if (widget.analisis == null) App.i.motor.detener();
    pantallaDespierta(false);
  }

  Future<void> _probar() async {
    _pausar();
    await Navigator.push(context, MaterialPageRoute<void>(
        builder: (_) => PantallaAnalisis(jugadas: _js.sublist(0, _verMejor ? _n - 1 : _n), lado: _lado)));
    if (mounted) setState(_analizar);
  }

  /// Desde la posición que se ve, con tu bando en esta partida.
  Future<void> _libro() async {
    _pausar();
    await mejorarLibro(context, _js.sublist(0, _verMejor ? _n - 1 : _n), widget.partida.lado ?? _lado);
    if (mounted) setState(_analizar);
  }

  @override
  void dispose() {
    _pausar();
    _t.dispose();
    super.dispose();
  }

  void _ir(int n) {
    if (n < 0 || n > _js.length) return;
    App.i.tacto();
    setState(() {
      _n = n;
      _verMejor = false;
      _t.poner(jugarTodas(_js.take(n)), ultima: n > 0 ? _js[n - 1] : null);
    });
  }

  void _alternar() => setState(() {
        _verMejor = !_verMejor;
        final r = _r!;
        _verMejor ? _t.poner(r.antes) : _t.poner(jugar(r.antes, r.uci), ultima: r.uci);
      });

  /// Próximo momento clave: errores tuyos, o de cualquiera si la partida no es tuya.
  int? get _siguiente {
    final yo = widget.partida.lado;
    for (final r in _hechas.skip(_n)) {
      if (r.clase.index >= Clase.error.index && (yo == null || r.antes.turn == yo)) return r.indice + 1;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_pensando) return _pregunta(context);
    final p = Tema.de(context), r = _r, sig = _siguiente;
    return Pagina(
      titulo: widget.partida.titulo,
      acciones: [
        IconButton(
            tooltip: 'Girar tablero',
            onPressed: () => setState(() => _lado = _lado.opposite),
            icon: Icon(Icons.swap_vert, color: p.texto)),
      ],
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(children: [
            AspectRatio(
              aspectRatio: 1,
              child: Tablero(_t, lado: _lado,
                  flechas: {
                    if (r != null && _verMejor) flecha(r.mejor, p.acento),
                    if (r != null && !_verMejor && r.clase.mala && r.replica != null) flecha(r.replica!, p.rojo),
                  },
                  marcas: {
                    if (r != null && !_verMejor)
                      NormalMove.fromUci(r.uci).to: Annotation(symbol: r.clase.signo, color: colorDe(r.clase, p)),
                  }),
            ),
            const SizedBox(height: 8),
            _Grafica(_hechas, _m.afinadas, _js.length, _n, _lado, _ir),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), children: [
            if (_fallo != null)
              Tarjeta(child: Column(children: [
                Txt('Stockfish se detuvo: $_fallo'), const SizedBox(height: 10),
                Boton('Reintentar', () => setState(_analizar)),
              ]))
            else if (!_completa) ...[
              const SizedBox(height: 8),
              Txt(
                  _lista
                      ? 'Afinando a fondo: jugada ${_m.afinadas ~/ 2 + 1} de ${(_js.length + 1) ~/ 2}. Ya puedes leer.'
                      : 'Primera lectura: va en la jugada ${_hechas.length ~/ 2 + 1} de ${(_js.length + 1) ~/ 2}',
                  t: 12, suave: true),
              const SizedBox(height: 4),
              Barra((_lista ? _m.afinadas : _hechas.length) / _js.length),
            ],
            if (_n == 0) ...[
              if (_m.dicho case (final int n, final Pensamiento x)) _comparacion(p, n, x),
              _resumen(p),
            ] else if (r != null) _explicacion(p, r) else if (_fallo == null)
              const Tarjeta(child: Txt('Stockfish todavía no llega a esta jugada.', suave: true)),
            const SizedBox(height: 12),
            Wrap(spacing: 4, runSpacing: 4, children: [for (var i = 0; i < _js.length; i++) _ficha(p, i)]),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 18, 14),
          child: Row(children: [
            IconButton(tooltip: 'Jugada anterior', iconSize: 32, onPressed: _n > 0 ? () => _ir(_n - 1) : null, icon: const Icon(Icons.chevron_left)),
            IconButton(tooltip: 'Jugada siguiente', iconSize: 32, onPressed: _n < _js.length ? () => _ir(_n + 1) : null, icon: const Icon(Icons.chevron_right)),
            const SizedBox(width: 6),
            Expanded(child: Boton(sig == null ? (_completa ? 'Sin más errores' : 'Buscando errores…')
                : widget.partida.lado == null ? 'Siguiente error' : 'Mi siguiente error', sig == null ? null : () => _ir(sig))),
          ]),
        ),
      ]),
    );
  }

  String _nombreDe(int n) => '${(n - 1) ~/ 2 + 1}${n.isOdd ? '.' : '...'}${san(jugarTodas(_js.take(n - 1)), _js[n - 1])}';

  Widget _pregunta(BuildContext context) {
    final p = Tema.de(context);
    return Pagina(
      titulo: widget.partida.titulo,
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: AspectRatio(aspectRatio: 1, child: Tablero(_t, lado: _lado))),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), children: [
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Txt('Antes de ver a Stockfish', t: 13, suave: true),
                Txt(_eligiendo ? '¿Qué te pasó en ${_nombreDe(_n)}?' : '¿En qué jugada cambió la partida?', t: 20, fuerte: true),
                const SizedBox(height: 8),
                if (_eligiendo)
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final x in Pensamiento.values) Boton(x.nombre, () => _responder(x), principal: false),
                    TextButton(onPressed: () => setState(() => _eligiendo = false), child: const Txt('Elegir otra jugada')),
                  ])
                else
                  const Txt('Recórrela con las flechas y detente donde creas que se decidió. Luego comparas con Stockfish.', suave: true),
              ]),
            ),
            if (!_eligiendo) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 4, runSpacing: 4, children: [for (var i = 0; i < _js.length; i++) _ficha(p, i, oculta: true)]),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 18, 14),
          child: _eligiendo ? const SizedBox(height: 48) : Row(children: [
            IconButton(tooltip: 'Jugada anterior', iconSize: 32, onPressed: _n > 0 ? () => _ir(_n - 1) : null, icon: const Icon(Icons.chevron_left)),
            IconButton(tooltip: 'Jugada siguiente', iconSize: 32, onPressed: _n < _js.length ? () => _ir(_n + 1) : null, icon: const Icon(Icons.chevron_right)),
            const SizedBox(width: 6),
            Expanded(child: _n == 0 ? Boton('Ver el análisis', _responder, principal: false) : Boton('Fue aquí', () => setState(() => _eligiendo = true))),
          ]),
        ),
      ]),
    );
  }

  /// Lo que señaló la persona frente a lo que vio Stockfish.
  Widget _comparacion(Tema p, int n, Pensamiento x) {
    final g = _giro, bien = g != null && acertoMomento(n, g.indice + 1);
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Txt(!_lista ? 'Comparando con Stockfish…' : g == null ? 'No hubo un giro claro' : bien ? 'Viste el momento clave' : 'El giro fue en otra jugada',
            t: 18, fuerte: true, color: !_lista || g == null ? null : bien ? p.acento : p.ambar),
        const SizedBox(height: 6),
        Txt('Señalaste ${_nombreDe(n)}: «${x.nombre.toLowerCase()}».'
            '${!_lista || g == null || g.indice + 1 == n ? '' : ' Stockfish ve el mayor cambio en ${_nombreDe(g.indice + 1)}.'}'),
        const SizedBox(height: 6),
        Txt(x.consejo, t: 14, suave: true),
        const SizedBox(height: 10),
        Boton('Ver ${_nombreDe(n)}', () => _ir(n), principal: false),
      ]),
    );
  }

  Widget _explicacion(Tema p, Revisada r) => Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Txt('${r.indice ~/ 2 + 1}${r.indice.isEven ? '.' : '...'}${san(r.antes, r.uci)}', t: 20, fuerte: true),
            ),
            Etiqueta(r.clase.nombre, colorDe(r.clase, p)),
          ]),
          // Al ver la mejor jugada solo queda lo suyo, para que los botones no salgan de la pantalla.
          if (r.enLibro) const Padding(padding: EdgeInsets.only(top: 4), child: Txt('Esta posición está en tu libro de aperturas.', t: 12, suave: true))
          else if (r.critica) const Padding(padding: EdgeInsets.only(top: 4), child: Txt('Momento crítico: Stockfish lo pensó 10 segundos.', t: 12, suave: true)),
          for (final s in r.texto.where((s) => !_verMejor || s.startsWith('Mejor era'))) Padding(padding: const EdgeInsets.only(top: 8), child: Txt(s)),
          if (_verMejor) ...[
            const SizedBox(height: 8),
            Txt('Línea de Stockfish: ${lineaSan(r.antes, r.lineaMejor.take(6))}', color: p.acento),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (r.uci != r.mejor)
              Boton(_verMejor ? 'Volver a la partida' : 'Ver ${san(r.antes, r.mejor)}', _alternar, principal: false),
            Boton('Probar desde aquí', _probar, principal: false),
            Boton('Mejorar libro de aperturas', _libro, principal: false, icono: Icons.menu_book),
          ]),
        ]),
      );

  /// Balance de la partida: qué falló cada bando y dónde cambió todo.
  Widget _resumen(Tema p) {
    final yo = widget.partida.lado;
    int cuenta(Side s, Clase c) => _hechas.where((r) => r.antes.turn == s && r.clase == c).length;
    final giro = _giro;
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Txt(_lista ? 'Así fue la partida ${widget.partida.resultado}' : 'Empieza con la flecha derecha', t: 18, fuerte: true),
        const SizedBox(height: 8),
        for (final s in [_lado, _lado.opposite])
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(child: Txt(yo == null ? (s == Side.white ? 'Blancas' : 'Negras') : s == yo ? 'Tú' : 'Rival')),
              for (final c in const [Clase.imprecision, Clase.error, Clase.grave]) ...[
                const SizedBox(width: 6), Etiqueta('${c.signo} ${cuenta(s, c)}', colorDe(c, p)),
              ],
            ]),
          ),
        const Txt('?! imprecisión · ? error · ?? error grave', t: 12, suave: true),
        if (_lista && giro != null) ...[
          const SizedBox(height: 10),
          Txt('La jugada que más cambió la partida fue ${giro.indice ~/ 2 + 1}${giro.indice.isEven ? '.' : '...'}${san(giro.antes, giro.uci)}.'),
          const SizedBox(height: 10),
          Boton('Ver ese momento', () => _ir(giro.indice + 1), principal: false),
        ],
      ]),
    );
  }

  Widget _ficha(Tema p, int i, {bool oculta = false}) {
    final r = !oculta && i < _hechas.length ? _hechas[i] : null, activa = i == _n - 1;
    final antes = r?.antes ?? jugarTodas(_js.take(i));
    return InkWell(
      onTap: () => _ir(i + 1),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(color: activa ? p.primario.withValues(alpha: .25) : null, borderRadius: BorderRadius.circular(10)),
        child: Txt('${i.isEven ? '${i ~/ 2 + 1}.' : ''}${san(antes, _js[i])}${r != null && r.clase.mala ? r.clase.signo : ''}',
            t: 14, fuerte: activa, suave: r == null && !oculta, color: r != null && (r.clase.mala || r.clase == Clase.gambito) ? colorDe(r.clase, p) : null),
      ),
    );
  }
}

/// Ventaja a lo largo de la partida, vista desde abajo del tablero. Se toca para saltar a una jugada.
class _Grafica extends StatelessWidget {
  const _Grafica(this.r, this.afinadas, this.total, this.n, this.lado, this.ir);
  final List<Revisada> r;
  final int afinadas, total, n;
  final Side lado;
  final void Function(int) ir;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, c) => Semantics(
          label: 'Gráfica de ventaja',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => ir((d.localPosition.dx / c.maxWidth * total).round().clamp(0, total)),
            child: CustomPaint(size: Size(c.maxWidth, 48), painter: _Trazo(this, Tema.de(context), r.length + afinadas)),
          ),
        ),
      );
}

class _Trazo extends CustomPainter {
  _Trazo(this.g, this.p, this.hechas);
  final _Grafica g;
  final Tema p;
  final int hechas;

  @override
  void paint(Canvas c, Size s) {
    c.clipRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(12)));
    c.drawRect(Offset.zero & s, Paint()..color = p.tarjetaAlt);
    double x(int i) => s.width * i / math.max(1, g.total);
    double y(int cp) => s.height * (1 - victoria(g.lado == Side.white ? cp : -cp) / 100);
    if (g.r.isNotEmpty) {
      final linea = Path()..moveTo(0, y(20));
      for (final r in g.r) {
        linea.lineTo(x(r.indice + 1), y(r.cp));
      }
      final area = Path.from(linea)..lineTo(x(g.r.length), s.height)..lineTo(0, s.height)..close();
      c.drawPath(area, Paint()..color = p.primario.withValues(alpha: .28));
      c.drawPath(linea, Paint()..color = p.primario..style = PaintingStyle.stroke..strokeWidth = 2);
      for (final r in g.r.where((r) => r.clase.index >= Clase.error.index)) {
        c.drawCircle(Offset(x(r.indice + 1), y(r.cp).clamp(4, s.height - 4)), 3, Paint()..color = p.rojo);
      }
    }
    c.drawLine(Offset(0, s.height / 2), Offset(s.width, s.height / 2), Paint()..color = p.suave.withValues(alpha: .4));
    c.drawLine(Offset(x(g.n), 0), Offset(x(g.n), s.height), Paint()..color = p.texto..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_Trazo o) => o.hechas != hechas || o.g.n != g.n || o.g.lado != g.lado || o.p != p;
}
