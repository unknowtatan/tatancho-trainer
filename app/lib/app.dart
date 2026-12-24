import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as ruta;

import 'base.dart';
import 'ejercicios.dart';
import 'evolucion.dart';
import 'lichess.dart';
import 'motor.dart';
import 'respaldo.dart';

/// Lo que comparten todas las pantallas.
class App {
  App._(this.base, this.motor) : evolucion = Evolucion(base, motor);
  static late App i;

  final Base base;
  final Motor motor;
  final Evolucion evolucion;
  final api = Lichess();

  /// Sube cada vez que cambian los datos; las pantallas se vuelven a leer.
  final cambios = ValueNotifier(0);
  final tema = ValueNotifier('sistema');
  bool propio = true; // quien entrena es quien trae el paquete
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
    final b = await Base.abrir();
    i = App._(b, await Motor.obtener());
    i.presentado = await b.hayPersona();
    i.propio = await b.meta('ajeno') != '1';
    i.tema.value = await b.meta('tema') ?? 'sistema';
    i.preguntar = await b.meta('preguntar') != '0';
    i.vibrar = await b.meta('vibrar') != '0';
    i.sonar = await b.meta('sonar') != '0';
    // Lo que el libro ya sabe llega a las lecciones aunque el contenido se haya actualizado.
    i.evolucion.ensenarLibros().then((_) => i.refrescar()).ignore();
  }

  static void Function() alReiniciar = () {};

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
