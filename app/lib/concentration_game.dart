import 'dart:math';

import 'package:material_ui/material_ui.dart';

enum ConcentrationColor {
  red('Красный', Color(0xff9f1239), Color(0xffff809e)),
  blue('Синий', Color(0xff1746a2), Color(0xff90b9ff)),
  green('Зелёный', Color(0xff086035), Color(0xff72df9b)),
  purple('Фиолетовый', Color(0xff6d249c), Color(0xffd5a3ff));

  const ConcentrationColor(this.label, this.lightInk, this.darkInk);
  final String label;
  final Color lightInk;
  final Color darkInk;

  Color ink(Brightness brightness) =>
      brightness == Brightness.dark ? darkInk : lightInk;
}

class ConcentrationPrompt {
  const ConcentrationPrompt(this.word, this.ink);
  final ConcentrationColor word;
  final ConcentrationColor ink;
}

/// Each run contains every distinct mismatching word/ink pair exactly once.
/// There is no clock, punishment, external data, or connection to game economy.
class ConcentrationSession {
  ConcentrationSession(Random random) : prompts = _prompts(random);

  static List<ConcentrationPrompt> _prompts(Random random) {
    final result = [
      for (final word in ConcentrationColor.values)
        for (final ink in ConcentrationColor.values)
          if (word != ink) ConcentrationPrompt(word, ink),
    ]..shuffle(random);
    return List.unmodifiable(result);
  }

  final List<ConcentrationPrompt> prompts;
  int _index = 0;
  int _correct = 0;
  int _answered = 0;
  bool _assisted = false;
  ConcentrationColor? _choice;

  ConcentrationPrompt get prompt => prompts[_index];
  int get round => _index + 1;
  int get correct => _correct;
  int get answered => _answered;
  int get total => prompts.length;
  int get accuracyPercent =>
      _answered == 0 ? 0 : (100 * _correct / _answered).round();
  ConcentrationColor? get choice => _choice;
  bool get answeredRound => _choice != null;
  bool get finished => _answered == total;
  bool get assisted => _assisted;

  void markAssisted() => _assisted = true;

  /// Return false if the same round has already been answered.
  bool answer(ConcentrationColor color) {
    if (answeredRound || finished) return false;
    _choice = color;
    _answered++;
    if (color == prompt.ink) _correct++;
    return true;
  }

  /// A deliberate next-round action, never an automatic timer.
  bool next() {
    if (!answeredRound || finished) return false;
    _index++;
    _choice = null;
    return true;
  }
}

class ConcentrationGamePage extends StatefulWidget {
  const ConcentrationGamePage({super.key, this.seed});

  /// Optional deterministic sequence for a test; runtime uses local randomness.
  final int? seed;

  @override
  State<ConcentrationGamePage> createState() => _ConcentrationGamePageState();
}

class _ConcentrationGamePageState extends State<ConcentrationGamePage> {
  late final Random _random;
  late ConcentrationSession _session;
  bool _showColorName = false;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _random = Random(widget.seed);
    _session = ConcentrationSession(_random);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _restart() {
    setState(() {
      _session = ConcentrationSession(_random);
      if (_showColorName) _session.markAssisted();
    });
    _scrollToTop();
  }

  void _next() {
    if (_session.next()) {
      setState(() {});
      _scrollToTop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final prompt = _session.prompt;
    final correct = _session.choice == prompt.ink;
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: const Text('Концентрация')),
      body: SafeArea(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Выбирай цвет букв, а не значение слова.',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              '12 заданий в своём темпе. Нет отсчёта времени, штрафов или наград.',
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: _session.answered / _session.total,
              semanticsLabel:
                  'Выполнено: ${_session.answered} из ${_session.total}',
            ),
            const SizedBox(height: 8),
            Text(
              'Ответов: ${_session.answered}/${_session.total} · '
              'Верно: ${_session.correct}',
              key: const ValueKey('concentration-progress'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Текстовая подсказка цвета'),
              subtitle: const Text(
                'Для удобства различения цветов. С подсказкой результат '
                'отмечается как тренировочный.',
              ),
              value: _showColorName,
              onChanged: _session.finished
                  ? null
                  : (enabled) => setState(() {
                        _showColorName = enabled;
                        if (enabled) _session.markAssisted();
                      }),
            ),
            if (!_session.finished) ...[
              Text('Задание ${_session.round} из ${_session.total}'),
              const SizedBox(height: 12),
              Semantics(
                container: true,
                label: 'Слово: ${prompt.word.label}. '
                    'Цвет букв: ${prompt.ink.label}.',
                child: ExcludeSemantics(
                  child: Card(
                    // Explicit contrast for all four words, even with custom
                    // themes or dynamic background wallpapers.
                    color: dark ? const Color(0xff111827) : Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          prompt.word.label.toUpperCase(),
                          key: const ValueKey('concentration-word'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: prompt.ink.ink(theme.brightness),
                            fontSize: 33,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_showColorName)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Цвет букв: ${prompt.ink.label}',
                    key: const ValueKey('concentration-color-hint'),
                  ),
                ),
              const SizedBox(height: 12),
              for (final color in ConcentrationColor.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton(
                    key: ValueKey('concentration-answer-${color.name}'),
                    onPressed: _session.answeredRound
                        ? null
                        : () => setState(() => _session.answer(color)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: color.ink(theme.brightness),
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: theme.colorScheme.outline),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(color.label)),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_session.answeredRound) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    correct
                        ? 'Верно.'
                        : 'Цвет букв: ${prompt.ink.label}. Продолжай в своём темпе.',
                    key: const ValueKey('concentration-feedback'),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  key: const ValueKey('concentration-next'),
                  onPressed: _next,
                  child: const Text('Следующее задание'),
                ),
              ],
            ] else ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Сессия завершена',
                            style: theme.textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text(
                          'Верные ответы: ${_session.correct}/${_session.total}',
                          key: const ValueKey('concentration-result'),
                        ),
                        Text('Точность: ${_session.accuracyPercent}%'),
                        Text(correct
                            ? 'Последний ответ верный.'
                            : 'Последний цвет букв: ${prompt.ink.label}.'),
                        if (_session.assisted)
                          const Text(
                              'Тренировочный результат с текстовой подсказкой.'),
                        const Text(
                          'Этот результат относится только к текущей сессии, '
                          'не является медицинской оценкой.',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(
              key: const ValueKey('concentration-restart'),
              onPressed: _restart,
              child: const Text('Начать заново'),
            ),
          ],
        ),
      ),
    );
  }
}
