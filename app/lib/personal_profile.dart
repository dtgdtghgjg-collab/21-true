import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import 'avatar_crop.dart';
import 'journal.dart';

typedef PersonalField = ({String label, String value});

class PersonalProfileData {
  const PersonalProfileData({
    this.firstName = '',
    this.lastName = '',
    this.patronymic = '',
    this.avatarBase64 = '',
    this.fields = const [],
  });
  final String firstName, lastName, patronymic, avatarBase64;
  final List<PersonalField> fields;
}

Future<PersonalProfileData> readPersonalProfile(Database db) =>
    db.transaction((tx) async {
      final row = (await tx.query('user_profile', where: 'id=1')).singleOrNull;
      final fields = await tx.query('user_profile_fields', orderBy: 'id');
      return PersonalProfileData(
          firstName: row?['first_name'] as String? ?? '',
          lastName: row?['last_name'] as String? ?? '',
          patronymic: row?['patronymic'] as String? ?? '',
          avatarBase64: row?['avatar_base64'] as String? ?? '',
          fields: [
            for (final field in fields)
              (label: field['label'] as String, value: field['value'] as String)
          ]);
    });

Future<void> savePersonalProfile(
    Database db, PersonalProfileData profile) async {
  final values = {
    'first_name': profile.firstName.trim(),
    'last_name': profile.lastName.trim(),
    'patronymic': profile.patronymic.trim(),
    'avatar_base64': profile.avatarBase64
  };
  if (!await isValidAvatar(profile.avatarBase64)) {
    throw const FormatException('Не удалось сохранить изображение аватара.');
  }
  await db.transaction((tx) async {
    if (values.values.every((v) => v.isEmpty)) {
      await tx.delete('user_profile', where: 'id=1');
    } else {
      await tx.insert('user_profile', {'id': 1, ...values},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await tx.delete('user_profile_fields');
    for (final field in profile.fields) {
      final label = field.label.trim(), value = field.value.trim();
      if (label.isEmpty || value.isEmpty) continue;
      await tx.insert('user_profile_fields', {'label': label, 'value': value});
    }
  });
}

class PersonalProfileCard extends StatefulWidget {
  const PersonalProfileCard(
      {super.key,
      this.openProfile = openJournal,
      this.pickPhoto = pickAvatarPhoto});
  final Future<Database> Function() openProfile;
  final Future<Uint8List?> Function() pickPhoto;

  @override
  State<PersonalProfileCard> createState() => _PersonalProfileCardState();
}

class _PersonalProfileCardState extends State<PersonalProfileCard> {
  late Future<PersonalProfileData> data = load();
  Future<PersonalProfileData> load() async =>
      readPersonalProfile(await widget.openProfile());

  Future<void> edit(PersonalProfileData initial) async {
    final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => _ProfileEditor(
                initial: initial,
                openProfile: widget.openProfile,
                pickPhoto: widget.pickPhoto)));
    if (mounted && saved == true) {
      setState(() {
        data = load();
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PersonalProfileData>(
      future: data,
      builder: (context, state) {
        if (state.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        if (state.hasError || state.data == null) {
          return TextButton(
              onPressed: () => setState(() {
                    data = load();
                  }),
              child:
                  const Text('Не удалось открыть личный профиль. Повторить'));
        }
        final p = state.data!;
        final name = [
          p.firstName.trim(),
          p.patronymic.trim(),
          p.lastName.trim()
        ].where((s) => s.isNotEmpty).join(' ');
        return Card(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              ListTile(
                  leading: _Avatar(p.avatarBase64),
                  title: Text(name.isEmpty ? 'Мой профиль' : name),
                  trailing: IconButton(
                      tooltip: 'Редактировать профиль',
                      onPressed: () => edit(p),
                      icon: const Icon(Icons.edit_outlined))),
              for (final f in p.fields)
                if (f.label.trim().isNotEmpty && f.value.trim().isNotEmpty)
                  ListTile(title: Text(f.label), subtitle: Text(f.value)),
              TextButton.icon(
                  onPressed: () => edit(p),
                  icon: const Icon(Icons.person_outline),
                  label: const Text('Настроить личные сведения')),
            ]));
      });
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.value, {this.size = 56});
  final String value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bytes = avatarBytes(value);
    final placeholder = CircleAvatar(
        radius: size / 2, child: Icon(Icons.person_outline, size: size / 2));
    if (bytes == null) return placeholder;
    return Semantics(
        label: 'Аватар',
        image: true,
        child: ClipOval(
            child: Image.memory(bytes,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stackTrace) => placeholder)));
  }
}

class _FieldDraft {
  _FieldDraft(this.label, this.value);
  String label, value;
}

class _ProfileEditor extends StatefulWidget {
  const _ProfileEditor(
      {required this.initial,
      required this.openProfile,
      required this.pickPhoto});
  final PersonalProfileData initial;
  final Future<Database> Function() openProfile;
  final Future<Uint8List?> Function() pickPhoto;

  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  late String first = widget.initial.firstName,
      last = widget.initial.lastName,
      patronymic = widget.initial.patronymic,
      avatar = widget.initial.avatarBase64;
  late final fields = [
    for (final f in widget.initial.fields) _FieldDraft(f.label, f.value)
  ];
  bool busy = false;
  String? error;

  Future<void> choosePhoto() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final bytes = await widget.pickPhoto();
      if (!mounted || bytes == null) return;
      final image = await decodeAvatarPhoto(bytes);
      try {
        if (!mounted) return;
        final route = MaterialPageRoute<Uint8List>(
            builder: (_) => AvatarCropPage(image: image));
        final chosen = await Navigator.push(context, route);
        await route.completed;
        if (mounted && chosen != null) {
          setState(() => avatar = base64Encode(chosen));
        }
      } finally {
        image.dispose();
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => error =
            'Не удалось открыть фотографию. Выбери другое изображение.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await savePersonalProfile(
          await widget.openProfile(),
          PersonalProfileData(
              firstName: first,
              lastName: last,
              patronymic: patronymic,
              avatarBase64: avatar,
              fields: [
                for (final f in fields) (label: f.label, value: f.value)
              ]));
      if (mounted) Navigator.pop(context, true);
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Не удалось сохранить профиль. Повтори попытку.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
          appBar: AppBar(title: const Text('Личные сведения')),
          body: SafeArea(
              child: ListView(padding: const EdgeInsets.all(16), children: [
            Center(child: _Avatar(avatar, size: 104)),
            Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                      onPressed: busy ? null : choosePhoto,
                      icon: const Icon(Icons.photo_outlined),
                      label: const Text('Выбрать фото')),
                  if (avatar.isNotEmpty)
                    TextButton.icon(
                        onPressed:
                            busy ? null : () => setState(() => avatar = ''),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Убрать аватар')),
                ]),
            TextFormField(
                initialValue: first,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Имя'),
                onChanged: (v) => first = v),
            TextFormField(
                initialValue: last,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Фамилия'),
                onChanged: (v) => last = v),
            TextFormField(
                initialValue: patronymic,
                enabled: !busy,
                decoration: const InputDecoration(
                    labelText: 'Отчество (необязательно)'),
                onChanged: (v) => patronymic = v),
            const SizedBox(height: 16),
            const Text('Дополнительные сведения'),
            const Text(
                'Добавь свои поля. Пустые имена и значения не будут показываться в профиле.'),
            for (final f in fields)
              Card(
                  key: ObjectKey(f),
                  child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                                initialValue: f.label,
                                enabled: !busy,
                                decoration: const InputDecoration(
                                    labelText: 'Название поля',
                                    hintText: 'Например, любимая игра'),
                                onChanged: (v) => f.label = v),
                            TextFormField(
                                initialValue: f.value,
                                enabled: !busy,
                                decoration: const InputDecoration(
                                    labelText: 'Значение'),
                                maxLines: 3,
                                minLines: 1,
                                onChanged: (v) => f.value = v),
                            Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () =>
                                            setState(() => fields.remove(f)),
                                    icon: const Icon(Icons.delete_outline),
                                    label: const Text('Удалить поле'))),
                          ]))),
            TextButton.icon(
                onPressed: busy
                    ? null
                    : () => setState(() => fields.add(_FieldDraft('', ''))),
                icon: const Icon(Icons.add),
                label: const Text('Добавить поле')),
            if (error != null) Text(error!),
            FilledButton(
                onPressed: busy ? null : save,
                child: const Text('Сохранить профиль')),
            if (busy) const LinearProgressIndicator()
          ]))));
}
