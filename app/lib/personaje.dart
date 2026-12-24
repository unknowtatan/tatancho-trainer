import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'perfil.dart';

/// Color de la prenda de cada curso: los cuatro maestros primero.
const coloresCurso = [
  Color(0xFFF28C28), Color(0xFF3B76F0), Color(0xFFE5484D), Color(0xFF7C5CDB),
  Color(0xFF17A398), Color(0xFFE0A21B), Color(0xFFD9568E), Color(0xFF5B8C3A),
];
const _oro = Color(0xFFF2C230), _blanco = Color(0xFFFFFFFF), _tinta = Color(0xFF2A1E19);

/// El caballo de cada persona, con lo que ha ganado puesto.
class Personaje extends StatelessWidget {
  const Personaje(this.puestas, {super.key, this.alto = 240, this.etapa = 2, this.apagado = false});
  final List<Premio> puestas;
  final double alto;
  final int etapa; // 0 potrillo … 4 leyenda: crece y al final lleva corona
  final bool apagado;

  @override
  Widget build(BuildContext context) {
    final w = Semantics(
      label: puestas.isEmpty ? 'Tu caballo' : 'Tu caballo con ${puestas.map((p) => p.prenda.nombre.toLowerCase()).join(', ')}',
      child: SizedBox(width: alto * 200 / 240, height: alto, child: CustomPaint(painter: _Dibujo(puestas, etapa))),
    );
    if (!apagado) return w;
    return Opacity(
      opacity: .35,
      child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([.3, .59, .11, 0, 0, .3, .59, .11, 0, 0, .3, .59, .11, 0, 0, 0, 0, 0, 1, 0]), child: w),
    );
  }
}

class _Dibujo extends CustomPainter {
  _Dibujo(this.ps, this.etapa);
  final List<Premio> ps;
  final int etapa;

  static const _pelo = Color(0xFFB97745), _sombra = Color(0xFF9A5F34), _hocico = Color(0xFFEBCBA6), _crin = Color(0xFF3A2820);

  Premio? _de(Prenda p) => ps.where((x) => x.prenda == p).firstOrNull;
  static Paint _f(Color c) => Paint()..color = c;
  static Paint _l(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  static Color _osc(Color c, [double t = .22]) => Color.lerp(c, const Color(0xFF000000), t)!;

  /// El detalle de cada nivel: nada, blanco, dorado.
  static Color? _borde(int n) => n >= 3 ? _oro : n == 2 ? _blanco : null;

  static Path _curva(List<double> p) {
    final r = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i + 5 < p.length; i += 6) {
      r.cubicTo(p[i], p[i + 1], p[i + 2], p[i + 3], p[i + 4], p[i + 5]);
    }
    return r;
  }

  static RRect _r(double x, double y, double x2, double y2, double r) => RRect.fromLTRBR(x, y, x2, y2, Radius.circular(r));

  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.scale(s.width / 200, s.height / 240);
    c.drawOval(const Rect.fromLTRB(52, 226, 148, 238), _f(const Color(0x33000000)));
    final k = const [.82, .87, .92, .96, .96][etapa.clamp(0, 4)];
    c.translate(100 * (1 - k), 232 * (1 - k));
    c.scale(k);
    _espalda(c);
    // Cola
    c.drawPath(_curva([134, 178, 168, 168, 172, 200, 158, 216, 162, 196, 150, 194, 132, 192])..close(), _f(_crin));
    _piernas(c);
    _torso(c);
    _cuello(c);
    _cabeza(c);
    c.restore();
  }

  void _espalda(Canvas c) {
    if (_de(Prenda.capa) case final Premio p) {
      const col = Color(0xFF124A44);
      final f = _curva([72, 132, 58, 160, 46, 190, 40, 214, 70, 224, 130, 224, 160, 214, 154, 190, 142, 160, 128, 132])..close();
      c.drawPath(f, _f(col));
      if (_borde(p.nivel) case final Color b) c.drawPath(_curva([40, 214, 70, 224, 130, 224, 160, 214]), _l(b, 4));
    }
    if (_de(Prenda.mochila) case final Premio p) {
      c.drawRRect(_r(46, 122, 154, 190, 20), _f(const Color(0xFF30363D)));
      if (_borde(p.nivel) case final Color b) c.drawRRect(_r(48, 124, 152, 188, 18), _l(b, 2.5));
    }
  }

  void _piernas(Canvas c) {
    for (final x in [75.0, 105.0]) {
      c.drawRRect(_r(x, 180, x + 20, 226, 8), _f(x < 100 ? _sombra : _pelo));
      c.drawRRect(_r(x - 1, 216, x + 21, 231, 5), _f(_crin));
    }
    if (_de(Prenda.tenis) case final Premio p) {
      for (final (x, d) in [(73.0, -1.0), (103.0, 1.0)]) {
        const col = Color(0xFF22A06B);
        final a = d < 0 ? x - 8 : x, b = d < 0 ? x + 24 : x + 32;
        c.drawRRect(RRect.fromLTRBAndCorners(a, 210, b, 230, topLeft: Radius.circular(d < 0 ? 12 : 6), topRight: Radius.circular(d < 0 ? 6 : 12)), _f(col));
        c.drawRRect(_r(a - 1, 227, b + 1, 233, 3), _f(_blanco));
        c.drawLine(Offset(x + 6, 215), Offset(x + 16, 215), _l(_blanco, 2));
        if (_borde(p.nivel) case final Color z) c.drawLine(Offset(x + 5, 222), Offset(x + 18, 218), _l(z, 3));
      }
    }
  }

  void _torso(Canvas c) {
    final hoodie = _de(Prenda.hoodie), camiseta = hoodie == null ? _de(Prenda.camiseta) : null;
    final ropa = hoodie ?? camiseta, col = ropa == null ? null : coloresCurso[ropa.color % coloresCurso.length];
    final cuerpo = _r(66, 124, 134, 194, 24);
    const izq = [Offset(72, 142), Offset(50, 176)], der = [Offset(128, 142), Offset(150, 176)];
    c.drawRRect(cuerpo, _f(_pelo));
    if (ropa == null) c.drawOval(const Rect.fromLTRB(80, 144, 120, 190), _f(_hocico));
    if (col != null) {
      c.drawRRect(_r(64, 124, 136, hoodie != null ? 196 : 188, 22), _f(col));
    }
    for (final [a, b] in [izq, der]) {
      c.drawLine(a, b, _l(_sombra, 19));
      if (col != null) c.drawLine(a, hoodie != null ? Offset.lerp(a, b, .86)! : Offset.lerp(a, b, .34)!, _l(_osc(col, .12), 23));
      c.drawCircle(b, 10, _f(_crin));
    }
    if (hoodie != null) {
      c.drawRRect(_r(82, 162, 118, 184, 8), _f(_osc(col!, .16)));
      c.drawLine(const Offset(91, 134), const Offset(90, 154), _l(_blanco, 2.5));
      c.drawLine(const Offset(109, 134), const Offset(110, 154), _l(_blanco, 2.5));
      c.drawRRect(_r(66, 189, 134, 196, 3), _f(_borde(hoodie.nivel) ?? _osc(col)));
    } else if (camiseta != null) {
      final z = _borde(camiseta.nivel) ?? _osc(col!, .3);
      // Un rayo en el pecho.
      c.drawPath(Path()..addPolygon(const [Offset(104, 146), Offset(90, 166), Offset(99, 166), Offset(95, 182), Offset(111, 160), Offset(101, 160)], true), _f(z));
    }
    if (_de(Prenda.mochila) != null) {
      for (final x in [78.0, 122.0]) {
        c.drawLine(Offset(x, 128), Offset(x, 172), _l(const Color(0xFF30363D), 7));
      }
    }
    if (_de(Prenda.guantes) case final Premio p) {
      final g = coloresCurso[p.color % coloresCurso.length];
      for (final (o, d) in [(izq[1], -1.0), (der[1], 1.0)]) {
        c.drawCircle(o.translate(0, 3), 13.5, _f(g));
        c.drawCircle(o.translate(-d * 11, -1), 5.5, _f(g));
        c.save();
        c.translate(o.dx - d * 4, o.dy - 9);
        c.rotate(d * -.57);
        c.drawRRect(_r(-12, -4, 12, 4, 3), _f(_borde(p.nivel) ?? _osc(g)));
        c.restore();
      }
    }
  }

  void _cuello(Canvas c) {
    if (_de(Prenda.capa) case final Premio p) {
      c.drawRRect(_r(70, 121, 130, 133, 6), _f(const Color(0xFF1B6B62)));
      c.drawCircle(const Offset(100, 130), 6, _f(_borde(p.nivel) ?? const Color(0xFF34D399)));
    }
    if (_de(Prenda.hoodie) case final Premio p) {
      c.drawOval(const Rect.fromLTRB(60, 108, 140, 140), _f(_osc(coloresCurso[p.color % coloresCurso.length], .2)));
    }
    if (_de(Prenda.cadena) case final Premio p) {
      final m = p.nivel >= 3 ? _oro : p.nivel == 2 ? const Color(0xFFD5DCE2) : const Color(0xFFC98A4B);
      c.drawPath(_curva([76, 124, 80, 150, 120, 150, 124, 124]), _l(m, 3.5));
      // Un rey pequeño.
      c.drawRRect(_r(93, 150, 107, 164, 3), _f(m));
      c.drawLine(const Offset(100, 141), const Offset(100, 150), _l(m, 3));
      c.drawLine(const Offset(96, 145), const Offset(104, 145), _l(m, 3));
      c.drawRRect(_r(90, 162, 110, 167, 2), _f(_osc(m, .15)));
    }
  }

  void _cabeza(Canvas c) {
    for (final d in [-1.0, 1.0]) {
      double x(double v) => 100 + d * v;
      c.drawPath(_curva([x(16), 40, x(18), 14, x(30), 6, x(36), 6, x(44), 16, x(44), 34, x(36), 48])..close(), _f(_pelo));
      c.drawPath(_curva([x(24), 38, x(25), 24, x(30), 16, x(34), 15, x(38), 24, x(37), 34, x(32), 42])..close(), _f(_hocico));
    }
    // Crin a los lados
    c.drawOval(const Rect.fromLTRB(54, 34, 78, 96), _f(_crin));
    c.drawOval(const Rect.fromLTRB(122, 34, 146, 96), _f(_crin));
    final cara = _curva([100, 28, 130, 28, 142, 48, 138, 72, 136, 90, 132, 124, 100, 126, 68, 124, 64, 90, 62, 72, 58, 48, 70, 28, 100, 28]);
    c.drawPath(cara, _f(_pelo));
    c.drawOval(const Rect.fromLTRB(70, 84, 130, 128), _f(_hocico));
    // Lucero en la frente
    c.drawPath(_curva([100, 50, 108, 58, 106, 78, 100, 86, 94, 78, 92, 58, 100, 50]), _f(_hocico));
    for (final x in [81.0, 119.0]) {
      c.drawOval(Rect.fromCenter(center: Offset(x, 70), width: 15, height: 19), _f(_blanco));
      c.drawOval(Rect.fromCenter(center: Offset(x, 71), width: 11, height: 15), _f(_tinta));
      c.drawCircle(Offset(x + 2.5, 67), 2.6, _f(_blanco));
    }
    c.drawOval(const Rect.fromLTRB(85, 97, 91, 104), _f(_sombra));
    c.drawOval(const Rect.fromLTRB(109, 97, 115, 104), _f(_sombra));
    c.drawPath(_curva([86, 111, 92, 119, 108, 119, 114, 111]), _l(_tinta, 2.8));
    // Flequillo
    if (_de(Prenda.cachucha) == null) {
      c.drawPath(_curva([82, 32, 92, 14, 118, 16, 120, 32, 116, 40, 112, 44, 106, 58, 104, 48, 100, 46, 98, 44, 96, 52, 92, 54, 86, 56, 88, 46, 84, 40, 82, 32]), _f(_crin));
    }
    if (_de(Prenda.gafas) case final Premio p) {
      final m = p.nivel >= 3 ? _oro : p.nivel == 2 ? const Color(0xFFE5484D) : _tinta;
      for (final x in [81.0, 119.0]) {
        c.drawRRect(_r(x - 15, 58, x + 15, 84, 11), _f(const Color(0x446EA2FF)));
        c.drawRRect(_r(x - 15, 58, x + 15, 84, 11), _l(m, 3.6));
        c.drawLine(Offset(x - 7, 66), Offset(x - 2, 62), _l(const Color(0xCCFFFFFF), 2));
      }
      c.drawLine(const Offset(96, 69), const Offset(104, 69), _l(m, 3.6));
    }
    if (_de(Prenda.cachucha) case final Premio p) {
      final col = coloresCurso[p.color % coloresCurso.length];
      c.drawPath(_curva([62, 50, 62, 14, 138, 14, 138, 50, 118, 43, 82, 43, 62, 50]), _f(col));
      c.drawPath(_curva([60, 50, 80, 38, 120, 38, 140, 50, 146, 60, 136, 58, 126, 54, 110, 49, 90, 49, 74, 54, 64, 58, 54, 60, 60, 50]), _f(_osc(col)));
      // El caballo de la app sería mucho detalle: un peón se lee mejor.
      final z = _borde(p.nivel) ?? _osc(col, .35);
      c.drawCircle(const Offset(100, 29), 3.6, _f(z));
      c.drawPath(Path()..addPolygon(const [Offset(98, 31), Offset(102, 31), Offset(106, 40), Offset(94, 40)], true), _f(z));
    }
    if (_de(Prenda.audifonos) case final Premio p) {
      final z = _borde(p.nivel) == _oro ? _oro : p.nivel == 2 ? const Color(0xFF3DBFA8) : const Color(0xFFC3CCD2);
      c.drawArc(const Rect.fromLTRB(53, 9, 147, 118), math.pi * 1.04, math.pi * .92, false, _l(const Color(0xFFF1F4F3), 6));
      for (final x in [56.0, 144.0]) {
        c.drawRRect(_r(x - 9, 52, x + 9, 82, 8), _f(const Color(0xFFF1F4F3)));
        c.drawRRect(_r(x - 4, 58, x + 4, 76, 4), _f(z));
      }
    }
    if (etapa >= 4) {
      c.save();
      c.translate(0, _de(Prenda.cachucha) != null || _de(Prenda.audifonos) != null ? -8 : 0);
      c.drawPath(Path()..addPolygon(const [Offset(80, 24), Offset(76, 4), Offset(89, 13), Offset(100, 0), Offset(111, 13), Offset(124, 4), Offset(120, 24)], true), _f(_oro));
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_Dibujo o) => true;
}
