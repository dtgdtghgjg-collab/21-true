import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'app_audio.dart';
import 'journal.dart';
import 'reminder_picker.dart';
import 'reminders.dart';
import 'project_progress.dart';
import 'boss_image.dart';
import 'balance_rules.dart' show rankRewards, rankReward, xpReward;

export 'project_progress.dart' show finishProject;

Future<int> createProject(
    Database db, String title, DateTime deadline, List<String> topics,
    {String emblem = '',
    String story = '',
    String challenge = '',
    String? rank,
    String? bossImage}) async {
  if (bossImage != null && !await isValidBossImage(bossImage)) {
    throw const FormatException('Не удалось проверить изображение босса.');
  }
  if (rank != null && !rankRewards.containsKey(rank)) {
    throw const FormatException('Выбери ранг F–R.');
  }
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
    if (rank != null) {
      await tx.insert('project_reward_ranks', {'project_id': id, 'rank': rank});
    }
    if (bossImage != null) {
      await tx.insert(
          'project_boss_images', {'project_id': id, 'image_base64': bossImage});
    }
    return id;
  });
}

String _bossRewardLabel(String rank) {
  final reward = xpReward(rankReward(rank));
  return '$rank · ${reward.xp} XP · ${reward.pesetas} песет';
}

Future<String?> _chooseBossRank(BuildContext context, String? selected) =>
    showDialog<String>(
        context: context,
        builder: (ctx) =>
            SimpleDialog(title: const Text('Ранг босса'), children: [
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                      'Выбери сложность проекта. Подтверждённый Флешн даст награду выбранного ранга отдельно от дейликов.')),
              for (final rank in rankRewards.keys)
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, rank),
                    child: Row(children: [
                      SizedBox(
                          width: 20,
                          child: rank == selected
                              ? const Icon(Icons.check, size: 18)
                              : null),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_bossRewardLabel(rank))),
                    ]))
            ]));

class ProjectsPage extends StatefulWidget {
  const ProjectsPage(
      {super.key,
      this.initialProject,
      this.embedded = false,
      this.onProgressChanged});
  final VoidCallback? onProgressChanged;
  final bool embedded;
  final int? initialProject;
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  List<Map<String, Object?>> projects = [], steps = [];
  int? slowCycleId;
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
        slowCycleId = (await activeSlowProjectCycle(tx))?['id'] as int?;
        projects = await tx.rawQuery(
            '''SELECT p.*,b.emblem,b.story,b.challenge,b.done AS bonus_done,
              r.rank AS reward_rank,d.rank AS awarded_rank,d.awardable,
              bi.image_base64,v.confirmed_at,
              (SELECT COALESCE(SUM(delta),0) FROM reward_ledger WHERE source_id=l.source_id AND entry_type='award' AND asset='xp') AS awarded_xp,
              (SELECT COALESCE(SUM(delta),0) FROM reward_ledger WHERE source_id=l.source_id AND entry_type='award' AND asset='peseta') AS awarded_pesetas
          FROM projects p LEFT JOIN project_boss b ON b.project_id=p.id
          LEFT JOIN project_reward_ranks r ON r.project_id=p.id
          LEFT JOIN project_source_links l ON l.project_id=p.id
          LEFT JOIN project_source_details d ON d.source_id=l.source_id
          LEFT JOIN project_boss_images bi ON bi.project_id=p.id
          LEFT JOIN project_victory_details v ON v.project_id=p.id
          ORDER BY CASE WHEN p.id=? THEN 0 ELSE 1 END, won_on IS NOT NULL, deadline, p.id''',
            [widget.initialProject]);
        steps = await projectSteps(tx, DateTime.now());
      });
    } catch (_) {
      error = 'Не удалось обновить проекты. Повтори загрузку.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> create() async {
    final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => _ProjectForm(requireRank: slowCycleId != null)));
    if (mounted && saved == true) await refresh();
  }

  Future<String?> prompt(String title, String initial, String action,
      {String? detail}) {
    var text = initial;
    return showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(title),
                scrollable: true,
                content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (detail != null) Text(detail),
                      TextFormField(
                          initialValue: initial,
                          autofocus: true,
                          maxLines: 2,
                          onChanged: (v) => text = v),
                    ]),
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
      final today = dayKey(DateTime.now());
      if (step == null) {
        await db.rawInsert(
            'INSERT INTO project_steps(project_id,title) '
            'SELECT id,? FROM projects WHERE id=? AND won_on IS NULL AND deadline>=?',
            [name, id, today]);
      } else {
        await db.rawUpdate(
            'UPDATE project_steps SET title=? WHERE id=? AND project_id IN '
            '(SELECT id FROM projects WHERE id=? AND won_on IS NULL AND deadline>=?)',
            [name, step['id'], id, today]);
      }
    });
  }

  Future<void> linkStep(Map<String, Object?> step, String deadline) async {
    final result = await Navigator.push<({int? activity, DateTime date})>(
        context,
        MaterialPageRoute(
            builder: (_) => _StepLinkPicker(step, DateTime.parse(deadline))));
    if (!mounted || result == null) return;
    var saved = false;
    await refresh((db) async {
      saved = await setProjectLink(
          db, step['id'] as int, result.activity, result.date, DateTime.now());
    });
    if (mounted && !saved && error == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Связь не изменена. Проверь срок, расписание и не выбрано ли это дело для другого этапа на ту же дату.')));
    }
  }

  Future<void> editRank(int id, String? current) async {
    final rank = await _chooseBossRank(context, current);
    if (!mounted || rank == null) return;
    var changed = false;
    await refresh((db) async {
      changed = await setProjectRank(db, id, rank, DateTime.now());
    });
    if (mounted && !changed && error == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Ранг не изменён. Проверь текущего персонажа и состояние проекта.')));
    }
  }

  Future<void> finish(int id, String? rank) async {
    final cycleId = slowCycleId;
    if (cycleId != null && rank == null) return;
    final memory = await prompt(
        'Цель достигнута? Что запомнилось?', '', 'Подтвердить победу',
        detail: cycleId == null
            ? null
            : 'Награда за победу: ${_bossRewardLabel(rank!)}');
    if (!mounted || memory == null) return;
    var won = false;
    final notify = widget.onProgressChanged;
    await refresh((db) async {
      won = await finishProject(db, id, DateTime.now(), memory,
          expectedRank: cycleId == null ? null : rank,
          expectedCycleId: cycleId);
      if (won) {
        unawaited(AudioCoordinator.instance.playEvent(SoundEvent.flashn));
        notify?.call();
      }
    });
    if (!mounted || error != null) return;
    if (!won) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Срок, ранг или состояние проекта изменились.')));
      return;
    }
    await dismissReminders(id);
    if (!mounted) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final awarded = projects.where((p) => p['id'] == id).firstOrNull;
    await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
                icon: TweenAnimationBuilder<double>(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 550),
                    tween: Tween(begin: reduced ? 1.0 : 0.65, end: 1.0),
                    curve: Curves.easeOutBack,
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: const Icon(Icons.emoji_events,
                        size: 64, color: Colors.amber)),
                title: const Text('Флешн!'),
                content: Text(awarded?['awardable'] == 1
                    ? 'Цель достигнута. Трофей и победа сохранены. +${awarded?['awarded_xp']} XP · +${awarded?['awarded_pesetas']} песет.'
                    : 'Цель достигнута. Трофей и победа сохранены в журнале.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Готово'))
                ]));
  }

  @override
  Widget build(BuildContext context) {
    final today = dayKey(DateTime.now());
    final content = ListView(padding: const EdgeInsets.all(16), children: [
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
    ]);
    return widget.embedded
        ? content
        : Scaffold(
            appBar: AppBar(title: const Text('Проекты')),
            body: SafeArea(child: content));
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

  Future<void> editArt(int id, String? current) async {
    final action = current == null
        ? 'pick'
        : await showDialog<String>(
            context: context,
            builder: (ctx) =>
                SimpleDialog(title: const Text('Изображение босса'), children: [
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, 'pick'),
                      child: const Text('Выбрать другое изображение')),
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, 'remove'),
                      child: const Text('Убрать изображение')),
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Отмена')),
                ]));
    if (!mounted || action == null) return;
    setState(() => busy = true);
    try {
      final image = action == 'remove' ? null : await pickBossImage();
      if (!mounted || (action != 'remove' && image == null)) return;
      var changed = false;
      await refresh((db) async {
        changed = await setProjectBossImage(db, id, image, DateTime.now());
      });
      if (mounted && !changed && error == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Изображение не изменено. Проверь состояние проекта.')));
      }
    } on FormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось открыть изображение.')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String victoryTime(Object? value) {
    if (value == null) return 'Точное время прежней победы неизвестно';
    final date = DateTime.fromMillisecondsSinceEpoch(value as int);
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatFullDate(date)} · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
  }

  Widget projectTile(Map<String, Object?> p, String today) {
    final id = p['id'] as int;
    final deadline = p['deadline'] as String;
    final rank = p['reward_rank'] as String?;
    final image = p['image_base64'] as String?;
    final won = p['won_on'] != null;
    final expired = !won && deadline.compareTo(today) < 0;
    final editable = !busy && !won && !expired && error == null;
    final stages = steps.where((s) => s['project_id'] == id).toList();
    final left = stages.where((s) => s['done'] == 0).length;
    final hasBonus = (p['challenge'] as String? ?? '').isNotEmpty;
    final maxHp = stages.length + 1;
    final hp = projectHp(stages.length, left, p['bonus_done'] == 1, won);
    return ExpansionTile(
        key: PageStorageKey(id),
        initiallyExpanded: widget.initialProject == id,
        leading: !won && image != null
            ? SizedBox(
                width: 44,
                height: 44,
                child: BossArt(
                    value: image, fallback: const Icon(Icons.shield_outlined)))
            : !won && (p['emblem'] as String? ?? '').isNotEmpty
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
          if (image != null)
            Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: SizedBox(
                    height: 160,
                    width: double.infinity,
                    child: BossArt(
                        value: image,
                        fallback: const Center(
                            child: Text('Изображение недоступно'))))),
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
                              where:
                                  'project_id=? AND project_id IN (SELECT id FROM projects '
                                  'WHERE won_on IS NULL AND deadline>=?)',
                              whereArgs: [id, dayKey(DateTime.now())]);
                        })),
          if (!won && slowCycleId != null)
            ListTile(
                leading: const Icon(Icons.military_tech_outlined),
                title: Text(rank == null
                    ? 'Ранг босса не выбран'
                    : _bossRewardLabel(rank)),
                subtitle: Text(rank == null
                    ? 'Выбери ранг перед Флешн'
                    : 'Награда за подтверждённую победу'),
                trailing: editable ? const Icon(Icons.edit_outlined) : null,
                onTap: editable ? () => editRank(id, rank) : null),
          if (won && p['awardable'] == 1)
            ListTile(
                title: Text('Ранг победы · ${p['awarded_rank']}'),
                subtitle: Text(
                    '+${p['awarded_xp']} XP · +${p['awarded_pesetas']} песет')),
          if (won && slowCycleId != null && p['awardable'] != 1)
            const ListTile(
                title: Text('Прежняя победа'),
                subtitle:
                    Text('Сохранена в истории. Повторного начисления нет.')),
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
              subtitle: LinearProgressIndicator(value: hp / maxHp)),
          for (final s in stages)
            ListTile(
                leading: Checkbox(
                    value: s['done'] == 1,
                    onChanged: !editable || s['activity_id'] != null
                        ? null
                        : (checked) => refresh((db) async {
                              await markManualProjectStep(db, s['id'] as int,
                                  checked == true, DateTime.now());
                            })),
                title: Text(s['title'] as String),
                subtitle: s['activity_id'] != null
                    ? Text(
                        'Дело: ${s['activity_title']} · ${s['linked_day']}${s['victory_name_provenance'] == 'legacy_estimate' ? '\nНазвание из прежней записи, точность не подтверждена.' : ''}')
                    : won
                        ? Text(s['manual_day'] == null
                            ? 'Дата прежней отметки неизвестна'
                            : 'Этап выполнен: ${s['manual_day']}')
                        : null,
                trailing: editable
                    ? PopupMenuButton<String>(
                        tooltip: 'Действия с этапом',
                        onSelected: (choice) {
                          if (choice == 'rename') {
                            editStep(id, s);
                          } else {
                            linkStep(s, deadline);
                          }
                        },
                        itemBuilder: (_) => [
                              const PopupMenuItem(
                                  value: 'rename',
                                  child: Text('Переименовать этап')),
                              PopupMenuItem(
                                  value: 'link',
                                  child: Text(s['activity_id'] == null
                                      ? 'Связать с делом'
                                      : 'Изменить или снять связь'))
                            ])
                    : null),
          if (editable)
            TextButton.icon(
                onPressed: () => editArt(id, image),
                icon: const Icon(Icons.photo_outlined),
                label: Text(image == null
                    ? 'Добавить изображение босса'
                    : 'Изменить изображение босса')),
          if (editable)
            TextButton.icon(
                onPressed: () => editStep(id),
                icon: const Icon(Icons.add),
                label: const Text('Добавить этап')),
          if (!won && !expired && left == 0)
            FilledButton(
                onPressed: editable && (slowCycleId == null || rank != null)
                    ? () => finish(id, rank)
                    : null,
                child: const Text('Флешн · подтвердить результат')),
          if (won)
            ListTile(
                leading: const Icon(Icons.emoji_events, color: Colors.amber),
                title: Text('Трофей · ${p['title']}')),
          if (won)
            ListTile(
                title: const Text('Время подтверждения победы'),
                subtitle: Text(victoryTime(p['confirmed_at']))),
          if (won && p['memory'] != '')
            ListTile(
                title: const Text('На память'),
                subtitle: Text(p['memory'] as String)),
        ]);
  }
}

class _ProjectForm extends StatefulWidget {
  const _ProjectForm({required this.requireRank});
  final bool requireRank;
  @override
  State<_ProjectForm> createState() => _ProjectFormState();
}

class _ProjectFormState extends State<_ProjectForm> {
  String title = '', steps = '';
  String emblem = '', story = '', challenge = '';
  String? rank;
  String? bossImage;
  DateTime deadline = DateTime.now();
  bool busy = false;
  String? error;
  Future<void> save() async {
    if (widget.requireRank && rank == null) {
      setState(() => error = 'Выбери ранг босса.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await createProject(
          await openJournal(), title, deadline, steps.split('\n'),
          emblem: emblem,
          story: story,
          challenge: challenge,
          rank: rank,
          bossImage: bossImage);
      if (mounted) Navigator.pop(context, true);
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Не удалось сохранить проект.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickArt() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = await pickBossImage();
      if (mounted && value != null) {
        setState(() => bossImage = value);
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Не удалось открыть изображение.');
      }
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
        if (widget.requireRank)
          ListTile(
              leading: const Icon(Icons.military_tech_outlined),
              title: const Text('Ранг босса (обязательно)'),
              subtitle: Text(
                  rank == null ? 'Выбери ранг F–R' : _bossRewardLabel(rank!)),
              trailing: const Icon(Icons.chevron_right),
              onTap: busy
                  ? null
                  : () async {
                      final chosen = await _chooseBossRank(context, rank);
                      if (mounted && chosen != null) {
                        setState(() {
                          rank = chosen;
                          error = null;
                        });
                      }
                    }),
        ExpansionTile(title: const Text('Облик и история босса'), children: [
          if (bossImage != null)
            SizedBox(
                height: 160,
                width: double.infinity,
                child: BossArt(
                    value: bossImage,
                    fallback:
                        const Center(child: Text('Изображение недоступно')))),
          Wrap(alignment: WrapAlignment.center, children: [
            TextButton.icon(
                onPressed: busy ? null : pickArt,
                icon: const Icon(Icons.photo_outlined),
                label: Text(bossImage == null
                    ? 'Выбрать изображение босса'
                    : 'Заменить изображение')),
            if (bossImage != null)
              TextButton.icon(
                  onPressed:
                      busy ? null : () => setState(() => bossImage = null),
                  icon: const Icon(Icons.close),
                  label: const Text('Убрать изображение'))
          ]),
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

class _StepLinkPicker extends StatefulWidget {
  const _StepLinkPicker(this.step, this.deadline);
  final Map<String, Object?> step;
  final DateTime deadline;
  @override
  State<_StepLinkPicker> createState() => _StepLinkPickerState();
}

class _StepLinkPickerState extends State<_StepLinkPicker> {
  late DateTime day;
  late Future<List<Map<String, Object?>>> choices;
  @override
  void initState() {
    super.initState();
    final linked = widget.step['linked_day'] as String?;
    day = linked != null
        ? DateTime.parse(linked)
        : DateUtils.dateOnly(DateTime.now());
    if (day.isAfter(widget.deadline)) day = widget.deadline;
    choices = load();
  }

  Future<List<Map<String, Object?>>> load() async {
    final date = day;
    return projectLinkChoices(await openJournal(), date);
  }

  Future<void> pickDay() async {
    final picked = await showDatePicker(
        context: context,
        initialDate: day,
        firstDate: DateTime(1900),
        lastDate: widget.deadline);
    if (!mounted || picked == null) return;
    setState(() {
      day = picked;
      choices = load();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Связь этапа с делом')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(widget.step['title'] as String,
            style: Theme.of(context).textTheme.titleLarge),
        const Text(
            'Выбери дату и обычное дело. Его отметка засчитает этап, а отмена вернёт здоровье боссу. Без связи снова действует ручная отметка этапа.'),
        if (widget.step['activity_id'] != null)
          OutlinedButton.icon(
              icon: const Icon(Icons.link_off),
              onPressed: () =>
                  Navigator.pop(context, (activity: null as int?, date: day)),
              label: const Text('Снять связь')),
        ListTile(
            leading: const Icon(Icons.calendar_month),
            title: const Text('Дата дела'),
            subtitle: Text(dayKey(day)),
            onTap: pickDay),
        FutureBuilder<List<Map<String, Object?>>>(
            future: choices,
            builder: (context, state) {
              if (state.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (state.hasError) {
                return TextButton(
                    onPressed: () => setState(() {
                          choices = load();
                        }),
                    child: const Text('Не удалось загрузить дела. Повторить'));
              }
              final rows = state.data!;
              if (rows.isEmpty) {
                return const Text(
                    'На эту дату нет обычных дел. Выбери другую дату или сначала добавь дело во вкладке «Дела».');
              }
              return Column(children: [
                for (final row in rows)
                  ListTile(
                      leading: Icon(row['done'] == 1
                          ? Icons.check_circle
                          : Icons.circle_outlined),
                      title: Text(row['title'] as String),
                      subtitle:
                          Text(row['done'] == 1 ? 'Выполнено' : 'Без отметки'),
                      onTap: () => Navigator.pop(
                          context, (activity: row['id'] as int?, date: day)))
              ]);
            })
      ])));
}

class ProjectCalendarCard extends StatefulWidget {
  const ProjectCalendarCard(
      {super.key,
      required this.day,
      this.onProgressChanged,
      this.onProjectsChanged});
  final VoidCallback? onProgressChanged, onProjectsChanged;
  final DateTime day;
  @override
  State<ProjectCalendarCard> createState() => _ProjectCalendarCardState();
}

typedef _CalendarRows = ({
  List<Map<String, Object?>> projects,
  List<Map<String, Object?>> steps
});

class _ProjectCalendarCardState extends State<ProjectCalendarCard> {
  late Future<_CalendarRows> rows;
  @override
  void initState() {
    super.initState();
    rows = load();
  }

  @override
  void didUpdateWidget(ProjectCalendarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (dayKey(oldWidget.day) != dayKey(widget.day)) rows = load();
  }

  Future<_CalendarRows> load() async {
    final date = widget.day, at = DateTime.now();
    final db = await openJournal();
    return db.transaction((tx) async => (
          projects: await calendarProjects(tx, date, at),
          steps: await calendarProjectSteps(tx, date, at)
        ));
  }

  Future<void> openProject(int id) async {
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => ProjectsPage(
                initialProject: id,
                onProgressChanged: widget.onProgressChanged)));
    if (mounted) {
      setState(() {
        rows = load();
      });
      widget.onProjectsChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_CalendarRows>(
      future: rows,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        if (snap.hasError) {
          return TextButton(
              onPressed: () => setState(() {
                    rows = load();
                  }),
              child: const Text(
                  'Не удалось загрузить проекты на дату. Повторить'));
        }
        final data = snap.requireData;
        if (data.projects.isEmpty) return const SizedBox.shrink();
        final day = dayKey(widget.day);
        return Card(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              const ListTile(title: Text('Проекты на эту дату')),
              for (final p in data.projects)
                ListTile(
                    leading: Icon(p['won_on'] == day
                        ? Icons.emoji_events
                        : Icons.flag_outlined),
                    title: Text(p['title'] as String),
                    subtitle: Text([
                      if (p['deadline'] == day) 'Дедлайн проекта',
                      if (p['won_on'] == day) 'Победа · Флешн',
                      for (final s in data.steps
                          .where((s) => s['project_id'] == p['id']))
                        if (s['linked_day'] != null)
                          '${s['done'] == 1 ? '✓' : '○'} ${s['title']} · ${s['activity_title']}'
                        else
                          '✓ ${s['title']} · этап отмечен вручную',
                      'Здоровье сейчас: ${projectHp(p['total'] as int, p['remaining'] as int, p['bonus_done'] == 1, p['won_on'] != null)} / ${(p['total'] as int) + 1}',
                    ].join('\n')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openProject(p['id'] as int))
            ]));
      });
}
