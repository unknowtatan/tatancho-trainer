import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../libro.dart' show Libro;
import '../lichess.dart';
import '../tema.dart';
import 'cursos.dart';
import 'inicio.dart' show conAvance;
import 'libro.dart';
import 'primer_rival.dart';
import 'rivales.dart' show PantallaRival;
import 'sin_lichess.dart';

/// Lo primero al estrenar la app: saber a quién va a entrenar.
class Bienvenida extends StatefulWidget {
  const Bienvenida(this.alEntrar, {super.key, this.api});
  final VoidCallback alEntrar;
  final Lichess? api; // las pruebas ponen el suyo
  @override
  State<Bienvenida> createState() => _BienvenidaState();
}

class _BienvenidaState extends State<Bienvenida> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    final b = App.i.base, api = widget.api ?? App.i.api;
    final String u;
    try {
      u = Lichess.usuarioDe(_texto.text);
    } on ErrorLichess catch (e) {
      return aviso(context, e.mensaje);
    }
    FocusScope.of(context).unfocus();
    // Ya tiene su progreso en este celular: se abre ese en vez de empezar otro.
    if (App.jugadores?.archivoDe(u) case final String ya) return App.abrirJugador(ya);
    // La persona de este paquete ya trae su historia adentro: no necesita internet.
    if (await b.esDelPaquete(u)) {
      await b.empezarCon(u);
      if (!mounted) return;
      final nav = Navigator.of(context);
      widget.alEntrar();
      return _seguir(nav, null, api);
    }
    if (!mounted) return;
    final nav = Navigator.of(context);
    List<PartidaLichess>? partidas;
    final nombre = await conAvance(context, (a) async {
      a('Buscando a $u en Lichess', null);
      final n = (await api.usuario(u))['username'] as String? ?? u;
      await b.empezarCon(n);
      App.i.propio = false;
      App.i.local = false;
      try {
        a('Trayendo tus partidas recientes', null);
        final ps = await api.partidas(n, max: 600, cortas: true, avance: (k) => a('$k partidas', k / 600));
        await App.i.evolucion.incorporar(ps, n, avance: a);
        partidas = ps;
      } on ErrorLichess {
        // Ya se sabe quién es; las partidas se pueden traer después desde el Laboratorio.
      }
      return n;
    });
    if (nombre == null || !mounted) return;
    if (partidas == null) aviso(context, 'No pude traer tus partidas. Inténtalo luego en Inicio, con «Agregar curso».');
    widget.alEntrar();
    await _seguir(nav, partidas, api);
  }

  /// Con sus partidas ya se sabe qué juega: se le ofrecen cursos, luego un rival, y al final empieza a trabajar.
  static Future<void> _seguir(NavigatorState nav, List<PartidaLichess>? partidas, Lichess api) async {
    Libro? libro;
    if (partidas != null) {
      libro = await nav.push(MaterialPageRoute<Libro>(builder: (_) => PantallaCursos(partidas: partidas, estreno: true)));
    }
    if (!nav.mounted) return;
    final rival = await nav.push(MaterialPageRoute<String>(builder: (_) => PantallaPrimerRival(api: api)));
    if (!nav.mounted) return;
    if (libro case final Libro l) {
      nav.push(MaterialPageRoute<void>(builder: (_) => PantallaLibro(l, calcular: true)));
    } else if (rival != null) {
      nav.push(MaterialPageRoute<void>(builder: (_) => PantallaRival(rival)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
            const Center(child: Logo()),
            const SizedBox(height: 18),
            const Txt('¿A quién voy a entrenar?', t: 26, fuerte: true, centro: true),
            const SizedBox(height: 8),
            const Txt('Escribe tu usuario de Lichess. Con tus partidas públicas sabré qué juegas, dónde fallas y qué repasar primero.', centro: true, suave: true),
            const SizedBox(height: 20),
            TextField(
              controller: _texto, autocorrect: false, enableSuggestions: false, textInputAction: TextInputAction.go,
              onSubmitted: (_) => _entrar(),
              decoration: InputDecoration(
                  hintText: 'Usuario o enlace de tu perfil', filled: true, fillColor: p.tarjetaAlt,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none)),
            ),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, child: Boton('Empezar', _entrar)),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: Boton('No tengo Lichess', () => Navigator.push(context, MaterialPageRoute<void>(
                builder: (_) => PantallaSinLichess(widget.alEntrar))), principal: false)),
            if (App.jugadores?.guardados.isNotEmpty ?? false)
              TextButton(onPressed: App.cerrarSesion, child: Txt('Abrir un jugador guardado', color: p.primario)),
            const SizedBox(height: 14),
            const Txt('No pide contraseña ni crea cuentas. Lo que baja se queda en este celular.', t: 13, suave: true, centro: true),
          ]),
        ),
      ),
    );
  }
}
