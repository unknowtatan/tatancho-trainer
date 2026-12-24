import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tatancho_trainer/ajedrez.dart';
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

  test('una sesión se puede pedir por color', () async {
    for (final c in ['w', 'b']) {
      final s = await b.sesion(lado: c);
      expect(s.length, 8);
      expect(s.every((l) => (l.previas.length.isEven ? 'w' : 'b') == c), isTrue);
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

  test('migrar de un esquema viejo conserva progreso, líneas propias y rivales', () async {
    expect(await b.db.getVersion(), Base.esquema, reason: 'el pipeline y la app van a la par');
    // Base vieja: sin la tabla nueva, con una lección que el contenido actual ya no trae.
    final l = (await b.sesion()).first;
    await b.responder(l, acierto: true);
    await b.db.execute("INSERT INTO lessons SELECT 'vieja1',mode,kind,source,master_ref,position_id,opening_id,lead,"
        'played_uci,solution_uci,accepted,engine_uci,cp_solution,cp_played,win_loss,attack,frequency,score,is_bridge,'
        'continuation,explanation,priority,parent_id,created_by,1 FROM lessons WHERE id=?', [l.id]);
    await b.db.execute("INSERT INTO lessons SELECT 'propia1',mode,kind,source,master_ref,position_id,opening_id,lead,"
        'played_uci,solution_uci,accepted,engine_uci,cp_solution,cp_played,win_loss,attack,frequency,score,is_bridge,'
        "continuation,explanation,priority,parent_id,'app',1 FROM lessons WHERE id=?", [l.id]);
    await b.db.insert('srs_progress', {'lesson_id': 'vieja1', 'box': 3, 'due_day': hoy});
    await b.db.insert('rivals', {'username': 'alguien'});
    await b.db.insert('rival_accounts', {'username': 'alguien', 'account': 'alguien', 'origin': 'pgn', 'n_games': 9});
    await b.ponerMeta('tema', 'oscuro');
    await b.db.execute('DROP TABLE course_games');
    final nueva = await baseDePrueba();
    await nueva.heredar(b.db.path);
    expect((await nueva.resumen()).xpHoy, 10);
    final cajas = {for (final f in await nueva.db.query('srs_progress')) f['lesson_id']: f['box']};
    expect(cajas, {l.id: 1, 'vieja1': 3});
    final act = {for (final f in await nueva.db.query('lessons', where: "id IN ('vieja1','propia1')")) f['id']: f['active']};
    expect(act, {'vieja1': 0, 'propia1': 1});
    expect((await nueva.rivales()).single['n_games'], 9);
    expect(await nueva.meta('tema'), 'oscuro');
    expect((await nueva.rendimiento('halloween', 'bullet'))!.partidas, greaterThan(500));
    expect(await nueva.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await nueva.db.close();
  });

  test('cada apertura se estudia solo con el bando elegido', () async {
    Future<Set<String>> lados(String curso) async => {
          for (var i = 0; i < 12; i++)
            for (final l in await b.sesion(apertura: curso, n: 20)) l.epd.split(' ')[1]
        };
    Future<int> total(String c) async => (await b.aperturas()).firstWhere((a) => a['id'] == c)['total'] as int;
    // Los cuatro cursos nacen con blancas: ni una lección como rival.
    for (final r in ramas) {
      expect(await b.bando(r.slug), 'w');
      expect(await lados(r.slug), {'w'}, reason: r.slug);
    }
    final blancas = await total('halloween');
    expect((await b.avanceCurso('halloween')).fold(0, (s, x) => s + x.$1), blancas);
    // Tampoco aparecen en la sesión general ni en los demás modos.
    for (final modo in [null, 'refutacion', 'idolos']) {
      for (final l in await b.sesion(modo: modo, n: 400)) {
        if (ramas.any((r) => r.slug == l.aperturaId)) expect(l.epd.split(' ')[1], 'w');
      }
    }
    final negra = (await b.db.rawQuery("SELECT l.id FROM lessons l JOIN positions p ON p.id=l.position_id "
        "WHERE l.opening_id='halloween' AND p.side='b' AND l.active=1 LIMIT 1")).single['id'];
    await b.db.insert('srs_progress', {'lesson_id': negra, 'box': 2, 'due_day': hoy, 'reps': 1});
    expect((await b.resumen()).pendientes, 0);
    // Se puede cambiar, y lo aprendido del otro lado seguía ahí.
    await b.ponerBando('halloween', 'b');
    expect(await lados('halloween'), {'b'});
    expect((await b.resumen()).pendientes, 1);
    final negras = await total('halloween');
    await b.ponerBando('halloween', 'ambos');
    expect(await total('halloween'), blancas + negras);
    // Las demás aperturas siguen con los dos bandos hasta que elijas.
    expect(await b.bando('francesa'), 'ambos');
  });
}
