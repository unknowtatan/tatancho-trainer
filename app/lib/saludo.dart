import 'dart:math' as math;

import 'base.dart';
import 'plan.dart';

/// Qué hacer al tocar una sugerencia.
enum Hacer { curso, errores, ventaja, estudiar, tactica, finales, partida, repaso }

class Idea {
  const Idea(this.texto, this.boton, this.hacer);
  final String texto, boton;
  final Hacer hacer;
}

/// Cambia en cada inicio de la app, para que no salude siempre igual.
final inicioDeApp = math.Random().nextInt(1 << 20);

String saludo(DateTime h) => h.hour < 5 || h.hour >= 19 ? 'Buenas noches' : h.hour < 12 ? 'Buenos días' : 'Buenas tardes';

/// Lo que el entrenador propone hoy. Cada frase sale de un dato real: si no hay dato, no hay frase.
/// [vez] elige cómo se dice. La primera es la que más conviene según el plan; las demás rotan cada día.
List<Idea> ideas(Resumen r, Plan plan, {int porGanar = 0, String? curso, bool conNivel = false, required int dia, int vez = 0}) {
  String n(int x, String uno, String varios) => '$x ${x == 1 ? uno : varios}';
  String di(List<String> frases) => frases[vez % frases.length];
  final g = porGanar, e = r.erroresHoy, k = r.pendientes;
  final m = <Hacer, Idea>{
    if (g > 0)
      Hacer.ventaja: Idea(di([
        'Hay ${n(g, 'partida', 'partidas')} en que estuviste mejor y no ganaste. ¿Jugamos una hasta ganarla?',
        'Tengo ${n(g, 'ventaja tuya', 'ventajas tuyas')} sin cobrar. ¿Vamos por una?',
        'Ya sabes conseguir ventaja; falta rematar. ${g == 1 ? 'Te espera una posición' : 'Te esperan $g posiciones'}.',
      ]), 'Ganar lo ganado', Hacer.ventaja),
    if (e > 0)
      Hacer.errores: Idea(di([
        'Hoy ${e == 1 ? 'vuelve' : 'vuelven'} ${n(e, 'error tuyo', 'errores tuyos')}. ¿Los corregimos?',
        '${n(e, 'posición', 'posiciones')} de tus partidas ${e == 1 ? 'quiere' : 'quieren'} la revancha.',
        'Repetir un error cuesta más que cometerlo. Para hoy hay $e.',
      ]), 'Corregir mis errores', Hacer.errores),
    if (r.errores == 0)
      Hacer.estudiar: const Idea('Todavía no conozco tus errores. ¿Reviso tus últimas partidas?', 'Estudiar mis partidas', Hacer.estudiar),
    Hacer.tactica: conNivel
        ? Idea(di([
            'Ocho ejercicios a tu nivel y listo. ¿Afinamos la táctica?',
            'Jaques, capturas y amenazas: calentemos el ojo con ocho ejercicios.',
            '¿Encuentras ocho golpes seguidos? Vamos a verlo.',
          ]), 'Entrenar táctica', Hacer.tactica)
        : const Idea('Con 12 ejercicios sé por dónde empezar contigo. ¿Hacemos el examen?', 'Hacer el examen', Hacer.tactica),
    if (conNivel)
      Hacer.finales: Idea(di([
        'Cuando quedan pocas piezas, cada tiempo cuenta. ¿Practicamos unos finales?',
        'Hoy, tablero casi vacío: reyes, peones y precisión.',
      ]), 'Entrenar finales', Hacer.finales),
    Hacer.partida: Idea(di([
      '¿Jugaste hace poco? Miremos juntos dónde cambió la partida.',
      'Cuéntame tu última partida: tú señalas el momento clave y yo te muestro el mío.',
    ]), 'Analizar mi última partida', Hacer.partida),
    if (curso != null)
      Hacer.curso: Idea(di(['¿Seguimos con $curso?', 'Hoy toca afilar $curso. ¿Empezamos?', 'Un rato de $curso y sales con una idea nueva.']),
          'Entrenar $curso', Hacer.curso)
    else if (k > 0)
      Hacer.repaso: Idea('${n(k, 'línea pide', 'líneas piden')} repaso. ¿Las refrescamos?', 'Repasar', Hacer.repaso),
  };
  final primero = switch (plan.sigue) {
    Area.errores => porGanar > 0 && dia.isEven ? Hacer.ventaja : r.errores == 0 ? Hacer.estudiar : Hacer.errores,
    Area.tactica => Hacer.tactica, Area.finales => conNivel ? Hacer.finales : Hacer.tactica, Area.partidas => Hacer.partida,
    Area.aperturas => curso == null ? Hacer.repaso : Hacer.curso, null => null,
  };
  final p = m.remove(primero), resto = m.values.toList();
  final giro = resto.isEmpty ? 0 : dia % resto.length;
  return [?p, ...resto.skip(giro), ...resto.take(giro)];
}
