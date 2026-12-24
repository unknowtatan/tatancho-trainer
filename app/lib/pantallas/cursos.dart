import 'package:dartchess/dartchess.dart' show Side;
import 'package:material_ui/material_ui.dart';

import '../ajedrez.dart';
import '../app.dart';
import '../cursos.dart';
import '../lichess.dart';
import '../tema.dart';
import 'inicio.dart' show conAvance;
import 'libro.dart';

/// Propone cursos según lo que la persona juega con cada color.
class PantallaCursos extends StatefulWidget {
  const PantallaCursos({super.key, this.partidas, this.estreno = false});
  final List<PartidaLichess>? partidas; // ya descargadas en la bienvenida
  final bool estreno;
  @override
  State<PantallaCursos> createState() => _PantallaCursosState();
}

class _PantallaCursosState extends State<PantallaCursos> {
  List<Curso> _mios = const [];
  List<Sugerencia>? _ideas;
  final _elegidos = <String, Curso>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _preparar());
  }

  Future<void> _preparar() async {
    final b = App.i.base, yo = await b.meta('lichess_user') ?? '';
    await _leer();
    if (!mounted) return;
    final ps = widget.partidas ??
        await conAvance(context, (a) {
          a('Mirando qué juegas', null);
          return App.i.evolucion.misPartidas(App.i.api, max: 600, avance: (k) => a('$k partidas', k / 600));
        });
    if (ps == null || !mounted) return;
    final ya = _mios.map((c) => c.slug).toSet();
    setState(() {
      _ideas = sugerir(ps, yo).where((s) => !ya.contains(s.curso.slug)).toList();
      // Al estrenar se propone lo más jugado con cada color; la persona decide.
      if (widget.estreno) {
        for (final lado in Side.values) {
          final s = _ideas!.where((s) => s.curso.lado == lado).firstOrNull;
          if (s != null) _elegidos[s.curso.slug] = s.curso;
        }
      }
    });
  }

  Future<void> _leer() async {
    final c = await App.i.base.cursos();
    if (mounted) setState(() => _mios = c);
  }

  Future<void> _armar() async {
    final nav = Navigator.of(context), b = App.i.base, cs = _elegidos.values.toList();
    final libros = [for (final c in cs) await b.agregarCurso(c)];
    if (cs.isNotEmpty) await b.ponerMeta('curso', cs.first.slug);
    App.i.refrescar();
    if (!nav.mounted) return;
    // Los maestros ya traen lecciones; los demás empiezan a crearlas mientras se calcula su libro.
    final nuevo = [for (final (i, c) in cs.indexed) if (c.rama == null) libros[i]].firstOrNull;
    nav.pop(nuevo);
    // En el estreno falta preguntar por el rival: el libro lo abre la bienvenida.
    if (nuevo != null && !widget.estreno) nav.push(MaterialPageRoute<void>(builder: (_) => PantallaLibro(nuevo, calcular: true)));
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), ideas = _ideas, n = _elegidos.length;
    final ya = {..._mios.map((c) => c.slug), ...?ideas?.map((s) => s.curso.slug)};
    final maestros = [for (final r in ramas) if (!ya.contains(r.slug)) Curso.de(r)];
    return Pagina(
      titulo: widget.estreno ? 'Tus primeros cursos' : 'Cursos',
      child: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 18), children: [
            if (widget.partidas?.isEmpty ?? false)
              const Txt('Elige una apertura para empezar. Con una basta: podrás sumar otras después.', suave: true)
            else for (final lado in [Side.white, Side.black]) ...[
              const SizedBox(height: 8),
              Txt(lado == Side.white ? 'Con blancas' : 'Con negras', t: 20, fuerte: true),
              if (ideas == null)
                const Txt('Todavía no he mirado tus partidas.', suave: true)
              else if (!ideas.any((s) => s.curso.lado == lado))
                const Txt('No veo otra apertura que repitas lo suficiente.', t: 14, suave: true)
              else
                for (final (i, s) in ideas.where((s) => s.curso.lado == lado).indexed)
                  _opcion(p, s.curso,
                      '${i == 0 ? 'Lo que más juegas' : 'También juegas esto'}: ${s.n} de ${s.total} partidas. Rindes ${(100 * s.rinde).round()} %.'),
            ],
            if (maestros.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Txt('Cursos de ataque listos', t: 20, fuerte: true),
              for (final c in maestros) _opcion(p, c, c.idea),
            ],
            if (!widget.estreno && _mios.any((c) => !_fijo(c))) ...[
              const SizedBox(height: 18),
              const Txt('Los que agregaste', t: 20, fuerte: true),
              for (final c in _mios.where((c) => !_fijo(c)))
                Tarjeta(
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Txt(c.nombre, fuerte: true), Txt(c.idea, t: 14, suave: true)])),
                    TextButton(
                      onPressed: () async {
                        await App.i.base.quitarCurso(c.slug);
                        App.i.refrescar();
                        _leer();
                      },
                      child: Txt('Quitar', color: p.rojo),
                    ),
                  ]),
                ),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
          child: SizedBox(
            width: double.infinity,
            child: n == 0 && widget.estreno
                ? Boton('Entrar sin cursos', () => Navigator.pop(context), principal: false)
                : Boton(n < 2 ? 'Armar curso' : 'Armar $n cursos', n == 0 ? null : _armar),
          ),
        ),
      ]),
    );
  }

  /// Los maestros de quien trae el paquete no se quitan: están en la base.
  bool _fijo(Curso c) => c.rama != null && App.i.propio;

  Widget _opcion(Tema p, Curso c, String texto) {
    final si = _elegidos.containsKey(c.slug);
    return Tarjeta(
      alTocar: () => setState(() => si ? _elegidos.remove(c.slug) : _elegidos[c.slug] = c),
      child: Row(children: [
        Icon(si ? Icons.check_circle : Icons.circle_outlined, color: si ? p.acento : p.suave),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Txt(c.nombre, t: 17, fuerte: true), const SizedBox(height: 2),
            Txt(texto, t: 14),
            if (c.rama == null) Txt('Empieza en ${lineaSan(jugarTodas(const []), c.inicio)}', t: 13, suave: true),
          ]),
        ),
      ]),
    );
  }
}
