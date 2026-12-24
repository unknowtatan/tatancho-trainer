import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../base.dart';
import '../cursos.dart';
import '../libro.dart' show Libros;
import '../tema.dart';
import 'cursos.dart';
import 'estudio.dart';
import 'leccion.dart';
import 'libro.dart';
import 'partida_nivel.dart';
import 'plan.dart';
import 'rama.dart';
import 'sin_lichess.dart';
import 'tactica.dart';
import 'revision.dart';

class Inicio extends StatelessWidget {
  const Inicio(this.r, {super.key, required this.irAProgreso});
  final Resumen r;
  final VoidCallback irAProgreso;
  static const meta = 50;

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    const blanco = Color(0xFFFFFFFF), velo = Color(0x24FFFFFF), tenue = Color(0xB3FFFFFF);
    final hecho = r.xpHoy >= meta;
    final curso = r.cursos.where((x) => x.slug == r.curso).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Tarjeta(
        color: p.heroe, radio: 28, relleno: 20,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
              decoration: BoxDecoration(color: velo, borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: hecho ? p.acento : p.ambar)),
                const SizedBox(width: 8),
                Txt(hecho ? 'Meta de hoy cumplida' : 'Meta de hoy: ${r.xpHoy} de $meta XP', t: 13, fuerte: true, color: blanco),
              ]),
            ),
            const Spacer(),
            Material(
              color: velo, shape: const CircleBorder(),
              child: IconButton(tooltip: 'Ver progreso', onPressed: irAProgreso, icon: const Icon(Icons.north_east, size: 18, color: blanco)),
            ),
          ]),
          const SizedBox(height: 18),
          const Txt('Racha', t: 14, color: tenue),
          Cifra('${r.racha}', r.racha == 1 ? 'día' : 'días', t: 54, color: blanco, colorUnidad: tenue),
          const SizedBox(height: 6),
          Txt(r.pendientes == 0 ? '${r.dominadas} líneas dominadas de ${r.total}'
              : '${r.pendientes} ${r.pendientes == 1 ? 'línea pide' : 'líneas piden'} repaso hoy', t: 14, color: tenue),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: Material(
              color: blanco, borderRadius: BorderRadius.circular(99), clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => abrirSesion(context, apertura: curso?.slug),
                child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Txt(
                        curso == null ? 'Entrenar ahora' : 'Entrenar ${curso.nombre}',
                        t: 16, fuerte: true, color: const Color(0xFF124A44), centro: true)),
              ),
            ),
          ),
        ]),
      ),
      if (App.i.local) const PrimerosPasos(),
      const TarjetaPlan(),
      _fila(Icons.manage_search, p.ambar, 'Analizar mi última partida',
          App.i.local ? 'La última que jugaste aquí, explicada jugada tras jugada.' : 'La trae de Lichess y te explica jugada tras jugada.', () => analizarUltima(context)),
      _fila(Icons.sports_esports, p.azul, 'Jugar una partida', 'Contra un rival que sube de nivel contigo. Al terminar, aprendes de ella.',
          () => PantallaPartidaNivel.abrir(context)),
      _fila(Icons.healing, p.rojo, 'Mis errores',
          r.errores == 0 ? 'Descubre por qué pierdes y entrena con tus propias partidas.' : 'Lo que más repites, convertido en lecciones.',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PantallaEstudio())),
          pie: r.errores == 0 ? null : '${r.erroresHoy} para hoy de ${r.errores}'),
      _fila(Icons.extension, p.violeta, 'Táctica y finales', 'Ejercicios a tu nivel: empieza con un examen corto y refuerza lo que más te cuesta.',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PantallaTactica()))),
      const SizedBox(height: 22),
      const Txt('¿Qué estudias hoy?', t: 20, fuerte: true),
      const SizedBox(height: 4),
      const Txt('Elige un curso y «Entrenar ahora» sigue por ahí.', t: 14, suave: true),
      for (final x in r.cursos) _curso(context, x),
      _fila(Icons.add, p.primario, 'Agregar curso', 'Mira qué juegas más con blancas y con negras, y te arma el curso.',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PantallaCursos()))),
      const SizedBox(height: 12),
      const Txt('Modos', t: 20, fuerte: true),
      _modo(context, 'mejorar', Icons.trending_up, p.acento, 'Repite tus líneas ganadoras y corrige las que Stockfish refuta.'),
      _modo(context, 'idolos', Icons.local_fire_department, p.rojo, 'Adivina la jugada de ataque de Tal, Marshall y Morphy.'),
      _modo(context, 'refutacion', Icons.shield_outlined, p.azul, 'Ponte del otro lado y encuentra la defensa contra tus trampas.'),
    ]);
  }

  Future<void> _abrir(BuildContext c, Curso x) async {
    final nav = Navigator.of(c), rama = x.rama;
    if (rama != null) {
      await nav.push(MaterialPageRoute<void>(builder: (_) => PantallaRama(rama)));
      return;
    }
    final l = (await App.i.base.libros()).where((l) => l.id == x.slug).firstOrNull ?? await App.i.base.agregarCurso(x);
    await nav.push(MaterialPageRoute<void>(builder: (_) => PantallaLibro(l)));
  }

  Widget _curso(BuildContext c, Curso x) {
    final p = Tema.de(c), elegido = r.curso == x.slug;
    final (total, vistas) = r.porCurso[x.slug] ?? (0, 0);
    return Tarjeta(
      alTocar: () async {
        await App.i.base.ponerMeta('curso', elegido ? '' : x.slug);
        App.i.refrescar();
      },
      child: Row(children: [
        Icon(elegido ? Icons.check_circle : Icons.circle_outlined, color: elegido ? p.acento : p.suave),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Txt(x.nombre, t: 17, fuerte: true),
            const SizedBox(height: 2),
            Txt(x.idea, t: 14, suave: true),
            const SizedBox(height: 8),
            Barra(total == 0 ? 0 : vistas / total, color: p.acento),
            const SizedBox(height: 4),
            Txt('$vistas de $total lecciones', t: 12, suave: true),
          ]),
        ),
        IconButton(
          tooltip: 'Abrir ${x.nombre}',
          onPressed: () => _abrir(c, x),
          icon: Icon(Icons.chevron_right, color: p.texto),
        ),
      ]),
    );
  }

  Widget _modo(BuildContext c, String modo, IconData icono, Color color, String texto) =>
      _fila(icono, color, titulosModo[modo]!, texto, () => abrirSesion(c, modo: modo),
          pie: '${r.porModo[modo] ?? 0} lecciones');

  Widget _fila(IconData icono, Color color, String titulo, String texto, VoidCallback f, {String? pie}) => Tarjeta(
        alTocar: f,
        child: Row(children: [
          Container(
            width: 46, height: 46,
            decoration: BoxDecoration(color: color.withValues(alpha: .15), borderRadius: BorderRadius.circular(14)),
            child: Icon(icono, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Txt(titulo, t: 17, fuerte: true),
              const SizedBox(height: 2),
              Txt(texto, t: 14, suave: true),
              if (pie != null) ...[const SizedBox(height: 4), Txt(pie, t: 12, color: color, fuerte: true)],
            ]),
          ),
        ]),
      );
}

/// Progreso: XP de la semana y avance por apertura.
class Progreso extends StatelessWidget {
  const Progreso(this.r, this.aperturas, {super.key});
  final Resumen r;
  final List<Map<String, Object?>> aperturas;

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    final maximo = r.semana.fold(1, (a, b) => a > b ? a : b);
    const dias = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
    final hoyD = DateTime.now().weekday - 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Tarjeta(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Txt('Vistas', t: 14, suave: true), Cifra('${r.vistas}', 'de ${r.total}')]))),
        const SizedBox(width: 12),
        Expanded(child: Tarjeta(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Txt('Dominadas', t: 14, suave: true), Cifra('${r.dominadas}', r.dominadas == 1 ? 'línea' : 'líneas')]))),
      ]),
      const _TablaElo(),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Expanded(child: Txt('Por día', t: 18, fuerte: true)), Txt('Hoy · ${r.xpHoy} XP', t: 14, suave: true)]),
          const SizedBox(height: 16),
          SizedBox(
            height: 150,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (r.semana[i] > 0) Txt('${r.semana[i]}', t: 11, suave: true),
                    const SizedBox(height: 4),
                    Container(
                      width: 26, height: 8 + 92 * r.semana[i] / maximo,
                      decoration: BoxDecoration(
                          color: i == 6 ? p.primario : p.primario.withValues(alpha: r.semana[i] > 0 ? .45 : .12),
                          borderRadius: BorderRadius.circular(99)),
                    ),
                    const SizedBox(height: 6),
                    Txt(dias[(hoyD - 6 + i) % 7], t: 11, suave: i != 6, fuerte: i == 6),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 22),
      const Txt('Por apertura', t: 20, fuerte: true),
      for (final a in aperturas)
        Tarjeta(
          alTocar: () => abrirSesion(context, apertura: a['id'] as String),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Txt(a['name'] as String, t: 16, fuerte: true)),
              if (a['is_core'] == 1) Etiqueta('Tu arma', p.rojo),
              if (a['bandos'] == 2)
                TextButton(
                  onPressed: () => elegirBando(context, a['id'] as String, a['name'] as String),
                  child: Txt('${bandos[a['bando']]}', t: 13, fuerte: true, color: p.primario),
                ),
            ]),
            const SizedBox(height: 10),
            Barra(a['total'] == 0 ? 0 : (a['cajas'] as int) / (5 * (a['total'] as int)), color: a['is_core'] == 1 ? p.rojo : null),
            const SizedBox(height: 6),
            Txt('${a['vistas']} de ${a['total']} vistas · ${a['dominadas']} dominadas', t: 13, suave: true),
          ]),
        ),
    ]);
  }
}

/// Muestra el avance de una tarea larga y devuelve su resultado; null si falló.
Future<T?> conAvance<T>(BuildContext c, Future<T> Function(void Function(String, double?)) f) async {
  final estado = ValueNotifier<(String, double?)>(('Preparando…', null));
  showDialog<void>(
    context: c, barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder(
          valueListenable: estado,
          builder: (_, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [Txt(v.$1, centro: true), const SizedBox(height: 16), Barra(v.$2)]),
        ),
      ),
    ),
  );
  try {
    final r = await f((s, v) => estado.value = (s, v));
    if (c.mounted) Navigator.of(c, rootNavigator: true).pop();
    return r;
  } catch (e) {
    if (c.mounted) {
      Navigator.of(c, rootNavigator: true).pop();
      aviso(c, '$e');
    }
    return null;
  } finally {
    App.i.refrescar();
  }
}

/// Elo de rendimiento de los cuatro cursos: histórico y últimas 30, por ritmo.
class _TablaElo extends StatefulWidget {
  const _TablaElo();
  @override
  State<_TablaElo> createState() => _TablaEloState();
}

class _TablaEloState extends State<_TablaElo> {
  var _ritmo = 'bullet';
  List<Rendimiento?> _e = const [];
  List<Rama> _ramas = const []; // solo las que esta persona estudia

  @override
  void initState() {
    super.initState();
    App.i.cambios.addListener(_leer);
    _leer();
  }

  @override
  void dispose() {
    App.i.cambios.removeListener(_leer);
    super.dispose();
  }

  Future<void> _leer() async {
    final v = _ritmo;
    final rs = [for (final c in await App.i.base.cursos()) if (c.rama case final Rama r) r];
    final e = [for (final r in rs) await App.i.base.rendimiento(r.slug, v)];
    if (mounted && v == _ritmo) {
      setState(() {
        _e = e;
        _ramas = rs;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ramas.isEmpty) return const SizedBox();
    final p = Tema.de(context);
    Widget celda(String t, {Color? c, bool suave = false, double tam = 16}) =>
        SizedBox(width: 78, child: Align(alignment: Alignment.centerRight, child: Txt(t, t: tam, color: c, suave: suave, fuerte: !suave)));
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Txt('Tu Elo por línea', t: 18, fuerte: true),
        const SizedBox(height: 10),
        Row(children: [
          for (final MapEntry(:key, :value) in ritmos.entries) ...[
            Boton(value, () {
              _ritmo = key;
              _leer();
            }, principal: key == _ritmo),
            const SizedBox(width: 8),
          ],
        ]),
        const SizedBox(height: 12),
        Row(children: [const Expanded(child: SizedBox()), celda('Histórico', suave: true, tam: 12), celda('Últimas 30', suave: true, tam: 12)]),
        for (final (i, r) in _ramas.indexed)
          if (i < _e.length)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Txt(r.nombre)),
                  celda(_e[i] == null ? '–' : '${_e[i]!.total.$1}'),
                  celda(_e[i] == null ? '–' : '${_e[i]!.reciente.$1}', c: p.acento),
                ]),
                Txt(_e[i]?.veredicto ?? 'Faltan partidas en este ritmo', t: 12, suave: true),
              ]),
            ),
      ]),
    );
  }
}
