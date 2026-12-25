import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Inline page title and contextual commands, shared by the root and pushed
/// routes. Keep the normal Flutter actions when UIKit is not registered.
class BookPageBar extends StatefulWidget implements PreferredSizeWidget {
  const BookPageBar(
    this.title, {
    super.key,
    this.actions = const [],
    this.leading,
    this.flexibleSpace,
    this.backgroundColor,
  });

  final String title;
  final List<Widget> actions;
  final Widget? leading, flexibleSpace;
  final Color? backgroundColor;
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
  @override
  State<BookPageBar> createState() => _BookPageBarState();
}

class _BookPageBarState extends State<BookPageBar> {
  bool _supported = false;
  @override
  void initState() {
    super.initState();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) _probe();
  }

  Future<void> _probe() async {
    try {
      final ok = await const MethodChannel(
        'maofan/glass',
      ).invokeMethod<bool>('supported');
      if (mounted && ok == true) setState(() => _supported = true);
    } on PlatformException {
      // Leave the original controls in place.
    } on MissingPluginException {
      // A build with an older native host.
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallback = AppBar(
      title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: widget.actions,
      leading: widget.leading,
      flexibleSpace: widget.flexibleSpace,
      backgroundColor: widget.backgroundColor,
    );
    final media = MediaQuery.of(context);
    if (!_supported ||
        media.highContrast ||
        media.boldText ||
        media.textScaler.scale(16) > 19 ||
        media.size.height < 320) {
      return fallback;
    }
    final commands = <Map<String, Object>>[];
    final handlers = <VoidCallback?>[];
    for (final button in widget.actions) {
      final (label, handler) = switch (button) {
        IconButton(:final tooltip, :final onPressed) => (tooltip, onPressed),
        TextButton(child: Text(:final data), :final onPressed) => (
          data,
          onPressed,
        ),
        _ => (null, null),
      };
      if (label == null || label.isEmpty) return fallback;
      commands.add({'title': label, 'enabled': handler != null});
      handlers.add(handler);
    }
    final back = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth - media.padding.horizontal < 320) return fallback;
        return ColoredBox(
          color:
              widget.backgroundColor ?? Theme.of(context).colorScheme.surface,
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: kToolbarHeight,
              child: BookBarView(true, widget.title, (value) {
                if (value == 'back' && back) {
                  Navigator.of(context).maybePop();
                  return;
                }
                final index = int.tryParse(value);
                if (index != null && index >= 0 && index < handlers.length) {
                  handlers[index]?.call();
                }
              }, page: {'back': back, 'commands': commands}),
            ),
          ),
        );
      },
    );
  }
}

// UIKit's prominent action uses a light label even in dark mode. The
// platform composites a highlight on top, so reserve additional contrast.
Color bookActionTint(Color primary) {
  const black = Color(0xff000000);
  for (var step = 0; step < 20; step++) {
    final tint = Color.lerp(primary, black, step / 20)!;
    if (tint.computeLuminance() <= .11) return tint;
  }
  return black;
}

class BookBarView extends StatefulWidget {
  const BookBarView(this.top, this.title, this.action, {this.page, super.key});
  final Map<String, Object>? page;
  final bool top;
  final String title;
  final ValueChanged<String> action;
  @override
  State<BookBarView> createState() => _BookBarViewState();
}

class _BookBarViewState extends State<BookBarView> {
  MethodChannel? channel;
  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return UiKitView(
      key: ValueKey((
        theme.brightness,
        theme.colorScheme.primary,
        widget.title,
        widget.page?.toString(),
      )),
      viewType: 'maofan/book-bar',
      creationParamsCodec: const StandardMessageCodec(),
      creationParams: {
        'top': widget.top,
        if (widget.page != null) 'page': widget.page,
        'title': widget.title,
        'dark': theme.brightness == Brightness.dark,
        'accent':
            (widget.top
                    ? theme.colorScheme.primary
                    : bookActionTint(theme.colorScheme.primary))
                .toARGB32(),
      },
      onPlatformViewCreated: (id) {
        if (!mounted) return;
        channel?.setMethodCallHandler(null);
        final active = MethodChannel('maofan/book-bar/$id');
        channel = active;
        active.setMethodCallHandler((call) async {
          if (mounted &&
              identical(active, channel) &&
              (ModalRoute.of(context)?.isCurrent ?? true) &&
              call.method == 'action' &&
              call.arguments is String) {
            widget.action(call.arguments);
          }
        });
      },
    );
  }
}
