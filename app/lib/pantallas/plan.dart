import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../ejercicios.dart' show Grupo;
import '../plan.dart';
import '../tema.dart';
import 'estudio.dart';
import 'leccion.dart';
import 'revision.dart';
import 'tactica.dart';

IconData iconoDe(Area a) => switch (a) {
      Area.aperturas => Icons.menu_book, Area.errores => Icons.healing, Area.tactica => Icons.extension,
      Area.finales => Icons.flag, Area.partidas => Icons.fact_check,
    };

Future<void> empezarArea(BuildContext c, Area a) async {
  final nav = Navigator.of(c), r = await App.i.base.resumen(), niveles = a == Area.tactica || a == Area.finales ? await _conNivel() : true;
  if (!c.mounted) return;
  switch (a) {
    case Area.aperturas:
      await abrirSesion(c, apertura: r.curso.isEmpty ? null : r.curso);
    case Area.errores:
      // Sin lecciones propias todavía, primero hay que estudiar partidas.
      r.errores == 0 ? await nav.push(MaterialPageRoute<void>(builder: (_) => const PantallaEstudio())) : await abrirSesion(c, errores: true);
    case Area.tactica || Area.finales:
      niveles ? await abrirTanda(c, grupo: a == Area.tactica ? Grupo.tactica : Grupo.finales)
          : await nav.push(MaterialPageRoute<void>(builder: (_) => const PantallaTactica()));
    case Area.partidas:
      await analizarUltima(c);
  }
}

Future<bool> _conNivel() async => (await App.i.base.db.query('exercise_level', limit: 1)).isNotEmpty;

/// La semana de un vistazo y lo que sigue.
class TarjetaPlan extends StatefulWidget {
  const TarjetaPlan({super.key});
  @override
  State<TarjetaPlan> createState() => _TarjetaPlanState();
}

class _TarjetaPlanState extends State<TarjetaPlan> {
  Plan? _x;
  bool _abierto = false;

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
    final x = await App.i.base.plan();
    if (mounted) setState(() => _x = x);
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), x = _x;
    if (x == null) return const SizedBox();
    final sigue = x.sigue;
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Txt('Tu plan de la semana', t: 18, fuerte: true)),
          Txt('${x.cumplidas} de ${x.total}', fuerte: true, color: p.primario),
        ]),
        const SizedBox(height: 8),
        Barra(x.cumplidas / x.total),
        const SizedBox(height: 8),
        Txt(x.personal ? x.motivo : 'Reparto inicial. Con 10 partidas en Mis errores se ajusta a lo que más te cuesta.', t: 14, suave: true),
        const SizedBox(height: 12),
        sigue == null
            ? Txt('Semana completa. Lo que hagas de más también suma.', color: p.acento)
            : Boton('Sigue: ${sigue.nombre.toLowerCase()}', () => empezarArea(context, sigue), icono: iconoDe(sigue)),
        TextButton(onPressed: () => setState(() => _abierto = !_abierto), child: Txt(_abierto ? 'Ocultar el detalle' : 'Ver toda la semana', color: p.primario)),
        if (_abierto)
          for (final MapEntry(key: a, value: n) in x.metas.entries)
            InkWell(
              onTap: () => empezarArea(context, a),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Icon(iconoDe(a), color: p.primario), const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Txt(a.nombre, fuerte: true), Txt(a.detalle, t: 13, suave: true)])),
                  Txt('${x.hechas[a] ?? 0} de $n', color: (x.hechas[a] ?? 0) >= n ? p.acento : null, fuerte: true),
                ]),
              ),
            ),
      ]),
    );
  }
}
