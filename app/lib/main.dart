// Tatancho Trainer: entrena tus aperturas de ataque con tus partidas y Stockfish.
// Copyright (C) 2026 Jhonatan Gutiérrez
//
// Software libre bajo la GNU General Public License, versión 3 o posterior. Se distribuye sin
// ninguna garantía. Texto completo en el archivo LICENSE o en <https://www.gnu.org/licenses/>.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'base.dart';
import 'pantallas/bienvenida.dart';
import 'pantallas/inicio.dart';
import 'pantallas/jugadores.dart';
import 'pantallas/laboratorio.dart';
import 'pantallas/rivales.dart';
import 'pantallas/perfil.dart';
import 'perfil.dart';
import 'personaje.dart';
import 'tema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Stockfish'], await rootBundle.loadString('assets/STOCKFISH.txt'));
  });
  Object? error;
  try {
    await App.iniciar();
  } catch (e) {
    error = e;
  }
  App.alReiniciar = () => runApp(Raiz(key: UniqueKey()));
  runApp(error == null ? const Raiz() : _Error(error));
}

class _Error extends StatelessWidget {
  const _Error(this.e);
  final Object e;
  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(body: SafeArea(child: Padding(padding: const EdgeInsets.all(24), child: SelectableText('No se pudo abrir la base de lecciones.\n\n$e')))),
      );
}

class Raiz extends StatelessWidget {
  const Raiz({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: App.i.tema,
        builder: (_, t, _) => MaterialApp(
          title: 'Tatancho Trainer',
          debugShowCheckedModeBanner: false,
          theme: Tema.claro.material,
          darkTheme: Tema.negro.material,
          themeMode: switch (t) { 'claro' => ThemeMode.light, 'oscuro' => ThemeMode.dark, _ => ThemeMode.system },
          home: const Entrada(),
        ),
      );
}

/// Quién entrena, si se cerró la sesión; la bienvenida la primera vez; después, directo a entrenar.
class Entrada extends StatefulWidget {
  const Entrada({super.key});
  @override
  State<Entrada> createState() => _EntradaState();
}

class _EntradaState extends State<Entrada> {
  @override
  Widget build(BuildContext context) => App.jugadores?.cerrada ?? false
      ? const PantallaJugadores()
      : App.i.presentado
      ? const Marco()
      : Bienvenida(() {
          App.i.presentado = true;
          App.anotarJugador().ignore();
          if (mounted) setState(() {});
        });
}

/// Encabezado, pestaña actual y navegación flotante.
class Marco extends StatefulWidget {
  const Marco({super.key});
  @override
  State<Marco> createState() => _MarcoState();
}

class _MarcoState extends State<Marco> {
  var _i = 0;
  Resumen? _r;
  List<Map<String, Object?>> _ap = const [], _rivales = const [];
  final _scroll = ScrollController();
  Perfil? _perfil;
  final _porCelebrar = <Premio>[];
  bool _celebrando = false;

  static const _tabs = [
    (Icons.home_rounded, 'Inicio'), (Icons.groups_rounded, 'Rivales'), (Icons.science_rounded, 'Laboratorio'),
    (Icons.bar_chart_rounded, 'Progreso'), (Icons.tune_rounded, 'Ajustes'),
  ];

  @override
  void initState() {
    super.initState();
    App.i.cambios.addListener(_leer);
    _leer();
  }

  @override
  void dispose() {
    App.i.cambios.removeListener(_leer);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _leer() async {
    final b = App.i.base;
    final r = await b.resumen(), a = await b.aperturas(), v = await b.rivales();
    final nuevos = await b.repartirPremios(), perfil = await b.perfil();
    if (mounted) {
      setState(() {
        _r = r;
        _ap = a;
        _rivales = v;
        _perfil = perfil;
      });
      // Solo con el inicio a la vista: nunca encima de una lección o una partida.
      _porCelebrar.addAll(nuevos);
      _celebrar();
    }
  }

  /// Los premios se anuncian al volver al inicio, no en medio de lo que se está haciendo.
  Future<void> _celebrar() async {
    if (_celebrando || _porCelebrar.isEmpty) return;
    _celebrando = true;
    try {
      while (mounted && !(ModalRoute.of(context)?.isCurrent ?? true)) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
      if (!mounted) return;
      final ps = [..._porCelebrar];
      _porCelebrar.clear();
      await celebrar(context, ps);
    } finally {
      _celebrando = false;
    }
  }

  /// La cara del caballo abre el perfil.
  Widget _avatar(Tema p) => Tooltip(
        message: 'Tu perfil',
        child: Material(
          color: p.heroe, borderRadius: BorderRadius.circular(16), clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PantallaPerfil())),
            child: SizedBox(
              width: 52, height: 52,
              child: OverflowBox(
                alignment: Alignment.topCenter, maxHeight: 110, maxWidth: 92,
                child: Personaje([for (final r in _perfil?.premios ?? const <Premio>[]) if (r.puesta) r], alto: 98, etapa: _perfil?.numeroEtapa ?? 0),
              ),
            ),
          ),
        ),
      );

  void _ir(int i) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _i = i);
  }

  String get _fecha {
    const m = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
    final d = DateTime.now();
    return '${d.day} de ${m[d.month - 1]} de ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    final borde = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (p.oscuro ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: const Color(0x00000000), systemNavigationBarColor: const Color(0x00000000)),
      child: Scaffold(
        body: Stack(children: [
          if (_r != null)
            ListView(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(18, borde.top + 10, 18, borde.bottom + 110),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
                  child: Row(children: [
                    _avatar(p),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Txt('Tatancho Trainer', t: 20, fuerte: true), Txt(_fecha, t: 13, suave: true)])),
                    Material(
                      color: p.tarjeta, shape: const CircleBorder(),
                      child: IconButton(
                          tooltip: p.oscuro ? 'Cambiar a tema blanco' : 'Cambiar a tema negro',
                          onPressed: () => App.i.ponerTema(p.oscuro ? 'claro' : 'oscuro'),
                          icon: Icon(p.oscuro ? Icons.light_mode_outlined : Icons.dark_mode, color: p.texto, size: 22)),
                    ),
                  ]),
                ),
                if (_i > 0) Padding(padding: const EdgeInsets.only(top: 12), child: Txt(_tabs[_i].$2, t: 28, fuerte: true)),
                switch (_i) {
                  0 => Inicio(_r!, irAProgreso: () => _ir(3)),
                  1 => Rivales(_rivales),
                  2 => const Laboratorio(),
                  3 => Progreso(_r!, _ap),
                  _ => const Ajustes(),
                },
              ],
            ),
          // Franja bajo la barra de estado: el contenido pasa por debajo sin tapar el reloj.
          IgnorePointer(
            child: Container(
              height: borde.top + 12,
              decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  colors: [p.fondo, p.fondo, p.fondo.withValues(alpha: 0)])),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: borde.bottom + 14),
              child: Material(
                color: p.tarjeta, elevation: 10,
                shape: StadiumBorder(side: p.oscuro ? BorderSide(color: p.borde) : BorderSide.none),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final (i, (icono, nombre)) in _tabs.indexed)
                      Semantics(
                        button: true, selected: i == _i, label: nombre, excludeSemantics: true,
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => _ir(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            height: 48,
                            padding: EdgeInsets.symmetric(horizontal: i == _i ? 16 : 13),
                            decoration: BoxDecoration(color: i == _i ? p.primario : null, borderRadius: BorderRadius.circular(99)),
                            child: Row(children: [
                              Icon(icono, size: 22, color: i == _i ? p.sobrePrimario : p.suave),
                              if (i == _i) ...[const SizedBox(width: 8), Txt(nombre, t: 14, fuerte: true, color: p.sobrePrimario)],
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
