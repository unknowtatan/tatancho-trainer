import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../perfil.dart';
import '../personaje.dart';
import '../tema.dart';
import 'estudio.dart';
import 'inicio.dart' show conAvance;
import 'partida_nivel.dart';
import 'tactica.dart';

/// El caballo, el diagrama de fortalezas y lo que se ha ganado.
class PantallaPerfil extends StatefulWidget {
  const PantallaPerfil({super.key});
  @override
  State<PantallaPerfil> createState() => _PantallaPerfilState();
}

class _PantallaPerfilState extends State<PantallaPerfil> {
  Perfil? _x;

  @override
  void initState() {
    super.initState();
    App.i.cambios.addListener(_leer);
    _leer();
  }

  @override
  void dispose() {
    App.i.cambios.removeListener(_leer);
    super.dispose();
  }

  Future<void> _leer() async {
    final b = App.i.base;
    await b.repartirPremios();
    final x = await b.perfil();
    if (mounted) setState(() => _x = x);
  }

  Future<void> _traer() async {
    final yo = _x!.nombre;
    await conAvance(context, (a) async {
      a('Trayendo tus partidas', null);
      final ps = await App.i.api.partidas(yo, max: 600, cortas: true, avance: (k) => a('$k partidas', k / 600));
      await App.i.base.db.transaction((t) => Perfiles.anotarPartidas(t, ps, yo));
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context), x = _x;
    if (x == null) return const Pagina(titulo: 'Tu perfil', child: SizedBox());
    final cerca = x.cerca, sig = x.siguienteEtapa;
    return Pagina(
      titulo: x.nombre.isEmpty ? 'Tu perfil' : x.nombre,
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
        Tarjeta(
          child: Column(children: [
            Personaje([for (final r in x.premios) if (r.puesta) r], alto: 250, etapa: x.numeroEtapa),
            const SizedBox(height: 10),
            Txt(x.etapa, t: 24, fuerte: true),
            const SizedBox(height: 2),
            Txt('${x.puntos} de ${x.premios.length * nivelesPremio} estrellas${sig == null ? '' : ' · ${sig.$1} para ${sig.$2}'}', t: 14, suave: true, centro: true),
          ]),
        ),
        if (cerca != null)
          Tarjeta(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Txt('Lo que tienes más cerca', t: 14, suave: true),
              const SizedBox(height: 4),
              Txt('${cerca.prenda.nombre}${cerca.nivel == 0 ? '' : ', estrella ${cerca.nivel + 1}'}', t: 18, fuerte: true),
              const SizedBox(height: 8),
              Barra(cerca.avance),
              const SizedBox(height: 6),
              Txt('${cerca.titulo}: ${cerca.falta}', t: 14, suave: true),
            ]),
          ),
        Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Txt('Tus fortalezas', t: 18, fuerte: true),
            const SizedBox(height: 2),
            Txt(x.general == null ? 'Elo estimado en cada parte de tu juego.'
                : x.local ? 'Elo estimado con lo que has jugado aquí. Nivel general: ${x.general}.'
                : 'Elo estimado en cada parte de tu juego. Hoy tienes ${x.general} en ${ritmoDe(x.ritmo)}.', t: 14, suave: true),
            const SizedBox(height: 8),
            Arana(x.aristas, x.inicio),
            if (x.inicio.isNotEmpty) ...[
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(width: 18, height: 3, color: p.primario), const SizedBox(width: 6), const Txt('Hoy', t: 13),
                const SizedBox(width: 18),
                for (var i = 0; i < 3; i++) Container(width: 4, height: 3, margin: const EdgeInsets.only(right: 3), color: p.ambar),
                const SizedBox(width: 3), const Txt('Cuando empezaste', t: 13),
              ]),
              const SizedBox(height: 10),
            ],
            for (final a in x.aristas) _fila(p, a),
            const SizedBox(height: 10),
            const Txt('Táctica y finales usan la escala de los ejercicios de Lichess, que no es la misma de las partidas. Blancas y negras miden tu apertura más jugada con cada color. Apertura y medio juego comparan lo que cedes por jugada con partidas reales de blitz: son estimados, no un Elo oficial.', t: 12, suave: true),
          ]),
        ),
        if (x.faltanPartidas) Padding(padding: const EdgeInsets.only(top: 12), child: Boton('Traer mis partidas de Lichess', _traer, icono: Icons.cloud_download_outlined)),
        const SizedBox(height: 22),
        const Txt('Tu armario', t: 20, fuerte: true),
        const SizedBox(height: 2),
        const Txt('Cada curso y cada fortaleza viste a tu caballo. Lo que ganas no se pierde.', t: 14, suave: true),
        for (final r in x.premios) _premio(p, x, r),
      ]),
    );
  }

  Widget _fila(Tema p, Arista a) => InkWell(
        onTap: a.elo != null ? null : () => _medir(a),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Txt(a.eje.nombre, fuerte: true),
                Txt('${a.detalle}${a.elo != null && !a.firme ? ' · pocos datos' : ''}', t: 13, suave: true),
              ]),
            ),
            const SizedBox(width: 10),
            if (a.elo == null)
              Icon(Icons.chevron_right, color: p.suave)
            else
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Txt('${a.elo}', t: 18, fuerte: true),
                if (a.margen > 0) Txt('± ${a.margen}', t: 12, suave: true),
              ]),
          ]),
        ),
      );

  /// Lleva a donde se consigue el dato que falta.
  void _medir(Arista a) {
    if (a.eje == Eje.tactica || a.eje == Eje.finales) {
      abrirExamen(context);
    } else if (_x!.local) {
      PantallaPartidaNivel.abrir(context);
    } else if (_x!.faltanPartidas && (a.eje == Eje.blancas || a.eje == Eje.negras)) {
      _traer();
    } else {
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PantallaEstudio()));
    }
  }

  Widget _premio(Tema p, Perfil x, Premio r) {
    final ganada = r.nivel > 0;
    final muestra = Premio(r.id, r.prenda, r.titulo, math.max(1, r.nivel), 0, '', color: r.color);
    return Tarjeta(
      alTocar: !ganada ? null : () async {
        await App.i.base.vestir(r, x.premios, !r.puesta);
        App.i.tacto();
        await _leer();
      },
      child: Row(children: [
        Personaje([muestra], alto: 92, etapa: 3, apagado: !ganada),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Txt(r.prenda.nombre, t: 17, fuerte: true),
            Txt(r.titulo, t: 13, suave: true),
            const SizedBox(height: 4),
            Semantics(
              label: '${r.nivel} de $nivelesPremio estrellas',
              child: Row(children: [
                for (var i = 0; i < nivelesPremio; i++) Icon(i < r.nivel ? Icons.star_rounded : Icons.star_border_rounded, size: 20, color: i < r.nivel ? p.ambar : p.suave),
              ]),
            ),
            if (r.nivel < nivelesPremio) ...[const SizedBox(height: 4), Barra(r.avance, alto: 5), const SizedBox(height: 4), Txt(r.falta, t: 13, suave: true)],
            if (ganada) Txt(r.puesta ? 'Puesta · toca para quitarla' : 'Toca para ponerla', t: 13, color: p.primario),
          ]),
        ),
      ]),
    );
  }
}

String ritmoDe(String r) => switch (r) { 'rapid' => 'rápidas', 'classical' => 'clásicas', _ => r };

/// Diagrama de araña. Una sola escala de Elo, de centro a borde; lo que falta por medir queda abierto.
class Arana extends StatelessWidget {
  const Arana(this.aristas, this.inicio, {super.key});
  final List<Arista> aristas;
  final Map<Eje, int> inicio;

  /// De 200 en 200, con al menos cuatro anillos para que unos pocos puntos no parezcan un abismo.
  static (int, int) escala(Iterable<int> vs) {
    if (vs.isEmpty) return (800, 2000);
    final a = (vs.reduce(math.min) - 250) ~/ 200 * 200;
    return (a, math.max(a + 800, (vs.reduce(math.max) + 299) ~/ 200 * 200));
  }

  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    final e = escala([for (final a in aristas) ?a.elo, ...inicio.values]);
    return Semantics(
      label: 'Diagrama de tus fortalezas. ${aristas.map((a) => '${a.eje.nombre}: ${a.elo ?? 'sin medir'}').join(', ')}',
      child: AspectRatio(aspectRatio: 1.12, child: CustomPaint(painter: _Arana(aristas, inicio, e, p, MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3), DefaultTextStyle.of(context).style))),
    );
  }
}

class _Arana extends CustomPainter {
  _Arana(this.xs, this.inicio, this.e, this.p, this.escalaTexto, this.letra);
  final TextStyle letra;
  final List<Arista> xs;
  final Map<Eje, int> inicio;
  final (int, int) e;
  final Tema p;
  final TextScaler escalaTexto;

  @override
  void paint(Canvas c, Size s) {
    final o = s.center(Offset.zero), r = math.min(s.width * .5 - 62, s.height * .5 - 38), n = xs.length;
    Offset en(int i, double f) {
      final a = -math.pi / 2 + 2 * math.pi * i / n;
      return o + Offset(math.cos(a), math.sin(a)) * r * f;
    }

    double f(int elo) => ((elo - e.$1) / (e.$2 - e.$1)).clamp(.03, 1.0);
    Path anillo(double k) => Path()..addPolygon([for (var i = 0; i < n; i++) en(i, k)], true);
    Paint linea(Color x, double w) => Paint()
      ..color = x
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeJoin = StrokeJoin.round;
    void texto(String t, Offset donde, double tam, Color col, {bool fuerte = false, double dx = .5, double dy = .5}) {
      final tp = TextPainter(
          text: TextSpan(text: t, style: letra.copyWith(fontSize: tam, height: 1.2, color: col, fontWeight: fuerte ? FontWeight.w600 : FontWeight.w400)),
          textDirection: TextDirection.ltr, textAlign: TextAlign.center, textScaler: escalaTexto)
        ..layout();
      final q = donde - Offset(tp.width * dx, tp.height * dy);
      tp.paint(c, Offset(q.dx.clamp(0, math.max(0, s.width - tp.width)), q.dy));
    }

    final anillos = [for (var v = e.$2; v > e.$1; v -= e.$2 - e.$1 > 1000 ? 400 : 200) v];
    for (final v in anillos) {
      c.drawPath(anillo((v - e.$1) / (e.$2 - e.$1)), linea(p.borde, 1));
    }
    for (var i = 0; i < n; i++) {
      c.drawLine(o, en(i, 1), linea(p.borde, 1));
    }
    // Hoy: solo se rellena si está todo medido; si no, se unen los vecinos que sí lo están.
    final pts = [for (final (i, a) in xs.indexed) a.elo == null ? null : en(i, f(a.elo!))];
    if (!pts.contains(null)) {
      c.drawPath(Path()..addPolygon(pts.nonNulls.toList(), true), Paint()..color = p.primario.withValues(alpha: .2));
    }
    // Al empezar, a trazos.
    final viejos = [for (final (i, a) in xs.indexed) inicio[a.eje] == null ? null : en(i, f(inicio[a.eje]!))];
    for (var i = 0; i < n; i++) {
      final a = viejos[i], b = viejos[(i + 1) % n];
      if (a == null || b == null) continue;
      final largo = (b - a).distance;
      for (var d = 0.0; d < largo; d += 8) {
        c.drawLine(Offset.lerp(a, b, d / largo)!, Offset.lerp(a, b, math.min(1, (d + 4) / largo))!, linea(p.ambar, 2));
      }
    }
    for (var i = 0; i < n; i++) {
      final a = pts[i], b = pts[(i + 1) % n];
      if (a != null && b != null) c.drawLine(a, b, linea(p.primario, 2));
    }
    for (final a in pts.nonNulls) {
      c.drawCircle(a, 6, Paint()..color = p.tarjeta);
      c.drawCircle(a, 4.5, Paint()..color = p.primario);
    }
    for (final v in anillos) {
      final q = Offset(o.dx + 3, o.dy - r * (v - e.$1) / (e.$2 - e.$1));
      texto('$v', q, 10, p.suave, dx: 0, dy: 0);
    }
    for (final (i, a) in xs.indexed) {
      final q = en(i, 1), dx = (q.dx - o.dx).abs() < 2 ? .5 : q.dx > o.dx ? 0.0 : 1.0, dy = (q.dx - o.dx).abs() >= 2 ? .5 : q.dy < o.dy ? 1.0 : 0.0;
      final d = (q - o) / r * 8;
      texto('${a.eje.nombre}\n${a.elo ?? '–'}', q + d, 13, a.elo == null ? p.suave : p.texto, fuerte: true, dx: dx, dy: dy);
    }
  }

  @override
  bool shouldRepaint(_Arana o) => true;
}

/// Aviso de lo recién ganado, con el caballo ya vestido.
Future<void> celebrar(BuildContext c, List<Premio> nuevos) async {
  final x = await App.i.base.perfil();
  if (!c.mounted) return;
  App.i.tacto(fuerte: true);
  final ver = await showDialog<bool>(
    context: c,
    builder: (d) => AlertDialog(
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Personaje([for (final r in x.premios) if (r.puesta) r], alto: 200, etapa: x.numeroEtapa),
          const SizedBox(height: 12),
          Txt(nuevos.length == 1 ? '¡Ganaste algo!' : '¡Ganaste ${nuevos.length} cosas!', t: 22, fuerte: true, centro: true),
          const SizedBox(height: 8),
          for (final r in nuevos.take(6))
            Padding(padding: const EdgeInsets.only(bottom: 4), child: Txt('${r.prenda.nombre} ${'★' * r.nivel} · ${r.titulo}', centro: true)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Seguir')),
        TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Ver mi perfil')),
      ],
    ),
  );
  if (ver == true && c.mounted) await Navigator.push(c, MaterialPageRoute<void>(builder: (_) => const PantallaPerfil()));
}
