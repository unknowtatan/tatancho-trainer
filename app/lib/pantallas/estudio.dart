import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../errores.dart';
import '../lichess.dart';
import '../motor.dart';
import '../pensar.dart';
import '../ventajas.dart';
import '../tema.dart';
import 'inicio.dart' show conAvance;
import '../ejercicios.dart';
import 'leccion.dart';
import 'tactica.dart';
import 'ventaja.dart';

String _uno(double x) => x.toStringAsFixed(1).replaceFirst('.', ',');
int _pc(int a, int b) => b == 0 ? 0 : (100 * a / b).round();

/// Tus errores: estudia las partidas nuevas, dice qué se repite y entrena con ellas.
class PantallaEstudio extends StatefulWidget {
  const PantallaEstudio({super.key});
  @override
  State<PantallaEstudio> createState() => _PantallaEstudioState();
}

class _PantallaEstudioState extends State<PantallaEstudio> {
  Diagnostico? _d;
  int _lecciones = 0, _hoy = 0;
  (int, int, Pensamiento?) _momentos = (0, 0, null);
  List<Ventaja> _porGanar = const [];
  int _conVentaja = 0;
  bool _activo = false, _parar = false;
  String _texto = '';
  double? _fraccion;

  @override
  void initState() {
    super.initState();
    _leer();
  }

  @override
  void dispose() {
    _pausar();
    super.dispose();
  }

  Future<void> _leer() async {
    final d = await App.i.base.diagnostico(), r = await App.i.base.resumen(), m = await App.i.base.momentos();
    await App.i.base.rescatarVentajas();
    final v = await App.i.base.ventajas(), todas = await App.i.base.ventajas(soloHoy: false);
    if (!mounted) return;
    setState(() {
      _d = d;
      _lecciones = r.errores;
      _hoy = r.erroresHoy;
      _momentos = m;
      _porGanar = v;
      _conVentaja = todas.length;
    });
  }

  void _pausar() {
    if (!_activo) return;
    _parar = true;
    App.i.motor.detener();
    pantallaDespierta(false);
  }

  /// Trae tus últimas partidas y estudia las que falten, de la más nueva a la más vieja.
  Future<void> _estudiar(int cuantas) async {
    final yo = await App.i.base.meta('lichess_user') ?? 'Tatancho';
    if (!mounted) return;
    final todas = await conAvance(context, (a) {
      a('Buscando tus partidas', null);
      return App.i.evolucion.misPartidas(App.i.api, max: cuantas, cortas: true, completas: true);
    });
    if (todas == null || !mounted) return;
    final ya = await App.i.base.estudiadas();
    final faltan = <PartidaLichess>[for (final g in todas) if (!g.corta && !ya.contains(g.id)) g];
    if (!mounted) return;
    if (faltan.isEmpty) return aviso(context, todas.isEmpty ? 'Primero juega una partida.' : 'No hay partidas nuevas por estudiar.');
    setState(() {
      _activo = true;
      _parar = false;
    });
    pantallaDespierta(true);
    String? fallo;
    try {
      for (final (i, g) in faltan.indexed) {
        void poner(double f) {
          if (!mounted) return;
          setState(() {
            _texto = 'Partida ${i + 1} de ${faltan.length}, contra ${g.esBlancas(yo) ? g.negras : g.blancas}';
            _fraccion = (i + f) / faltan.length;
          });
        }

        if (_parar || !mounted) break;
        poner(0);
        await App.i.evolucion.estudiarPartida(g, yo, avance: poner);
        await _leer();
      }
    } on BusquedaCortada {
      // Se pausó: la partida a medias se repite la próxima vez.
    } catch (e) {
      fallo = '$e';
    }
    pantallaDespierta(false);
    App.i.refrescar();
    if (!mounted) return;
    setState(() => _activo = false);
    if (fallo != null) aviso(context, fallo);
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), d = _d, n = d?.partidas.length ?? 0;
    return Pagina(
      titulo: 'Mis errores',
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
        Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Txt(n == 0 ? 'Aprende de tus propias partidas' : '$n ${n == 1 ? 'partida estudiada' : 'partidas estudiadas'}', t: 18, fuerte: true),
            const SizedBox(height: 4),
            Txt(n == 0
                ? 'Stockfish repasa tus últimas 20 partidas, encuentra por qué fallaste y te lo convierte en lecciones. Toma cerca de minuto y medio por partida.'
                : '$_lecciones lecciones salieron de tus errores · $_hoy para hoy', t: 14, suave: true),
            const SizedBox(height: 12),
            if (_activo) ...[
              Txt(_texto, t: 14),
              const SizedBox(height: 6),
              Barra(_fraccion),
              const SizedBox(height: 10),
              Boton('Pausar', _pausar, principal: false),
              const SizedBox(height: 6),
              const Txt('Deja esta pantalla abierta. Cada partida terminada queda guardada.', t: 12, suave: true),
            ] else ...[
              if (_lecciones > 0) ...[
                Boton('Entrenar mis errores', () async {
                  await abrirSesion(context, errores: true);
                  _leer();
                }),
                const SizedBox(height: 8),
              ],
              Boton(n == 0 ? 'Estudiar mis últimas 20' : 'Estudiar las nuevas', () => _estudiar(20), principal: _lecciones == 0, icono: Icons.manage_search),
              if (n >= 15) ...[
                const SizedBox(height: 8),
                Boton('Ir 20 partidas más atrás', () => _estudiar(n + 25), principal: false, icono: Icons.history),
              ],
            ],
          ]),
        ),
        if (_conVentaja > 0)
          _bloque('Ganar lo ganado', [
            Txt('En $_conVentaja ${_conVentaja == 1 ? 'partida estuviste' : 'partidas estuviste'} claramente mejor y no ganaste. Juégalas otra vez desde ahí.'),
            const SizedBox(height: 12),
            Boton(_porGanar.isEmpty ? 'Nada por hoy' : 'Jugar una · ${_porGanar.length} para hoy', _porGanar.isEmpty ? null : () async {
              await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PantallaVentaja(_porGanar.first)));
              _leer();
            }, principal: false, icono: Icons.emoji_events_outlined),
          ]),
        if (d != null && n > 0 && !d.basta)
          Tarjeta(child: Txt('Con ${Diagnostico.minimo} partidas te digo qué se repite. Van $n.', suave: true)),
        if (d != null && d.basta && n < 50)
          Tarjeta(child: Txt('Con $n partidas esto es un indicio, no una conclusión. Desde 50 es más confiable.', suave: true)),
        if (d != null && d.basta) ..._patrones(p, d),
        if (_momentos case (final int n, final int ok, final Pensamiento x) when n >= 5)
          _bloque('Lo que piensas y lo que pasa', [
            Txt('Señalaste bien el momento clave en $ok de $n partidas.'),
            const SizedBox(height: 6),
            Txt('Lo que más dices: «${x.nombre.toLowerCase()}». ${x.consejo}', t: 14, suave: true),
          ]),
      ]),
    );
  }

  Widget _bloque(String titulo, List<Widget> hijos) => Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Txt(titulo, t: 18, fuerte: true), const SizedBox(height: 8), ...hijos]));

  List<Widget> _patrones(Tema p, Diagnostico d) {
    final tipos = d.porTipo, total = d.errores.length, fases = d.porFase;
    final (ventajas, ganadas) = d.ventajas;
    final (derrotas, tiempo, vivas) = d.reloj;
    final peor = fases.entries.where((e) => e.value.$2 >= 30).fold<MapEntry<Fase, (double, int)>?>(null, (a, e) => a == null || e.value.$1 > a.value.$1 ? e : a);
    return [
      if (total > 0)
        _bloque('Lo que más se repite', [
          Txt(tipos.keys.first.consejo),
          const SizedBox(height: 12),
          // Del diagnóstico al ejercicio: se entrena justo lo que más falla.
          Boton('Ejercicios para corregirlo', () => switch (tipos.keys.first) {
                TipoError.mateRecibido => abrirTanda(context, motivo: Motivo.defensa),
                TipoError.mateIdo => abrirTanda(context, motivo: Motivo.mate),
                TipoError.colgada => abrirTanda(context, motivo: Motivo.suelta),
                TipoError.plan => abrirTanda(context, motivo: Motivo.tranquila),
                TipoError.tactica || TipoError.ocasion || TipoError.ventaja => abrirTanda(context, grupo: Grupo.tactica),
              }, principal: false, icono: Icons.extension),
          for (final MapEntry(key: t, value: c) in tipos.entries) ...[
            const SizedBox(height: 10),
            Row(children: [Expanded(child: Txt(t.nombre, t: 14)), Txt('$c · ${_pc(c, total)} %', t: 13, suave: true)]),
            const SizedBox(height: 4),
            Barra(c / tipos.values.first, color: t == tipos.keys.first ? p.rojo : p.ambar),
          ],
        ]),
      _bloque('Dónde se te va la partida', [
        if (peor != null) Txt('Donde más cedes por jugada: ${peor.key.nombre.toLowerCase()}.'),
        for (final MapEntry(key: f, value: (m, js)) in fases.entries)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(child: Txt(f.nombre, t: 14)),
              Txt('${_uno(m)} puntos por jugada · $js jugadas', t: 13, suave: true),
            ]),
          ),
        const SizedBox(height: 8),
        const Txt('Un punto es 1 % de probabilidad de ganar que se pierde frente a la mejor jugada.', t: 12, suave: true),
      ]),
      _bloque('Ventajas y reloj', [
        Txt(ventajas == 0 ? 'Todavía no llegas a +2,0 en estas partidas.' : 'Llegaste a +2,0 en $ventajas partidas y ganaste $ganadas (${_pc(ganadas, ventajas)} %).'),
        if (derrotas > 0) ...[
          const SizedBox(height: 8),
          Txt(tiempo == 0 ? 'Ninguna de tus $derrotas derrotas fue por tiempo.'
              : '$tiempo de tus $derrotas derrotas fueron por tiempo; en $vivas no estabas perdido en el tablero.'),
        ],
        if (d.apuro case (final con, final sin)) ...[
          const SizedBox(height: 8),
          Txt('Con menos de la décima parte del tiempo cedes ${_uno(con)} puntos por jugada; con más tiempo, ${_uno(sin)}.'),
        ],
      ]),
      if (d.tramos.isNotEmpty)
        _bloque('En tus cursos', [
          for (final MapEntry(key: c, value: (a, b, m, g)) in d.tramos.entries)
            Padding(padding: const EdgeInsets.only(bottom: 6), child: Txt('$c: donde más cedes es entre las jugadas $a y $b (${_uno(m)} puntos por jugada, $g partidas).')),
        ]),
    ];
  }
}
