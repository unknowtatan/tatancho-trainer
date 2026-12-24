import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../lichess.dart';
import '../perfil.dart' show Perfiles;
import '../personaje.dart';
import '../tema.dart';
import 'cursos.dart';
import 'inicio.dart' show conAvance;
import 'leccion.dart';
import 'partida_nivel.dart';
import 'tactica.dart';

/// Por dónde empieza cada quien: (título, detalle, punto de partida de los ejercicios, nivel del primer rival).
const _niveles = [
  ('Estoy empezando', 'Conozco cómo se mueven las piezas.', 700, 1),
  ('Juego a veces', 'Sé de jaques, ataques dobles y mates sencillos.', 1100, 3),
  ('Juego seguido', 'Conozco aperturas y calculo varias jugadas.', 1500, 6),
];

/// Entrada para quien no tiene cuenta: un nombre, su nivel y a jugar. Todo queda en el celular.
class PantallaSinLichess extends StatefulWidget {
  const PantallaSinLichess(this.alEntrar, {super.key});
  final VoidCallback alEntrar;
  @override
  State<PantallaSinLichess> createState() => _PantallaSinLichessState();
}

class _PantallaSinLichessState extends State<PantallaSinLichess> {
  final _texto = TextEditingController();
  int? _i;
  bool _ocupado = false;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    final n = _texto.text.trim();
    if (n.isEmpty || n.length > 20) return aviso(context, 'Escribe un nombre de hasta 20 letras.');
    if (App.jugadores?.archivoDe(n) != null) return aviso(context, 'Ya hay un jugador con ese nombre en este celular.');
    if (_i == null) return aviso(context, 'Dime cuánto has jugado.');
    if (_ocupado) return;
    setState(() => _ocupado = true);
    FocusScope.of(context).unfocus();
    final nav = Navigator.of(context), b = App.i.base;
    final (_, _, elo, bot) = _niveles[_i!];
    await b.empezarCon(n, local: true);
    await b.ponerMeta('nivel_dicho', '$elo');
    await b.ponerMeta('nivel_bot', '$bot');
    App.i.propio = false;
    App.i.local = true;
    if (!nav.mounted) return;
    nav.pop();
    widget.alEntrar();
    await nav.push(MaterialPageRoute<void>(builder: (_) => const PantallaCursos(partidas: [], estreno: true)));
    App.i.refrescar();
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    return Pagina(
      titulo: 'Empecemos',
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
        const Center(child: Personaje([], alto: 170, etapa: 0)),
        const SizedBox(height: 8),
        const Txt('Este es tu caballo', t: 24, fuerte: true, centro: true),
        const SizedBox(height: 4),
        const Txt('Crece contigo: cada cosa que aprendes le da ropa nueva. No necesitas cuenta ni internet.', suave: true, centro: true),
        const SizedBox(height: 18),
        TextField(
          controller: _texto, textCapitalization: TextCapitalization.words, maxLength: 20,
          decoration: InputDecoration(
              hintText: '¿Cómo te llamas?', counterText: '', filled: true, fillColor: p.tarjetaAlt,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none)),
        ),
        const SizedBox(height: 12),
        for (final (i, (titulo, detalle, _, _)) in _niveles.indexed)
          Tarjeta(
            alTocar: () => setState(() => _i = i),
            child: Row(children: [
              Icon(_i == i ? Icons.check_circle : Icons.circle_outlined, color: _i == i ? p.acento : p.suave),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Txt(titulo, t: 17, fuerte: true), Txt(detalle, t: 14, suave: true)])),
            ]),
          ),
        const SizedBox(height: 18),
        Boton('Empezar', _ocupado ? null : _entrar),
      ]),
    );
  }
}

/// Tres pasos para arrancar. Desaparece cuando ya se dieron.
class PrimerosPasos extends StatefulWidget {
  const PrimerosPasos({super.key});
  @override
  State<PrimerosPasos> createState() => _PrimerosPasosState();
}

class _PrimerosPasosState extends State<PrimerosPasos> {
  List<bool>? _hechos;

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
    final d = App.i.base.db;
    Future<bool> hay(String t) async => (await d.query(t, limit: 1)).isNotEmpty;
    final h = [await hay('exercise_level'), await hay('local_games'), await hay('srs_progress')];
    if (mounted) setState(() => _hechos = h);
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), h = _hechos;
    if (h == null || !h.contains(false)) return const SizedBox();
    final sigue = h.indexOf(false);
    final pasos = [
      ('Haz el examen', '12 ejercicios que se ajustan a ti', () => abrirExamen(context)),
      ('Juega tu primera partida', 'Contra un rival de tu nivel', () => PantallaPartidaNivel.abrir(context)),
      ('Aprende tu apertura', 'La primera lección de tu curso', () => abrirSesionDeCurso(context)),
    ];
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Txt('Tus primeros pasos', t: 18, fuerte: true),
        const SizedBox(height: 6),
        for (final (i, (titulo, detalle, f)) in pasos.indexed)
          InkWell(
            onTap: h[i] ? null : f,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Icon(h[i] ? Icons.check_circle : i == sigue ? Icons.play_circle_fill : Icons.circle_outlined, color: h[i] ? p.acento : i == sigue ? p.primario : p.suave),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Txt(titulo, fuerte: !h[i], suave: h[i]), if (!h[i]) Txt(detalle, t: 13, suave: true)])),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// Une una cuenta de Lichess a quien empezó sin ella.
Future<void> conectarLichess(BuildContext c) async {
  final t = await showDialog<String>(context: c, builder: (_) => const _PedirUsuario());
  if (t == null || !c.mounted) return;
  final String u;
  try {
    u = Lichess.usuarioDe(t);
  } on ErrorLichess catch (e) {
    return aviso(c, e.mensaje);
  }
  if (App.jugadores?.archivoDe(u) != null) return aviso(c, 'Ese usuario ya tiene su propio progreso en este celular. Ábrelo en «Cambiar de jugador».');
  final n = await conAvance(c, (a) => App.i.evolucion.conectarLichess(App.i.api, u, avance: a));
  App.i.local = await App.i.base.sinLichess();
  await App.anotarJugador();
  App.i.refrescar();
  if (n != null && c.mounted) aviso(c, 'Listo, $n. Ya entreno también con tus partidas de Lichess.');
}

class _PedirUsuario extends StatefulWidget {
  const _PedirUsuario();
  @override
  State<_PedirUsuario> createState() => _PedirUsuarioState();
}

class _PedirUsuarioState extends State<_PedirUsuario> {
  final _t = TextEditingController();
  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Tu usuario de Lichess'),
        content: TextField(controller: _t, autofocus: true, autocorrect: false, decoration: const InputDecoration(hintText: 'Usuario o enlace de tu perfil')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, _t.text), child: const Text('Conectar')),
        ],
      );
}

/// La lección del curso elegido hoy o, si no hay, lo que toque.
Future<void> abrirSesionDeCurso(BuildContext c) async {
  final s = await App.i.base.meta('curso');
  if (c.mounted) await abrirSesion(c, apertura: s == null || s.isEmpty ? null : s);
}
