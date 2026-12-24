import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tatancho_trainer/base.dart';
import 'package:tatancho_trainer/libro.dart';
import 'package:tatancho_trainer/motor.dart';

/// Copia desechable de la base real que va en el APK.
Future<Base> baseDePrueba() async {
  sqfliteFfiInit();
  final d = await Directory.systemTemp.createTemp('tatancho');
  final f = await File('assets/tatancho.db').copy('${d.path}/t.db');
  return Base(await databaseFactoryFfiNoIsolate.openDatabase(f.path,
      options: OpenDatabaseOptions(onConfigure: (x) => x.execute('PRAGMA foreign_keys = ON'), onOpen: prepararLibros)));
}

/// La ruta de Stockfish sale del mismo .env que usa el pipeline.
Future<Motor> motorDePrueba() async {
  final l = await File('../.env').readAsLines();
  return Motor.obtener(
      ruta: l.firstWhere((x) => x.startsWith('STOCKFISH_PATH=')).substring('STOCKFISH_PATH='.length).trim());
}
