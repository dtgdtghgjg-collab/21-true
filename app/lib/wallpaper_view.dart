import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'wallpaper_controller.dart';
import 'wallpaper_store.dart';

/// The same non-destructive crop/placement is used in preview and live tab.
/// Animated content is removed from the image stream when animation is disabled.
class WallpaperImageView extends StatefulWidget {
  const WallpaperImageView({
    required this.bytes,
    required this.transform,
    required this.animated,
    required this.allowAnimation,
    this.fitFallback,
    super.key,
  });
  final Uint8List bytes;
  final WallpaperTransform transform;
  final bool animated;
  final bool allowAnimation;
  final Widget? fitFallback;

  @override
  State<WallpaperImageView> createState() => _WallpaperImageViewState();
}

class _WallpaperImageViewState extends State<WallpaperImageView> {
  MemoryImage? _provider;
  ui.Image? _firstFrame;
  int _generation = 0;

  bool get _stillOnly =>
      widget.animated && (!widget.allowAnimation || !widget.transform.animate);

  @override
  void initState() {
    super.initState();
    _configure();
  }

  @override
  void didUpdateWidget(covariant WallpaperImageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldStillOnly = oldWidget.animated &&
        (!oldWidget.allowAnimation || !oldWidget.transform.animate);
    if (!identical(oldWidget.bytes, widget.bytes) ||
        oldStillOnly != _stillOnly) {
      _configure();
    }
  }

  void _configure() {
    final generation = ++_generation;
    final old = _provider;
    _provider = null;
    if (old != null) unawaited(old.evict());
    _firstFrame?.dispose();
    _firstFrame = null;
    if (!_stillOnly) {
      _provider = MemoryImage(widget.bytes);
    } else {
      unawaited(_decodeStill(generation, widget.bytes));
    }
  }

  Future<void> _decodeStill(int generation, Uint8List bytes) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      image = frame.image;
      if (!mounted || generation != _generation) return;
      final ready = image;
      setState(() {
        _firstFrame = ready;
      });
      image = null;
    } catch (_) {
      // An unsupported platform codec cannot crash the main tab or preview.
      if (mounted && generation == _generation) setState(() {});
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.transform;
    final alignment = Alignment(t.x, t.y);
    final fit = t.fit == 'contain' ? BoxFit.contain : BoxFit.cover;
    final frame = _firstFrame;
    final provider = _provider;
    final fallback = widget.fitFallback ?? const SizedBox.expand();
    final Widget image;
    if (frame != null) {
      image = RawImage(image: frame, fit: fit, alignment: alignment);
    } else if (provider != null) {
      image = Image(
        image: provider,
        width: double.infinity,
        height: double.infinity,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: false,
        errorBuilder: (context, error, stackTrace) => fallback,
      );
    } else {
      image = fallback;
    }
    return ClipRect(
      child: Transform.scale(
        scale: t.zoom,
        alignment: alignment,
        child: SizedBox.expand(child: image),
      ),
    );
  }

  @override
  void dispose() {
    _generation++;
    final provider = _provider;
    if (provider != null) unawaited(provider.evict());
    _firstFrame?.dispose();
    super.dispose();
  }
}

/// One selected-tab layer. Noninteractive, hidden below other routes, with a
/// theme-colored scrim so the application remains readable.
class WallpaperBackdrop extends StatelessWidget {
  const WallpaperBackdrop(
      {required this.controller, required this.child, super.key});
  final WallpaperCoordinator controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      child: child,
      builder: (context, content) {
        final bytes = controller.bytes;
        final choice = controller.choice;
        final info = controller.asset;
        final routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
        // Always keep the content in the same child slot, including when
        // wallpaper is disabled or a tab's image is loading. Do not remount editors.
        Widget image = const SizedBox.expand();
        Widget scrim = const SizedBox.expand();
        if (controller.foreground &&
            routeCurrent &&
            TickerMode.valuesOf(context).enabled &&
            bytes != null &&
            choice != null &&
            info != null) {
          final prefs = controller.preferences;
          final animate = prefs.animateWallpapers &&
              !prefs.motionSaving &&
              !MediaQuery.disableAnimationsOf(context);
          image = WallpaperImageView(
            key: ValueKey(info.id),
            bytes: bytes,
            transform: choice.transform,
            animated: (info.frameCount ?? 1) > 1,
            allowAnimation: animate,
          );
          scrim = ColoredBox(
            color:
                Theme.of(context).colorScheme.surface.withValues(alpha: 0.72),
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(child: ExcludeSemantics(child: image)),
            ),
            Positioned.fill(child: IgnorePointer(child: scrim)),
            content!,
          ],
        );
      },
    );
  }
}
