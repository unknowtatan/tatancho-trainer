import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import 'ajedrez.dart';

/// Tablero de Lichess (chessground) con una API corta: muestra una posición y avisa cada jugada.
class TableroControl {
  TableroControl([Position? p]) : _pos = p ?? Chess.initial {
    control = ChessboardController(game: _datos());
  }
  late final ChessboardController control;
  Position _pos;
  Move? _ultima;
  PlayerSide _quien = PlayerSide.none;

  Position get pos => _pos;

  void poner(Position p, {String? ultima, PlayerSide? quien, bool animar = true}) {
    _pos = p;
    _ultima = ultima == null ? null : NormalMove.fromUci(ultima);
    _quien = quien ?? _quien;
    control.updatePosition(_datos(), animate: animar, resetPremove: true);
  }

  void permitir(PlayerSide q) => poner(_pos, ultima: _ultima?.uci, quien: q);
  void jugada(String uci) => poner(jugar(_pos, uci), ultima: uci);

  GameData _datos() => GameData(
        fen: _pos.fen,
        playerSide: _pos.isGameOver ? PlayerSide.none : _quien,
        sideToMove: _pos.turn,
        validMoves: makeLegalMoves(_pos),
        lastMove: _ultima,
        kingSquareInCheck: _pos.isCheck ? _pos.board.kingOf(_pos.turn) : null,
      );

  void dispose() => control.dispose();
}

class Tablero extends StatelessWidget {
  const Tablero(this.c, {super.key, required this.lado, this.alJugar, this.flechas = const {}, this.marcas = const {}});
  final TableroControl c;
  final Side lado;
  final void Function(String uci)? alJugar;
  final Set<Shape> flechas;
  final Map<Square, Annotation> marcas;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, r) => Chessboard(
          size: r.maxWidth.clamp(0, r.maxHeight).toDouble(),
          controller: c.control,
          orientation: lado,
          onMove: (m, {viaDragAndDrop}) => alJugar?.call(uciDe(c.pos, m)),
          shapes: flechas,
          annotations: marcas,
          settings: const ChessboardSettings(
            colorScheme: ChessboardColorScheme.green,
            enablePremoves: false,
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ),
      );
}

Arrow flecha(String uci, Color color) {
  final m = NormalMove.fromUci(uci);
  return Arrow(color: color.withValues(alpha: .8), orig: m.from, dest: m.to);
}
