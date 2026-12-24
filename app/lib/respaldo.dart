import 'dart:io';

import 'package:path/path.dart' as ruta;
import 'package:sqflite/sqflite.dart';

import 'base.dart';

/// Copia completa y consistente de la base, lista para guardar fuera de la app.
Future<void> volcarRespaldo(Database d, String destino) async {
  final f = File(destino);
  if (await f.exists()) await f.delete();
  await d.execute('VACUUM INTO ?', [destino]);
}

/// Null si [archivo] es un respaldo sano de esta app; si no, por qué no sirve. Se revisa antes de tocar nada:
/// el archivo viene de afuera.
Future<String?> revisarRespaldo(String archivo, {DatabaseFactory? fabrica}) async {
  const no = 'Ese archivo no es una copia de Tatancho Trainer.';
  try {
    final c = await File(archivo).openRead(0, 15).expand((b) => b).toList();
    if (String.fromCharCodes(c) != 'SQLite format 3') return no;
    final d = await (fabrica ?? databaseFactory).openDatabase(archivo, options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      if (await d.getVersion() > Base.esquema) return 'La copia es de una versión más nueva. Actualiza la app primero.';
      final hay = {for (final f in await d.rawQuery('SELECT type, name FROM sqlite_master')) '${f['type']} ${f['name']}'};
      if (!['lessons', 'positions', 'srs_progress', 'stats', 'meta'].every((t) => hay.contains('table $t'))) return no;
      // La app no usa ninguno: si vienen, alguien los puso.
      if (hay.any((x) => x.startsWith('trigger') || x.startsWith('view'))) return no;
      if ((await d.rawQuery('PRAGMA quick_check')).first.values.first != 'ok') return 'La copia está dañada.';
      return null;
    } finally {
      await d.close();
    }
  } catch (_) {
    return no;
  }
}

/// Pone el respaldo en lugar de la base actual, que queda al lado por si acaso. La base ya debe estar cerrada.
Future<void> restaurar(String respaldo, String destino) async {
  for (final x in ['-wal', '-shm', '-journal']) {
    final f = File('$destino$x');
    if (await f.exists()) await f.delete();
  }
  final previa = File(ruta.join(ruta.dirname(destino), 'antes-de-restaurar.db'));
  if (await previa.exists()) await previa.delete();
  await File(destino).rename(previa.path);
  try {
    await File(respaldo).rename(destino);
  } catch (_) {
    await previa.rename(destino); // sin copia nueva, vuelve la de antes
    rethrow;
  }
}
