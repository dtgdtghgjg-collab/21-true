import 'package:material_ui/material_ui.dart';

const ayanaArtId = 'ayana';
const ayanaMiniIcon = 'assets/characters/ayana/mini_32.png';
const ayanaFrontIdle = 'assets/characters/ayana/front_idle_16x32.png';
const ayanaPortrait = 'assets/characters/ayana/portrait_125.png';

/// Presentation-only catalogue. Inclusion does not grant or equip a character.
/// The owner approved this entry but has not specified its opening condition.
class CharacterCatalogPage extends StatelessWidget {
  const CharacterCatalogPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Каталог персонажей')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                  'Каталог обликов. Просмотр не означает, что персонаж получен.'),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: const _CatalogArt(
                      path: ayanaMiniIcon,
                      width: 48,
                      height: 48,
                      semanticLabel: 'Мини-иконка Отонаши Аяны'),
                  title: const Text('Отонаши Аяна'),
                  subtitle:
                      const Text('Не получена · условие открытия не задано'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const _AyanaPreviewPage())),
                ),
              ),
            ],
          ),
        ),
      );
}

class _AyanaPreviewPage extends StatelessWidget {
  const _AyanaPreviewPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Отонаши Аяна')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 450),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Center(
                            child: _CatalogArt(
                                path: ayanaPortrait,
                                width: 250,
                                height: 250,
                                semanticLabel: 'Портрет Отонаши Аяны'),
                          ),
                          const SizedBox(height: 8),
                          const Center(child: Text('Портрет · 125 × 125')),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 24,
                            runSpacing: 12,
                            alignment: WrapAlignment.center,
                            children: [
                              Column(mainAxisSize: MainAxisSize.min, children: [
                                const _CatalogArt(
                                    path: ayanaFrontIdle,
                                    width: 64,
                                    height: 128,
                                    semanticLabel: 'Спрайт Отонаши Аяны'),
                                const Text('Спрайт · 16 × 32')
                              ]),
                              Column(mainAxisSize: MainAxisSize.min, children: [
                                const _CatalogArt(
                                    path: ayanaMiniIcon,
                                    width: 96,
                                    height: 96,
                                    semanticLabel: 'Мини-иконка Отонаши Аяны'),
                                const Text('Иконка · 32 × 32')
                              ]),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Text('Не получена',
                              style: Theme.of(context).textTheme.titleLarge),
                          const Text('Условие открытия не задано'),
                          const Text(
                              'Доступен только просмотр. Этот облик не добавляется в инвентарь и не назначается текущему персонажу.'),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            ],
          ),
        ),
      );
}

class _CatalogArt extends StatelessWidget {
  const _CatalogArt({
    required this.path,
    required this.width,
    required this.height,
    required this.semanticLabel,
  });

  final String path, semanticLabel;
  final double width, height;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: height,
        child: Image.asset(
          path,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.none,
          semanticLabel: semanticLabel,
          errorBuilder: (_, __, ___) => Center(
            child: Tooltip(
              message: 'Не удалось открыть: $semanticLabel',
              child: const Icon(Icons.image_not_supported_outlined),
            ),
          ),
        ),
      );
}
