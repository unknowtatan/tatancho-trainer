import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:path/path.dart' as ruta;
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import 'base.dart';
import 'ejercicios.dart';
import 'evolucion.dart';
import 'jugadores.dart';
import 'lichess.dart';
import 'motor.dart';
import 'perfil.dart' show Perfiles;
import 'respaldo.dart';

/// Lo que comparten todas las pantallas.
class App {
  App._(this.base, this.motor) : evolucion = Evolucion(base, motor);
  static late App i;
  static Jugadores? jugadores; // null solo en las pruebas de pantallas sueltas

  final Base base;
  final Motor motor;
  final Evolucion evolucion;
  final api = Lichess();

  /// Sube cada vez que cambian los datos; las pantallas se vuelven a leer.
  final cambios = ValueNotifier(0);
  final tema = ValueNotifier('sistema');
  bool propio = true; // quien entrena es quien trae el paquete
  bool local = false; // entrena sin cuenta de Lichess
  bool presentado = true; // falso solo al estrenar la app
  bool preguntar = true; // «¿qué pensaste?» antes de mostrar el análisis
  bool vibrar = true, sonar = true;

  /// Para dibujar pantallas en las pruebas con una base y un motor de escritorio.
  Future<Coleccion>? _col;
  /// Los ejercicios se abren la primera vez que hacen falta.
  Future<Coleccion> coleccion() => _col ??= Coleccion.abrir().onError((Object e, s) {
        _col = null; // que un fallo no quede pegado
        Error.throwWithStackTrace(e, s);
      });
  void ponerColeccion(Coleccion c) => _col = Future.value(c); // para las pruebas

  @visibleForTesting
  static void paraPruebas(Base b, Motor m) => i = App._(b, m)..vibrar = false..sonar = false;

  static Future<void> iniciar() async {
    final j = jugadores ??= await Jugadores.leer(await getDatabasesPath());
    final b = await Base.abrir(j.rutaDe(j.activo));
    i = App._(b, await Motor.obtener());
    i.presentado = await b.hayPersona();
    if (i.presentado) await anotarJugador();
    i.propio = await b.meta('ajeno') != '1';
    i.local = await b.sinLichess();
    i.tema.value = await b.meta('tema') ?? 'sistema';
    i.preguntar = await b.meta('preguntar') != '0';
    i.vibrar = await b.meta('vibrar') != '0';
    i.sonar = await b.meta('sonar') != '0';
    // Lo que el libro ya sabe llega a las lecciones aunque el contenido se haya actualizado.
    i.evolucion.ensenarLibros().then((_) => i.refrescar()).ignore();
  }

  static void Function() alReiniciar = () {};

  /// Guarda en la lista a quien acaba de presentarse.
  static Future<void> anotarJugador() async => jugadores?.anotar(await i.base.meta('lichess_user') ?? 'Jugador');

  static Future<void> _cambio = Future.value();

  /// Pasa a [archivo]. Si no abre, se queda con quien estaba. Los cambios van de a uno.
  static Future<void> abrirJugador(String archivo) => _cambio = _cambio.onError((_, _) {}).then((_) async {
        final j = jugadores!, vieja = i, antes = j.activo;
        if (archivo == antes) {
          await j.abrir(archivo);
          return alReiniciar();
        }
        final estrenando = !vieja.presentado;
        vieja.motor.detener();
        await j.abrir(archivo);
        try {
          await iniciar();
        } catch (_) {
          await j.abrir(antes);
          rethrow;
        }
        alReiniciar();
        // Las pantallas de antes sueltan su base antes de cerrarla.
        await WidgetsBinding.instance.endOfFrame.timeout(const Duration(seconds: 1), onTimeout: () {});
        await vieja.base.db.close();
        // Quien no terminó de presentarse no deja nada.
        if (estrenando) await j.borrar(antes);
      });

  static Future<void> jugadorNuevo() async => abrirJugador(await jugadores!.libre());

  /// Vuelve a preguntar quién entrena. El progreso queda guardado.
  static Future<void> cerrarSesion() async {
    i.motor.detener();
    await jugadores!.cerrar();
    alReiniciar();
  }

  /// Deja [archivo], ya revisado, como base de la app y vuelve a empezar con él. Si no abre, regresa la de antes.
  Future<void> restaurarDe(String archivo) async {
    final destino = base.db.path;
    motor.detener();
    await base.db.close();
    try {
      await restaurar(archivo, destino);
      await iniciar();
    } catch (_) {
      final previa = File(ruta.join(ruta.dirname(destino), 'antes-de-restaurar.db'));
      if (await previa.exists()) await previa.rename(destino);
      await iniciar();
      rethrow;
    } finally {
      alReiniciar();
    }
  }

  void refrescar() => cambios.value++;

  Future<void> ponerTema(String t) {
    tema.value = t;
    return base.ponerMeta('tema', t);
  }

  void tacto({bool fuerte = false}) {
    if (vibrar) fuerte ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
    if (sonar) SystemSound.play(SystemSoundType.click);
  }
}

/// La pantalla no se apaga mientras Stockfish trabaja en algo largo.
void pantallaDespierta(bool si) =>
    const MethodChannel('tatancho/nativo').invokeMethod<void>('pantallaDespierta', si).ignore();
