import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../lichess.dart';
import '../tema.dart';
import 'inicio.dart' show conAvance;

/// Último paso del estreno: ¿a quién quiere vencer? Devuelve el usuario agregado, o null.
class PantallaPrimerRival extends StatefulWidget {
  const PantallaPrimerRival({super.key, this.api});
  final Lichess? api; // las pruebas ponen el suyo
  @override
  State<PantallaPrimerRival> createState() => _PantallaPrimerRivalState();
}

class _PantallaPrimerRivalState extends State<PantallaPrimerRival> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _agregar() async {
    final String u;
    try {
      u = Lichess.usuarioDe(_texto.text);
    } on ErrorLichess catch (e) {
      return aviso(context, e.mensaje);
    }
    FocusScope.of(context).unfocus();
    final yo = await App.i.base.meta('lichess_user') ?? '';
    if (!mounted) return;
    if (u.toLowerCase() == yo.toLowerCase()) return aviso(context, 'Ese es tu usuario. Escribe el de tu rival.');
    final r = await conAvance(context, (a) => App.i.evolucion.agregarRival(widget.api ?? App.i.api, u, avance: a));
    if (r != null && mounted) Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    return Pagina(
      titulo: 'Tu rival',
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
        const Txt('¿Tienes un rival que quieras vencer?', t: 24, fuerte: true),
        const SizedBox(height: 8),
        const Txt('Escribe su usuario de Lichess. Miro sus últimas 1.000 partidas públicas para que prepares sus aperturas y practiques contra su forma de jugar.', suave: true),
        const SizedBox(height: 18),
        TextField(
          controller: _texto, autocorrect: false, enableSuggestions: false, textInputAction: TextInputAction.go,
          onSubmitted: (_) => _agregar(),
          decoration: InputDecoration(
              hintText: 'Usuario o enlace del perfil de tu rival', filled: true, fillColor: p.tarjetaAlt,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none)),
        ),
        const SizedBox(height: 14),
        Boton('Preparar a este rival', _agregar),
        const SizedBox(height: 8),
        Boton('Ahora no', () => Navigator.pop(context), principal: false),
        const SizedBox(height: 14),
        const Txt('Después puedes agregar todos los que quieras en Rivales.', t: 13, suave: true),
      ]),
    );
  }
}
