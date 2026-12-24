import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../ejercicios.dart';
import '../plan.dart';
import '../tablero.dart';
import '../tema.dart';
import 'calculo.dart';

/// Empieza una tanda de ejercicios del grupo o motivo dado. Sin ninguno sale una mezcla y no se dice de qué trata.
Future<void> abrirTanda(BuildContext c, {Grupo? grupo, Motivo? motivo}) async {
  final nav = Navigator.of(c), col = await App.i.coleccion();
  final es = await App.i.base.tanda(col, grupo: grupo, tema: motivo);
  if (es.isEmpty) {
    if (c.mounted) aviso(c, 'Ya resolviste todos los de este tema.');
    return;
  }
  var i = 0;
  await nav.push(MaterialPageRoute<void>(builder: (_) => PantallaEjercicio(
      titulo: motivo?.nombre ?? grupo?.nombre ?? 'Mezcla', total: es.length,
      area: (motivo?.grupo ?? grupo) == Grupo.finales ? Area.finales : Area.tactica,
      siguiente: () async => i < es.length ? es[i++] : null,
      responder: (e, bien) => App.i.base.anotarEjercicio(e, acierto: bien))));
  App.i.refrescar();
}

/// Examen inicial: 12 ejercicios que se ajustan a cada respuesta.
Future<void> abrirExamen(BuildContext c) async {
  final nav = Navigator.of(c), dicho = int.tryParse(await App.i.base.meta('nivel_dicho') ?? '') ?? 1400;
  final x = Examen(App.i.base, await App.i.coleccion(), inicial: dicho);
  await nav.push(MaterialPageRoute<void>(builder: (_) => PantallaEjercicio(
      titulo: 'Examen inicial', total: Examen.total, examen: x, siguiente: x.siguiente,
      responder: (e, bien) async {
        await x.responder(e, bien);
        return null;
      })));
  App.i.refrescar();
}

class PantallaTactica extends StatefulWidget {
  const PantallaTactica({super.key});
  @override
  State<PantallaTactica> createState() => _PantallaTacticaState();
}

class _PantallaTacticaState extends State<PantallaTactica> {
  Map<Motivo, Nivel>? _n;
  int _repaso = 0;

  @override
  void initState() {
    super.initState();
    _leer();
  }

  Future<void> _leer() async {
    final n = await App.i.base.niveles(), r = await App.i.base.ejerciciosPendientes();
    if (mounted) {
      setState(() {
        _n = n;
        _repaso = r;
      });
    }
  }

  Future<void> _ir(Future<void> f) async {
    await f;
    _leer();
  }

  int? _medio(Grupo g) {
    final v = [for (final e in _n!.entries) if (e.key.grupo == g) e.value.rating];
    return v.isEmpty ? null : (v.reduce((a, b) => a + b) / v.length).round();
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), n = _n;
    if (n == null) return const Pagina(titulo: 'Táctica y finales', child: SizedBox());
    // Un punto flojo se señala con al menos 5 ejercicios del tema: antes es casualidad.
    final medidos = n.entries.where((e) => e.value.n >= 5).toList()..sort((a, b) => a.value.rating.compareTo(b.value.rating));
    final flojo = medidos.length < 3 ? null : medidos.first.key;
    return Pagina(
      titulo: 'Táctica y finales',
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
        if (n.isEmpty)
          Tarjeta(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Txt('Primero, un diagnóstico', t: 20, fuerte: true),
              const SizedBox(height: 4),
              const Txt('Son 12 ejercicios: 8 de táctica y 4 de finales. Se ponen más difíciles o más fáciles según respondas, para empezar a tu nivel.', suave: true),
              const SizedBox(height: 14),
              Boton('Hacer el examen', () => _ir(abrirExamen(context))),
              const SizedBox(height: 8),
              Boton('Saltarlo', () => _ir(abrirTanda(context, grupo: Grupo.tactica)), principal: false),
            ]),
          )
        else
          for (final g in Grupo.values)
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [Expanded(child: Txt(g.nombre, t: 20, fuerte: true)), Txt('Nivel ${_medio(g) ?? 1500}', fuerte: true, color: p.primario)]),
                const SizedBox(height: 12),
                Boton('Entrenar ${g.nombre.toLowerCase()}', () => _ir(abrirTanda(context, grupo: g))),
              ]),
            ),
        if (n.isNotEmpty)
          Tarjeta(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Txt('Como en una partida', t: 20, fuerte: true),
              const SizedBox(height: 4),
              const Txt('Nadie te avisa qué hay en la posición. Mezcla todos los temas, o calcula la línea entera sin tocar las piezas.', suave: true),
              const SizedBox(height: 12),
              Boton('Mezcla sin pistas del tema', () => _ir(abrirTanda(context))),
              const SizedBox(height: 8),
              Boton('Calcula sin mover', () => _ir(abrirCalculo(context)), principal: false),
            ]),
          ),
        if (_repaso > 0)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Txt('$_repaso ${_repaso == 1 ? 'ejercicio fallado vuelve' : 'ejercicios fallados vuelven'} hoy en tus tandas.', t: 14, color: p.ambar)),
        for (final g in Grupo.values) ...[
          const SizedBox(height: 18),
          Txt('${g.nombre} por tema', t: 20, fuerte: true),
          for (final m in Motivo.values.where((m) => m.grupo == g))
            Tarjeta(
              alTocar: () => _ir(abrirTanda(context, motivo: m)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Txt(m.nombre, fuerte: true)),
                  if (m == flojo) ...[Etiqueta('Tu punto flojo', p.rojo), const SizedBox(width: 8)],
                  if (n[m] case final Nivel v) Txt('${v.rating}', fuerte: true),
                ]),
                const SizedBox(height: 2),
                Txt(m.idea, t: 13, suave: true),
              ]),
            ),
        ],
        const SizedBox(height: 14),
        const Txt('Ejercicios de la base abierta de Lichess. El nivel es para elegirte ejercicios: no equivale a tu Elo de partidas.', t: 12, suave: true),
      ]),
    );
  }
}

enum _Fase { mostrando, jugando, resuelto, fin }

/// Resuelve ejercicios uno tras otro. [responder] anota cada resultado y devuelve el nivel nuevo, si cambia.
class PantallaEjercicio extends StatefulWidget {
  const PantallaEjercicio({super.key, required this.titulo, required this.total, required this.siguiente, required this.responder, this.examen, this.area = Area.tactica});
  final String titulo;
  final int total;
  final Future<Ejercicio?> Function() siguiente;
  final Future<int?> Function(Ejercicio, bool) responder;
  final Examen? examen;
  final Area area; // a qué cuenta en el plan de la semana
  @override
  State<PantallaEjercicio> createState() => _PantallaEjercicioState();
}

class _PantallaEjercicioState extends State<PantallaEjercicio> {
  final _t = TableroControl();
  Ejercicio? _e;
  late Position _pos; // la posición que toca resolver ahora
  var _fase = _Fase.mostrando;
  var _k = 1, _hechos = 0, _aciertos = 0, _fallos = 0, _turno = 0;
  bool _limpio = true, _pista = false, _guardado = false;
  int? _nivel;
  String _mensaje = '';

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
  PlayerSide get _mio => _lado == Side.white ? PlayerSide.white : PlayerSide.black;

  /// Pausa que se cancela si la persona pasó a otra cosa.
  Future<bool> _espera(int ms, int turno) async {
    await Future<void>.delayed(Duration(milliseconds: ms));
    return mounted && turno == _turno;
  }

  Future<void> _seguir() async {
    final turno = ++_turno, e = await widget.siguiente();
    if (!mounted || turno != _turno) return;
    if (e == null) {
      if (_hechos > 0) {
        await App.i.base.cerrarSesion();
        await App.i.base.anotarActividad(widget.area);
      }
      if (mounted) setState(() => _fase = _Fase.fin);
      return;
    }
    setState(() {
      _e = e;
      _fase = _Fase.mostrando;
      _k = 1;
      _fallos = 0;
      _limpio = true;
      _pista = _guardado = false;
      _nivel = null;
      _mensaje = '';
    });
    _t.poner(e.antes, quien: PlayerSide.none, animar: false);
    if (!await _espera(700, turno)) return;
    _pos = jugar(e.antes, e.jugadas.first);
    _t.poner(_pos, ultima: e.jugadas.first, quien: _mio);
    setState(() => _fase = _Fase.jugando);
  }

  Future<void> _jugar(String uci) async {
    if (_fase != _Fase.jugando) return;
    final e = _e!, turno = _turno;
    _t.poner(jugar(_pos, uci), ultima: uci, quien: PlayerSide.none);
    if (!resuelve(_pos, uci, e.jugadas[_k])) {
      App.i.tacto(fuerte: true);
      _limpio = false;
      _fallos++;
      if (_fallos >= 2) return _mostrarSolucion('${san(_pos, uci)} tampoco.');
      setState(() {
        _fase = _Fase.mostrando;
        _mensaje = '${san(_pos, uci)} no es la mejor. Te queda un intento.';
      });
      _anotar(false);
      if (!await _espera(900, turno)) return;
      _t.poner(_pos, ultima: e.jugadas[_k - 1], quien: _mio);
      setState(() => _fase = _Fase.jugando);
      return;
    }
    App.i.tacto();
    _pos = _t.pos;
    if (_k + 1 >= e.jugadas.length || _pos.isCheckmate) {
      await _anotar(_limpio);
      if (mounted && turno == _turno) setState(() => _fase = _Fase.resuelto);
      return;
    }
    setState(() {
      _fase = _Fase.mostrando;
      _pista = false;
      _mensaje = 'Bien. Sigue.';
    });
    if (!await _espera(550, turno)) return;
    final r = e.jugadas[_k + 1];
    _pos = jugar(_pos, r);
    _t.poner(_pos, ultima: r, quien: _mio);
    _k += 2;
    setState(() => _fase = _Fase.jugando);
  }

  Future<void> _anotar(bool bien) async {
    if (_guardado) return;
    _guardado = true;
    _hechos++;
    if (bien) _aciertos++;
    final n = await widget.responder(_e!, bien);
    if (mounted) setState(() => _nivel = n);
  }

  Future<void> _mostrarSolucion([String texto = '']) async {
    final turno = ++_turno, e = _e!;
    _limpio = false;
    setState(() {
      _fase = _Fase.resuelto;
      _mensaje = texto;
    });
    await _anotar(false);
    await _repetir(turno, e, _k);
  }

  /// Vuelve a jugar la línea en el tablero desde la jugada [k].
  Future<void> _repetir(int turno, Ejercicio e, int k) async {
    _t.poner(jugarTodas(e.jugadas.take(k), e.antes), ultima: e.jugadas[k - 1], quien: PlayerSide.none);
    for (final u in e.jugadas.skip(k)) {
      if (!await _espera(800, turno)) return;
      _t.jugada(u);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), e = _e;
    if (_fase == _Fase.fin) return _final(p);
    final listo = _fase == _Fase.resuelto;
    return Pagina(
      titulo: widget.titulo,
      child: e == null ? const SizedBox() : Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), child: Barra(_hechos / widget.total)),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Txt(listo ? (_limpio ? '¡Resuelto!' : 'Vuelve mañana para repasarlo') : 'Juegan ${_lado == Side.white ? 'blancas' : 'negras'}. Encuentra lo mejor.',
                  t: 20, fuerte: true, color: listo ? (_limpio ? p.acento : p.ambar) : null),
              const SizedBox(height: 10),
              AspectRatio(
                aspectRatio: 1,
                child: Tablero(_t, lado: _lado, alJugar: _jugar, flechas: {
                  if (_pista && _fase == _Fase.jugando)
                    Circle(color: p.ambar.withValues(alpha: .8), orig: NormalMove.fromUci(e.jugadas[_k]).from),
                }),
              ),
              if (_mensaje.isNotEmpty && !(listo && _limpio)) Padding(padding: const EdgeInsets.only(top: 12), child: Txt(_mensaje, color: p.ambar)),
              if (listo)
                Tarjeta(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Txt(e.tema.nombre, t: 17, fuerte: true), const SizedBox(height: 4),
                    Txt(e.tema.idea), const SizedBox(height: 8),
                    Txt(lineaSan(jugar(e.antes, e.jugadas.first), e.jugadas.skip(1)), t: 14, suave: true),
                    const SizedBox(height: 4),
                    Txt('Dificultad ${e.rating}${_nivel == null ? '' : ' · tu nivel aquí: $_nivel'}', t: 13, suave: true),
                    const SizedBox(height: 10),
                    Boton('Ver la solución', () => _repetir(++_turno, e, 1), principal: false, icono: Icons.play_arrow),
                  ]),
                ),
              const SizedBox(height: 16),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
          child: listo
              ? SizedBox(width: double.infinity, child: Boton('Continuar', _seguir))
              : Row(children: [
                  Expanded(
                    child: Boton('Pista', _fase == _Fase.jugando && !_pista ? () {
                      _limpio = false;
                      setState(() => _pista = true);
                    } : null, principal: false, icono: Icons.lightbulb_outline),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Boton('No la veo', _fase == _Fase.jugando ? _mostrarSolucion : null, principal: false)),
                ]),
        ),
      ]),
    );
  }

  Widget _final(Tema p) {
    final x = widget.examen;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            const Spacer(),
            const Logo(t: 84), const SizedBox(height: 20),
            Txt(x == null ? 'Tanda terminada' : 'Ya sé por dónde empezar', t: 26, fuerte: true, centro: true),
            const SizedBox(height: 6),
            Txt('$_aciertos de $_hechos a la primera.${_aciertos < _hechos ? ' Los demás vuelven mañana.' : ''}', suave: true, centro: true),
            if (x != null) ...[
              const SizedBox(height: 18),
              Row(children: [
                for (final g in Grupo.values)
                  Expanded(child: Tarjeta(child: Column(children: [Txt('${x.nivel[g]}', t: 26, fuerte: true), Txt(g.nombre, t: 13, suave: true)]))),
              ]),
              const SizedBox(height: 10),
              const Txt('Es un punto de partida: se afina con cada ejercicio.', t: 14, suave: true, centro: true),
            ],
            const Spacer(),
            SizedBox(width: double.infinity, child: Boton('Listo', () => Navigator.pop(context))),
          ]),
        ),
      ),
    );
  }
}
