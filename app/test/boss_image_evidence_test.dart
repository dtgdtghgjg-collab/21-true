import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:app21/avatar_crop.dart';
import 'package:app21/backups.dart';
import 'package:app21/boss_image.dart';
import 'package:app21/category_export.dart';
import 'package:app21/journal.dart';
import 'package:app21/project_progress.dart';
import 'package:app21/projects.dart' show createProject;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<ui.Image> _fixture(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0xff44aa88));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

Future<String> _png(int width, int height) async {
  final image = await _fixture(width, height);
  try {
    return base64Encode(await renderBossImage(image));
  } finally {
    image.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late Database db;
  final at = DateTime.now();
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    folder = await Directory.systemTemp.createTemp('app21-boss-art-');
    await databaseFactory.setDatabasesPath(folder.path);
    db = await openJournal();
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  test(
      'Иллюстрация босса сохраняет пропорции и не растягивает маленькие рисунки; строгий PNG',
      () async {
    final large = await _png(800, 400), small = await _png(125, 99);
    expect(await isValidBossImage(large), isTrue);
    expect(await isValidBossImage(small), isTrue);
    expect(await isValidAvatar(large), isFalse);
    final a = await decodeAvatarPhoto(bossImageBytes(large)!);
    final b = await decodeAvatarPhoto(bossImageBytes(small)!);
    try {
      expect([a.width, a.height], [512, 256]);
      expect([b.width, b.height], [125, 99]);
    } finally {
      a.dispose();
      b.dispose();
    }
    final truncated = base64Encode(base64Decode(large).sublist(0, 33));
    expect(await isValidBossImage(truncated), isFalse);
    final corrupt = base64Decode(large);
    corrupt[29] ^= 1;
    expect(bossImageBytes(base64Encode(corrupt)), isNotNull);
    expect(await isValidBossImage(base64Encode(corrupt)), isFalse);
    expect(await isValidBossImage(''), isFalse);
  });

  test(
      'Выбранный облик и доказательство победы сохраняются; недействительный файл не заменяет',
      () async {
    final art = await _png(240, 192);
    final id = await createProject(db, 'Проект', at, ['Этап'], bossImage: art);
    final row = (await db.query('project_boss_images')).single;
    expect(row['image_base64'], art);
    await expectLater(
        setProjectBossImage(db, id, 'invalid', at), throwsFormatException);
    expect((await db.query('project_boss_images')).single['image_base64'], art);
    final step = (await db.query('project_steps')).single['id'] as int;
    expect(await markManualProjectStep(db, step, true, at), isTrue);
    expect(await finishProject(db, id, at, 'Достигнуто'), isTrue);
    final evidence = (await db.query('project_victory_details')).single;
    expect(evidence['project_id'], id);
    expect(evidence['confirmed_at'], at.millisecondsSinceEpoch);
    expect(await setProjectBossImage(db, id, null, at), isFalse);
    expect(await setProjectBossImage(db, id, await _png(32, 32), at), isFalse);
    final backup = JournalBackup.read(await exportJournal());
    await backup.validate();
    await backup.restore();
    expect((await db.query('project_boss_images')).single['image_base64'], art);
    expect((await db.query('project_victory_details')).single['confirmed_at'],
        at.millisecondsSinceEpoch);
    final noteOnly = await prepareCategoryArchive(db, {ArchiveCategory.notes});
    final projects =
        await prepareCategoryArchive(db, {ArchiveCategory.projects});
    expect(utf8.decode(noteOnly.bytes), isNot(contains(art)));
    expect(utf8.decode(projects.bytes), contains(art));
    final old = await db.insert('projects', {
      'title': 'Старая победа',
      'deadline': dayKey(at),
      'won_on': dayKey(at)
    });
    expect(
        await db.query('project_victory_details',
            where: 'project_id=?', whereArgs: [old]),
        isEmpty);
  });
}
