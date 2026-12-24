import 'base.dart';
import 'frases.dart';
import 'plan.dart';
import 'pullas.dart';

/// Qué hacer al tocar una sugerencia.
enum Hacer { curso, errores, ventaja, estudiar, tactica, finales, partida, repaso }

class Idea {
  const Idea(this.texto, this.boton, this.hacer);
  final String texto, boton;
  final Hacer hacer;
}

String saludo(DateTime h) => h.hour < 5 || h.hour >= 19 ? 'Buenas noches' : h.hour < 12 ? 'Buenos días' : 'Buenas tardes';

/// Lo que se lee bajo el saludo y, si viene de una broma sobre su juego, la actividad que la acompaña.
/// En una fecha especial solo hablan sus frases; los demás días, la mitad de las veces habla de cómo juega.
(String, Hacer?) apertura(DateTime f, int azar, List<Pulla> propias, {String? curso}) {
  if (propias.isEmpty || frasesDeFecha(f).isNotEmpty || azar.isOdd) return (fraseDe(f, azar, curso: curso), null);
  final p = propias[azar ~/ 2 % propias.length];
  return (p.frases[azar ~/ 2 ~/ propias.length % p.frases.length], p.hacer);
}

/// Lo que el entrenador propone hoy. Cada frase sale de un dato real: si no hay dato, no hay frase.
/// [vez] elige cómo se dice. [antes] pone esa de primera. Si no, la primera es la que más conviene según el plan; las demás rotan cada día.
List<Idea> ideas(Resumen r, Plan plan, {int porGanar = 0, String? curso, bool conNivel = false, required int dia, int vez = 0, Hacer? antes}) {
  final g = porGanar, e = r.erroresHoy, k = r.pendientes;
  Idea di(String clave, String boton, Hacer h, {int? n}) => Idea(proponer(clave, vez, n: n, curso: curso ?? ''), boton, h);
  final m = <Hacer, Idea>{
    if (g > 0) Hacer.ventaja: di('ventaja', 'Ganar lo ganado', Hacer.ventaja, n: g),
    if (e > 0) Hacer.errores: di('errores', 'Corregir mis errores', Hacer.errores, n: e),
    if (r.errores == 0) Hacer.estudiar: di('estudiar', 'Estudiar mis partidas', Hacer.estudiar),
    Hacer.tactica: conNivel ? di('tactica', 'Entrenar táctica', Hacer.tactica) : di('examen', 'Hacer el examen', Hacer.tactica),
    if (conNivel) Hacer.finales: di('finales', 'Entrenar finales', Hacer.finales),
    Hacer.partida: di('partida', 'Analizar mi última partida', Hacer.partida),
    if (curso != null) Hacer.curso: di('curso', 'Entrenar $curso', Hacer.curso)
    else if (k > 0) Hacer.repaso: di('repaso', 'Repasar', Hacer.repaso, n: k),
  };
  final primero = switch (plan.sigue) {
    Area.errores => porGanar > 0 && dia.isEven ? Hacer.ventaja : r.errores == 0 ? Hacer.estudiar : Hacer.errores,
    Area.tactica => Hacer.tactica, Area.finales => conNivel ? Hacer.finales : Hacer.tactica, Area.partidas => Hacer.partida,
    Area.aperturas => curso == null ? Hacer.repaso : Hacer.curso, null => null,
  };
  final p = m.remove(m.containsKey(antes) ? antes : primero), resto = m.values.toList();
  final giro = resto.isEmpty ? 0 : dia % resto.length;
  return [?p, ...resto.skip(giro), ...resto.take(giro)];
}
