import 'package:material_ui/material_ui.dart';

/// Paleta y piezas visuales de las apps de tatancho.com. Los colores son los de Paz Mental (Tema.java).
class Tema {
  const Tema._(this.oscuro, this.fondo, this.tarjeta, this.tarjetaAlt, this.borde, this.texto,
      this.suave, this.heroe, this.primario, this.sobrePrimario, this.acento, this.rojo, this.ambar,
      this.azul, this.violeta);
  final bool oscuro;
  final Color fondo, tarjeta, tarjetaAlt, borde, texto, suave, heroe, primario, sobrePrimario, acento,
      rojo, ambar, azul, violeta;

  static const claro = Tema._(false, Color(0xFFEEF2F1), Color(0xFFFFFFFF), Color(0xFFF1F4F3),
      Color(0xFFE0E6E4), Color(0xFF0E1A18), Color(0xFF67736F), Color(0xFF124A44), Color(0xFF124A44),
      Color(0xFFFFFFFF), Color(0xFF22C55E), Color(0xFFE5484D), Color(0xFFEFA23A), Color(0xFF3B76F0),
      Color(0xFF7C5CDB));
  static const negro = Tema._(true, Color(0xFF000000), Color(0xFF0F1514), Color(0xFF1A2321),
      Color(0xFF1F2927), Color(0xFFEFF4F3), Color(0xFF8D9A97), Color(0xFF0D3833), Color(0xFF3DBFA8),
      Color(0xFF03201B), Color(0xFF34D399), Color(0xFFF2676B), Color(0xFFF5B54F), Color(0xFF6EA2FF),
      Color(0xFFB197FC));

  static Tema de(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? negro : claro;

  ThemeData get material => ThemeData(
        brightness: oscuro ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: fondo,
        colorScheme: ColorScheme.fromSeed(
            seedColor: heroe, brightness: oscuro ? Brightness.dark : Brightness.light,
            primary: primario, onPrimary: sobrePrimario, surface: tarjeta, onSurface: texto, error: rojo),
      );

  /// Color de cada origen: se usa igual en etiquetas, flechas y progreso.
  Color fuente(String f) => switch (f) {
        'tal' => rojo, 'marshall' => ambar, 'morphy' => violeta, 'rival' => azul, _ => acento,
      };
}

const nombres = {
  'tatancho': 'Tatancho', 'tal': 'Tal', 'marshall': 'Marshall', 'morphy': 'Morphy', 'rival': 'Rival',
};

class Txt extends StatelessWidget {
  const Txt(this.s, {super.key, this.t = 15, this.suave = false, this.fuerte = false, this.color, this.centro = false});
  final String s;
  final double t;
  final bool suave, fuerte, centro;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    return Text(s,
        textAlign: centro ? TextAlign.center : null,
        style: TextStyle(
            fontSize: t, height: 1.3, color: color ?? (suave ? p.suave : p.texto),
            fontWeight: fuerte ? FontWeight.w500 : FontWeight.w400));
  }
}

class Tarjeta extends StatelessWidget {
  const Tarjeta({super.key, required this.child, this.alTocar, this.color, this.radio = 24, this.relleno = 18});
  final Widget child;
  final VoidCallback? alTocar;
  final Color? color;
  final double radio, relleno;
  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: color ?? p.tarjeta,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radio),
            side: p.oscuro && color == null ? BorderSide(color: p.borde) : BorderSide.none),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: alTocar,
            child: SizedBox(
                width: double.infinity,
                child: Padding(padding: EdgeInsets.all(relleno), child: child))),
      ),
    );
  }
}

class Etiqueta extends StatelessWidget {
  const Etiqueta(this.s, this.color, {super.key});
  final String s;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
            color: color.withValues(alpha: Tema.de(context).oscuro ? .18 : .13),
            borderRadius: BorderRadius.circular(99)),
        child: Txt(s, t: 12, fuerte: true, color: color),
      );
}

class Boton extends StatelessWidget {
  const Boton(this.s, this.alTocar, {super.key, this.principal = true, this.color, this.icono});
  final String s;
  final VoidCallback? alTocar;
  final bool principal;
  final Color? color;
  final IconData? icono;
  @override
  Widget build(BuildContext context) {
    final p = Tema.de(context);
    final fg = alTocar == null ? p.suave : (principal ? p.sobrePrimario : (color ?? p.texto));
    return Material(
      color: alTocar == null || !principal ? p.tarjetaAlt : p.primario,
      borderRadius: BorderRadius.circular(99),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              if (icono != null) ...[Icon(icono, size: 18, color: fg), const SizedBox(width: 8)],
              Flexible(child: Txt(s, fuerte: true, color: fg, centro: true)),
            ]),
          ),
        ),
      ),
    );
  }
}

class Barra extends StatelessWidget {
  const Barra(this.v, {super.key, this.color, this.alto = 8});
  final double? v;
  final Color? color;
  final double alto;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: LinearProgressIndicator(
            value: v, minHeight: alto,
            backgroundColor: Tema.de(context).tarjetaAlt,
            valueColor: AlwaysStoppedAnimation(color ?? Tema.de(context).primario)),
      );
}

/// Cifra grande con su unidad al lado, como la portada de Paz Mental.
class Cifra extends StatelessWidget {
  const Cifra(this.n, this.unidad, {super.key, this.t = 32, this.color, this.colorUnidad});
  final String n, unidad;
  final double t;
  final Color? color, colorUnidad;
  @override
  Widget build(BuildContext context) => Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Txt(n, t: t, color: color),
            const SizedBox(width: 8),
            Flexible(child: Txt(unidad, t: 14, suave: true, color: colorUnidad)),
          ]);
}

/// El caballo de la app, blanco sobre verde.
class Logo extends StatelessWidget {
  const Logo({super.key, this.t = 42});
  final double t;
  @override
  Widget build(BuildContext context) => Container(
        width: t, height: t,
        decoration: BoxDecoration(
            color: Tema.de(context).heroe, borderRadius: BorderRadius.circular(t * .28)),
        child: CustomPaint(painter: _Caballo()),
      );
}

class _Caballo extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    c.translate(s.width * .2, s.height * .2);
    c.scale(s.width * .6 / 24);
    final p = Path()
      // Mismo trazo que res/drawable/ic_caballo.xml.
      ..fillType = PathFillType.evenOdd
      ..addRRect(RRect.fromLTRBR(5, 19.6, 19.4, 22.4, const Radius.circular(.8)))
      ..moveTo(18, 18.4)
      ..lineTo(7, 18.4)
      ..cubicTo(7, 15.2, 10.4, 14, 11.2, 11.2)
      ..cubicTo(9.6, 12.2, 8.2, 12.2, 6.8, 13.6)
      ..cubicTo(5.6, 14.2, 3.8, 12.8, 4.2, 11.2)
      ..lineTo(7.6, 5.8)
      ..lineTo(8.2, 1.6)
      ..lineTo(11, 3.8)
      ..cubicTo(16.4, 4.2, 18.8, 9.6, 18, 18.4)
      ..close()
      ..addOval(Rect.fromCircle(center: const Offset(9.5, 7.6), radius: .85));
    c.drawPath(p, Paint()..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(_) => false;
}

/// Pantalla secundaria: flecha de regreso, título y contenido.
class Pagina extends StatelessWidget {
  const Pagina({super.key, required this.titulo, required this.child, this.acciones = const []});
  final String titulo;
  final Widget child;
  final List<Widget> acciones;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
              child: Row(children: [
                IconButton(
                    tooltip: 'Volver',
                    onPressed: () => Navigator.maybePop(context),
                    icon: Icon(Icons.arrow_back, color: Tema.de(context).texto)),
                Expanded(child: Txt(titulo, t: 20, fuerte: true)),
                ...acciones,
              ]),
            ),
            Expanded(child: child),
          ]),
        ),
      );
}

void aviso(BuildContext c, String s) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(s), behavior: SnackBarBehavior.floating));
