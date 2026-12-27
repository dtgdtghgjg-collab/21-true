import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'reminder_picker.dart';
import 'reminders.dart';

Future<int> createProject(
    Database db, String title, DateTime deadline, List<String> topics,
    {String emblem = '', String story = '', String challenge = ''}) {
  final steps = topics.map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  if (title.trim().isEmpty || steps.isEmpty) {
    throw const FormatException('Укажи название и хотя бы один этап.');
  }
  return db.transaction((tx) async {
    final id = await tx.insert(
        'projects', {'title': title.trim(), 'deadline': dayKey(deadline)});
    for (final step in steps) {
      await tx.insert('project_steps', {'project_id': id, 'title': step});
    }
    if (emblem.isNotEmpty ||
        story.trim().isNotEmpty ||
        challenge.trim().isNotEmpty) {
      await tx.insert('project_boss', {
        'project_id': id,
        'emblem': emblem.trim(),
        'story': story.trim(),
        'challenge': challenge.trim()
      });
    }
    return id;
  });
}

Future<bool> finishProject(
    Database db, int id, DateTime date, String memory) async {
  final day = dayKey(date);
  final changed = await db.rawUpdate('''UPDATE projects SET won_on=?,memory=?
    WHERE id=? AND won_on IS NULL AND deadline>=?
    AND EXISTS(SELECT 1 FROM project_steps WHERE project_id=projects.id)
    AND NOT EXISTS(SELECT 1 FROM project_steps WHERE project_id=projects.id AND done=0)''',
      [day, memory.trim(), id, day]);
  return changed == 1;
}

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key});
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  List<Map<String, Object?>> projects = [], steps = [];
  bool busy = true;
  String? error;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh([Future<void> Function(Database)? change]) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final db = await openJournal();
      if (change != null) await change(db);
      await db.transaction((tx) async {
        projects = await tx.rawQuery(
            '''SELECT p.*,b.emblem,b.story,b.challenge,b.done AS bonus_done
          FROM projects p LEFT JOIN project_boss b ON b.project_id=p.id
          ORDER BY won_on IS NOT NULL, deadline, id''');
        steps = await tx.query('project_steps', orderBy: 'project_id,id');
      });
    } catch (_) {
      error = 'Не удалось обновить проекты. Повтори загрузку.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> create() async {
    final saved = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => const _ProjectForm()));
    if (mounted && saved == true) await refresh();
  }

  Future<String?> prompt(String title, String initial, String action) {
    var text = initial;
    return showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(title),
                content: TextFormField(
                    initialValue: initial,
                    autofocus: true,
                    maxLines: 2,
                    onChanged: (v) => text = v),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, text.trim()),
                      child: Text(action))
                ]));
  }

  Future<void> editStep(int id, [Map<String, Object?>? step]) async {
    final name = await prompt(step == null ? 'Новый этап' : 'Название этапа',
        step?['title'] as String? ?? '', 'Сохранить');
    if (!mounted || name == null || name.isEmpty) return;
    await refresh((db) async {
      if (step == null) {
        await db.insert('project_steps', {'project_id': id, 'title': name});
      } else {
        await db.update('project_steps', {'title': name},
            where: 'id=?', whereArgs: [step['id']]);
      }
    });
  }

  Future<void> finish(int id) async {
    final memory = await prompt(
        'Цель достигнута? Что запомнилось?', '', 'Подтвердить победу');
    if (!mounted || memory == null) return;
    var won = false;
    await refresh((db) async {
      won = await finishProject(db, id, DateTime.now(), memory);
    });
    if (won && !await dismissReminders(id)) return;
    if (mounted && error == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(won
              ? 'Флешн! Трофей получен.'
              : 'Срок или состояние проекта изменились.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = dayKey(DateTime.now());
    return Scaffold(
        appBar: AppBar(title: const Text('Проекты')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          FilledButton.icon(
              onPressed: busy ? null : create,
              icon: const Icon(Icons.add),
              label: const Text('Новый проект')),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            TextButton(onPressed: busy ? null : refresh, child: Text(error!)),
          if (!busy && error == null && projects.isEmpty)
            const ListTile(
                title: Text('Проектов пока нет'),
                subtitle: Text(
                    'Разбей цель на этапы. Каждый выполненный этап уменьшит здоровье босса.')),
          for (final project in projects) projectTile(project, today),
        ])));
  }

  Future<bool> dismissReminders(int id) async {
    try {
      await clearProjectReminders(id);
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              const Text('Победа сохранена. Не удалось снять напоминание.'),
          action: SnackBarAction(
              label: 'Повторить', onPressed: () => dismissReminders(id)),
        ));
      }
      return false;
    }
  }

  Widget projectTile(Map<String, Object?> p, String today) {
    final id = p['id'] as int;
    final deadline = p['deadline'] as String;
    final won = p['won_on'] != null;
    final expired = !won && deadline.compareTo(today) < 0;
    final editable = !busy && !won && !expired && error == null;
    final stages = steps.where((s) => s['project_id'] == id).toList();
    final left = stages.where((s) => s['done'] == 0).length;
    final hasBonus = (p['challenge'] as String? ?? '').isNotEmpty;
    final maxHp = stages.length + 1;
    final damage = p['bonus_done'] == 1 ? 2 : 0;
    final hp = won ? 0 : (left + 1 - damage).clamp(1, maxHp);
    return ExpansionTile(
        key: PageStorageKey(id),
        leading: !won && (p['emblem'] as String? ?? '').isNotEmpty
            ? Text(p['emblem'] as String,
                style: Theme.of(context).textTheme.headlineSmall)
            : Icon(won ? Icons.emoji_events : Icons.shield_outlined),
        title: Text(p['title'] as String),
        subtitle: Text(won
            ? 'Победа · ${p['won_on']}'
            : expired
                ? 'Срок истёк · $deadline'
                : 'Срок · $deadline'),
        children: [
          if ((p['story'] as String? ?? '').isNotEmpty)
            ListTile(
                title: const Text('История босса'),
                subtitle: Text(p['story'] as String)),
          if (hasBonus)
            CheckboxListTile(
                title: Text(p['challenge'] as String),
                subtitle: const Text('Дополнительное условие · до 2 урона'),
                value: p['bonus_done'] == 1,
                onChanged: !editable
                    ? null
                    : (v) => refresh((db) async {
                          await db.update(
                              'project_boss', {'done': v == true ? 1 : 0},
                              where: 'project_id=?', whereArgs: [id]);
                        })),
          if (!won && !expired)
            TextButton.icon(
              onPressed: !editable
                  ? null
                  : () => pickReminder(context,
                      keyPrefix: 'project/$id',
                      title: 'Срок проекта «${p['title']}» сегодня',
                      day: DateTime.parse(deadline)),
              icon: const Icon(Icons.notifications_outlined),
              label: const Text('Напомнить в день дедлайна'),
            ),
          ListTile(
              title: Text('Здоровье босса · $hp / ${stages.length + 1}'),
              subtitle:
                  LinearProgressIndicator(value: hp / (stages.length + 1))),
          for (final s in stages)
            ListTile(
                leading: Checkbox(
                    value: s['done'] == 1,
                    onChanged: !editable
                        ? null
                        : (checked) => refresh((db) async {
                              await db.update('project_steps',
                                  {'done': checked == true ? 1 : 0},
                                  where: 'id=?', whereArgs: [s['id']]);
                            })),
                title: Text(s['title'] as String),
                trailing: editable
                    ? IconButton(
                        tooltip: 'Переименовать этап',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => editStep(id, s))
                    : null),
          if (editable)
            TextButton.icon(
                onPressed: () => editStep(id),
                icon: const Icon(Icons.add),
                label: const Text('Добавить этап')),
          if (!won && !expired && left == 0)
            FilledButton(
                onPressed: editable ? () => finish(id) : null,
                child: const Text('Флешн · подтвердить результат')),
          if (won)
            ListTile(
                leading: const Icon(Icons.emoji_events, color: Colors.amber),
                title: Text('Трофей · ${p['title']}')),
          if (won && p['memory'] != '')
            ListTile(
                title: const Text('На память'),
                subtitle: Text(p['memory'] as String)),
        ]);
  }
}

class _ProjectForm extends StatefulWidget {
  const _ProjectForm();
  @override
  State<_ProjectForm> createState() => _ProjectFormState();
}

class _ProjectFormState extends State<_ProjectForm> {
  String title = '', steps = '';
  String emblem = '', story = '', challenge = '';
  DateTime deadline = DateTime.now();
  bool busy = false;
  String? error;
  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await createProject(
          await openJournal(), title, deadline, steps.split('\n'),
          emblem: emblem, story: story, challenge: challenge);
      if (mounted) Navigator.pop(context, true);
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Не удалось сохранить проект.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Новый проект')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
            decoration:
                const InputDecoration(labelText: 'Название цели или босса'),
            onChanged: (v) => title = v),
        TextField(
            decoration:
                const InputDecoration(labelText: 'Этапы — по одному на строке'),
            minLines: 3,
            maxLines: 8,
            onChanged: (v) => steps = v),
        ExpansionTile(title: const Text('Облик и история босса'), children: [
          TextField(
              maxLength: 1,
              decoration:
                  const InputDecoration(labelText: 'Эмблема или эмодзи'),
              onChanged: (v) => emblem = v),
          TextField(
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'История босса'),
              onChanged: (v) => story = v),
          TextField(
              decoration: const InputDecoration(
                  labelText: 'Дополнительное условие для урона'),
              onChanged: (v) => challenge = v),
        ]),
        ListTile(
            title: const Text('Дедлайн включительно'),
            subtitle: Text(dayKey(deadline)),
            onTap: () async {
              final picked = await showDatePicker(
                  context: context,
                  initialDate: deadline,
                  firstDate: DateTime.now(),
                  lastDate: DateTime(2200));
              if (mounted && picked != null) setState(() => deadline = picked);
            }),
        if (error != null) Text(error!),
        FilledButton(
            onPressed: busy ? null : save, child: const Text('Создать проект')),
      ])));
}
