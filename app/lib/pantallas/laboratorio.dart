import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as ruta;

import '../app.dart';
import '../respaldo.dart';
import '../motor.dart';
import '../tema.dart';
import 'sin_lichess.dart';
import 'analisis.dart';
import 'inicio.dart' show conAvance;
import 'libro.dart';
import 'revision.dart';

/// Trae las partidas nuevas y cuenta qué cambió.
Future<void> actualizarLichess(BuildContext c) async {
  final r = await conAvance(c, (a) => App.i.evolucion.sincronizar(App.i.api, avance: a));
  if (r == null || !c.mounted) return;
  aviso(c, r.$1 == 0 ? 'No hay partidas nuevas.' : '${r.$1} partidas nuevas y ${r.$2} lecciones con tus errores recientes. Tu Elo por línea ya está al día.');
}

class Laboratorio extends StatelessWidget {
  const Laboratorio({super.key});

  Future<void> _profundizar(BuildContext c) async {
    final n = await conAvance(c, (a) => App.i.evolucion.profundizar(avance: a));
    if (n == null || !c.mounted) return;
    aviso(c, n == 0
        ? 'Aún no hay líneas para alargar: lleva alguna a la caja 3 (tres aciertos en días distintos).'
        : '$n ${n == 1 ? 'línea creció' : 'líneas crecieron'} una jugada más.');
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    return Column(children: [
      _t(p, Icons.manage_search, p.ambar, 'Analizar una partida',
          'Te explica jugada tras jugada qué pasó, dónde se perdió la ventaja y qué era mejor.',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ElegirPartida()))),
      _t(p, Icons.menu_book, p.primario, 'Mis libros de aperturas',
          'Elige una posición y Stockfish te arma las próximas 8 jugadas: tu mejor respuesta a cada cosa que haga el rival.',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PantallaLibros()))),
      _t(p, Icons.edit_road, p.acento, 'Crear una línea nueva',
          'Mueve las piezas, Stockfish te sugiere la opción sana con más ataque y la guardas como lección.',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PantallaAnalisis()))),
      _t(p, Icons.south, p.violeta, 'Profundizar lo que dominas',
          'Alarga tus líneas aprendidas con la respuesta que más te juegan y la mejor continuación de ataque.',
          () => _profundizar(context)),
      _t(p, Icons.cloud_download_outlined, p.azul, 'Actualizar desde Lichess',
          'Baja de Lichess lo que jugaste desde la última vez, recalcula tu Elo en cada línea y convierte tus errores en lecciones.',
          () => actualizarLichess(context)),
      const SizedBox(height: 14),
      const Txt('La app también crece sola: al terminar cada sesión alarga una línea que ya dominas.', t: 13, suave: true, centro: true),
    ]);
  }

  Widget _t(Tema p, IconData i, Color c, String a, String b, VoidCallback f) => Tarjeta(
        alTocar: f,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, color: c, size: 28), const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Txt(a, t: 17, fuerte: true), const SizedBox(height: 2), Txt(b, t: 14, suave: true)])),
        ]),
      );
}

class Ajustes extends StatefulWidget {
  const Ajustes({super.key});
  @override
  State<Ajustes> createState() => _AjustesState();
}

class _AjustesState extends State<Ajustes> {
  Future<String> _temporal(String n) async => ruta.join(ruta.dirname(App.i.base.db.path), n);

  Future<void> _guardarCopia() async {
    final f = await _temporal('copia.db'), h = DateTime.now();
    try {
      await volcarRespaldo(App.i.base.db, f);
      final ok = await canalNativo.invokeMethod<bool>('guardarArchivo',
          {'ruta': f, 'nombre': 'tatancho-trainer-${h.year}-${'${h.month}'.padLeft(2, '0')}-${'${h.day}'.padLeft(2, '0')}.db'});
      if (mounted && ok == true) aviso(context, 'Copia guardada.');
    } catch (e) {
      if (mounted) aviso(context, 'No se pudo guardar la copia: $e');
    } finally {
      if (await File(f).exists()) await File(f).delete();
    }
  }

  Future<void> _recuperar() async {
    final f = await _temporal('recuperar.db');
    try {
      if (await canalNativo.invokeMethod<bool>('traerArchivo', f) != true) return;
      final no = await revisarRespaldo(f);
      if (!mounted) return;
      if (no != null) return aviso(context, no);
      final si = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Reemplazar tu progreso?'),
          content: const Text('Lo que hay en este celular se cambia por lo de la copia: lecciones, repasos, rivales y racha.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Reemplazar')),
          ],
        ),
      );
      if (si == true) await App.i.restaurarDe(f);
    } catch (e) {
      if (mounted) aviso(context, 'No se pudo recuperar la copia: $e');
    } finally {
      if (await File(f).exists()) await File(f).delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    final a = App.i;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Txt('Apariencia', t: 18, fuerte: true),
          const SizedBox(height: 12),
          Row(children: [
            for (final (k, t, i) in const [
              ('sistema', 'Sistema', Icons.contrast), ('claro', 'Blanco', Icons.light_mode_outlined), ('oscuro', 'Negro', Icons.dark_mode)
            ]) ...[
              if (k != 'sistema') const SizedBox(width: 10),
              Expanded(child: _tema(p, k, t, i)),
            ]
          ]),
        ]),
      ),
      Tarjeta(
        child: Column(children: [
          _interruptor('Vibración', a.vibrar, (v) => a.vibrar = v, 'vibrar'),
          _interruptor('Preguntarme antes de analizar', a.preguntar, (v) => a.preguntar = v, 'preguntar'),
          _interruptor('Sonido al mover', a.sonar, (v) => a.sonar = v, 'sonar'),
        ]),
      ),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Txt('A quién entreno', t: 18, fuerte: true), const SizedBox(height: 6),
          FutureBuilder(future: a.base.meta('lichess_user'), builder: (_, s) => Txt('${s.data ?? ''}${a.local ? ', sin cuenta de Lichess' : ' en Lichess'}')),
          const SizedBox(height: 4),
          const Txt('Tu progreso queda guardado aunque cambies de jugador.', t: 14, suave: true),
          const SizedBox(height: 12),
          if (a.local) ...[
            SizedBox(width: double.infinity, child: Boton('Conectar mi Lichess', () => conectarLichess(context), icono: Icons.link)),
            const SizedBox(height: 8),
          ],
          Boton('Cambiar de jugador', App.cerrarSesion, principal: false, icono: Icons.switch_account_outlined),
        ]),
      ),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Txt('Copia de seguridad', t: 18, fuerte: true), const SizedBox(height: 6),
          const Txt('Tu progreso vive solo en este celular. Guarda una copia donde quieras y recupérala si cambias de teléfono.', t: 14, suave: true),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Boton('Guardar copia', _guardarCopia, principal: false, icono: Icons.save_alt),
            Boton('Recuperar', _recuperar, principal: false, icono: Icons.restore),
          ]),
        ]),
      ),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Txt('Juego limpio', t: 18, fuerte: true), const SizedBox(height: 6),
          const Txt('Estudia antes o después de jugar, nunca durante una partida: consultar un motor o un libro mientras juegas va contra las reglas de Lichess.', t: 14, suave: true),
        ]),
      ),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Txt('Privacidad', t: 18, fuerte: true), const SizedBox(height: 6),
          const Txt('Entrenas sin internet, sin cuenta y sin analítica. La red solo se usa cuando pides partidas a Lichess, y lo que baja se queda en el celular.', t: 14, suave: true),
        ]),
      ),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Txt('Acerca de', t: 18, fuerte: true), const SizedBox(height: 6),
          const Txt('Tatancho Trainer, un proyecto de Jhonatan Gutiérrez. Software libre con licencia GPL-3.0. Incluye Stockfish y el tablero de Lichess, también GPL-3.0. No es una app oficial de Lichess ni de Stockfish.', t: 14, suave: true),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Boton('tatancho.com', () => canalNativo.invokeMethod('abrirEnlace', 'https://tatancho.com'), principal: false),
            Boton('Licencias', () => showLicensePage(context: context, applicationName: 'Tatancho Trainer'), principal: false),
            Boton('Invítame un café', () => canalNativo.invokeMethod('abrirEnlace', 'https://tatancho.com/apoyar/'), principal: false),
          ]),
        ]),
      ),
    ]);
  }

  Widget _tema(Tema p, String k, String t, IconData i) {
    final s = App.i.tema.value == k;
    return Material(
      color: s ? p.primario.withValues(alpha: .13) : p.tarjetaAlt,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: s ? BorderSide(color: p.primario, width: 2) : BorderSide.none),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          await App.i.ponerTema(k);
          if (mounted) setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(children: [Icon(i, color: s ? p.primario : p.suave), const SizedBox(height: 6), Txt(t, t: 14, fuerte: s, suave: !s)]),
        ),
      ),
    );
  }

  Widget _interruptor(String t, bool v, void Function(bool) f, String clave) => Row(children: [
        Expanded(child: Txt(t, t: 16)),
        Switch(
            value: v,
            onChanged: (x) {
              setState(() => f(x));
              App.i.base.ponerMeta(clave, x ? '1' : '0');
            }),
      ]);
}
