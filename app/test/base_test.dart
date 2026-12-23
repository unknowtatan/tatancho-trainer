import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tatancho_trainer/base.dart';

import 'ayudas.dart';

void main() {
  late Base b;
  setUp(() async => b = await baseDePrueba());
  tearDown(() => b.db.close());

  Future<Map<String, Object?>> srs(String id) async =>
      (await b.db.query('srs_progress', where: 'lesson_id=?', whereArgs: [id])).single;

  test('hay sesión de 8 en cada modo', () async {
    for (final m in ['mejorar', 'idolos', 'refutacion']) {
      final s = await b.sesion(modo: m);
      expect(s.length, 8);
      expect(s.map((l) => l.id).toSet().length, 8);
      expect(s.every((l) => l.modo == m), isTrue);
    }
  });

  test('Leitner: acierto sube, fallo baja y repasar antes no infla', () async {
    final l = (await b.sesion()).first;
    await b.responder(l, acierto: true);
    expect((await srs(l.id))['box'], 1);
    expect((await srs(l.id))['due_day'], hoy + 1);
    await b.responder(l, acierto: true);
    expect((await srs(l.id))['box'], 1);
    await b.db.update('srs_progress', {'due_day': hoy});
    await b.responder(l, acierto: true);
    expect((await srs(l.id))['box'], 2);
    await b.responder(l, acierto: false);
    expect((await srs(l.id))['box'], 0);
    expect((await srs(l.id))['due_day'], hoy);
    expect((await b.sesion()).first.id, l.id);
  });

  test('racha: cuenta días seguidos y la de ayer sigue viva', () async {
    for (final d in [1, 2, 3, 5]) {
      await b.db.insert('stats', {'day': hoy - d, 'xp': 10});
    }
    expect((await b.resumen()).racha, 3);
    await b.responder((await b.sesion()).first, acierto: true);
    expect((await b.resumen()).racha, 4);
  });

  test('contenido nuevo no borra progreso, líneas propias ni rivales', () async {
    final l = (await b.sesion()).first;
    await b.responder(l, acierto: true);
    await b.db.insert('rivals', {'username': 'alguien'});
    await b.db.rawInsert("INSERT INTO lessons SELECT 'propia1','mejorar','propia','tatancho',NULL,position_id,opening_id,"
        "lead,NULL,solution_uci,accepted,NULL,0,0,0,0,0,NULL,0,'','x',100,NULL,'app',1 FROM lessons LIMIT 1");
    await b.ponerMeta('last_game_utc', '2099.01.01 00:00:00');
    final otra = await baseDePrueba();
    await otra.db.execute("UPDATE meta SET value='999' WHERE key='content_version'");
    await otra.db.execute('DELETE FROM lessons WHERE id<>?', [l.id]);
    final ruta = otra.db.path;
    await otra.db.close();
    await b.mezclar(ruta);
    expect(await b.meta('content_version'), '999');
    expect(await b.meta('last_game_utc'), '2099.01.01 00:00:00');
    expect((await srs(l.id))['box'], 1);
    expect((await b.rivales()).length, 1);
    final activas = await b.db.query('lessons', where: 'active=1');
    expect(activas.map((x) => x['id']).toSet(), {l.id, 'propia1'});
    expect(await b.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await File(ruta).delete();
  });
}
