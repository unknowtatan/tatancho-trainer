import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../tema.dart';

/// Quién entrena: alguien guardado o alguien nuevo.
class PantallaJugadores extends StatefulWidget {
  const PantallaJugadores({super.key});
  @override
  State<PantallaJugadores> createState() => _PantallaJugadoresState();
}

class _PantallaJugadoresState extends State<PantallaJugadores> {
  bool _ocupado = false;

  Future<void> _ir(Future<void> Function() f) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await f();
    } catch (e) {
      if (mounted) aviso(context, 'No se pudo abrir: $e');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _borrar(String archivo, String nombre) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('¿Borrar a $nombre?'),
        content: const Text('Se van sus lecciones, repasos, rivales y racha de este celular. No se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (si == true) await _ir(() => App.jugadores!.borrar(archivo));
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), j = App.jugadores!;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
            const Center(child: Logo()),
            const SizedBox(height: 18),
            const Txt('¿Quién entrena hoy?', t: 26, fuerte: true, centro: true),
            const SizedBox(height: 8),
            const Txt('Cada persona conserva su progreso, sus cursos y sus rivales.', centro: true, suave: true),
            const SizedBox(height: 14),
            for (final (archivo, nombre) in j.guardados)
              Tarjeta(
                alTocar: _ocupado ? null : () => _ir(() => App.abrirJugador(archivo)),
                child: Row(children: [
                  Icon(Icons.person_rounded, color: p.primario), const SizedBox(width: 12),
                  Expanded(child: Txt(nombre, t: 18, fuerte: true)),
                  if (archivo != j.activo)
                    IconButton(tooltip: 'Borrar a $nombre', onPressed: _ocupado ? null : () => _borrar(archivo, nombre), icon: Icon(Icons.delete_outline, color: p.suave)),
                ]),
              ),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: Boton('Jugador nuevo', _ocupado ? null : () => _ir(App.jugadorNuevo), icono: Icons.person_add_alt)),
          ]),
        ),
      ),
    );
  }
}
