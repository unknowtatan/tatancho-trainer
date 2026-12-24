import 'cursos.dart';
import 'errores.dart';
import 'plan.dart';
import 'saludo.dart';

/// Una broma sobre cómo juega la persona, y lo que la arregla.
class Pulla {
  const Pulla(this.frases, this.hacer);
  final List<String> frases;
  final Hacer hacer;
}

/// Bromas que salen de los datos de la persona. Cada una exige muestra: sin ella, no se dice.
/// Se burlan de la jugada, nunca de quien juega.
List<Pulla> pullas(Diagnostico d, Plan plan, {Curso? curso, int porGanar = 0}) {
  int n(Area a) => plan.hechas[a] ?? 0;
  final r = <Pulla>[], ap = curso?.nombre ?? 'la apertura';
  final sinFinales = n(Area.finales) == 0;

  // Lo que entrena y lo que evita esta semana.
  if (n(Area.aperturas) >= 3 && sinFinales) {
    final k = n(Area.aperturas);
    r.add(Pulla([
      '$k sesiones de aperturas esta semana y ninguna de finales. ¿Piensas ganar siempre en la jugada 12?',
      'Aperturas: $k. Finales: 0. Eso es ir al gimnasio y solo hacer bíceps.',
      'Muy lindo todo con $ap, pero ¿pa cuándo los finales?',
    ], Hacer.finales));
  }
  if (n(Area.aperturas) >= 3 && n(Area.errores) == 0) {
    r.add(const Pulla([
      'Mucha teoría esta semana y ni una visita a tus errores. Ellos sí te extrañan.',
      'Te sabes la apertura; tus errores también se saben tu dirección.',
    ], Hacer.errores));
  }
  if (!d.basta) return r;

  final total = d.partidas.length, tipos = d.porTipo, dc = Diagnostico([for (final g in d.partidas) if (g.curso == curso?.slug) g], const []).porFase;
  // Con jugadas de su curso se habla de él; sin ellas, de la apertura en general.
  final propio = curso != null && Fase.values.every((x) => (dc[x]?.$2 ?? 0) >= 60);
  final fases = propio ? dc : d.porFase, donde = propio ? curso.nombre : 'la apertura';
  int t(TipoError x) => tipos[x] ?? 0;
  final a = fases[Fase.apertura], m = fases[Fase.medio], f = fases[Fase.finales];
  // Se compara solo con muestra en ambos lados y una diferencia que no sea ruido.
  bool peor((double, int)? x, (double, int)? y) => x != null && y != null && x.$2 >= 60 && y.$2 >= 60 && x.$1 >= y.$1 * 1.5 && x.$1 - y.$1 >= 1;

  if (peor(f, a)) {
    r.add(Pulla([
      'Te sientes muy sólido con $donde, ¿pero pa cuándo vas a entrenar finales?',
      'Sales de la apertura como maestro y llegas al final como turista.',
      'Tu apertura lleva corbata; tu final salió en pantuflas.',
    ], Hacer.finales));
  }
  if (peor(m, a)) {
    r.add(Pulla([
      'Con $donde vas de lujo. Después se acaba el libro y empieza la película de terror.',
      'Tu apertura saluda con elegancia; tu medio juego tropieza con la alfombra.',
      'Te sabes la entrada de memoria. Hablemos del plato fuerte: el medio juego.',
    ], Hacer.tactica));
  }
  if (t(TipoError.colgada) >= 4) {
    final k = t(TipoError.colgada);
    r.add(Pulla([
      '$k piezas regaladas en $total partidas. Tus rivales te mandan saludos.',
      'Generosidad: $k piezas de obsequio en $total partidas. Hoy cerramos la fundación.',
      'Un sacrificio se calcula. Lo de esas $k piezas fue caridad.',
    ], Hacer.errores));
  }
  if (t(TipoError.ocasion) >= 4) {
    final k = t(TipoError.ocasion);
    r.add(Pulla([
      '$k veces tu rival se equivocó y lo dejaste pasar. Qué educación.',
      'Te regalaron $k oportunidades y dijiste «no, gracias». Hoy se dice que sí.',
    ], Hacer.tactica));
  }
  if (t(TipoError.mateIdo) >= 2) {
    r.add(Pulla([
      '${t(TipoError.mateIdo)} mates se te escaparon. El rey rival todavía cuenta la historia.',
      'Tenías mate y preferiste conversar. Entrenemos el remate.',
    ], Hacer.tactica));
  }
  final (conVentaja, ganadas) = d.ventajas;
  if (conVentaja >= 5 && conVentaja - ganadas >= 2 && porGanar > 0) {
    r.add(Pulla([
      'Atacas como Tal hasta que toca cobrar. ${conVentaja - ganadas} ventajas se fueron sin pagar.',
      'Estuviste mejor en $conVentaja partidas y ganaste $ganadas. Falta el último mordisco.',
    ], Hacer.ventaja));
  }
  if (d.apuro case (final con, final sin) when con >= sin * 1.5 && con - sin >= 1) {
    r.add(const Pulla([
      'Con tiempo piensas; con apuro, rezas. Hoy practicamos lo primero.',
      'Cuando el reloj aprieta, tus piezas entran en pánico. Calmémoslas con táctica.',
    ], Hacer.tactica));
  }
  final (derrotas, porTiempo, _) = d.reloj;
  if (derrotas >= 5 && porTiempo * 2 >= derrotas) {
    r.add(Pulla([
      '$porTiempo de tus $derrotas derrotas fueron por tiempo. Al reloj no le gustan los gambitos.',
      'El rival que más te gana se llama Reloj: $porTiempo de $derrotas derrotas.',
    ], Hacer.partida));
  }
  return r;
}
