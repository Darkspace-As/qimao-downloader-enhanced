import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Only opt into a registered iOS 26 native material. Older systems, widget
/// tests, wide layouts and a missing bridge keep the existing Flutter bar.
class NativeGlassNavigation extends StatefulWidget {
  const NativeGlassNavigation({super.key, required this.selectedIndex,
    required this.onSelected, required this.fallback});
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget fallback;

  @override
  State<NativeGlassNavigation> createState() => _NativeGlassNavigationState();
}

class _NativeGlassNavigationState extends State<NativeGlassNavigation> {
  static const _capability = MethodChannel('maofan/glass');
  MethodChannel? _viewChannel;
  bool _supported = false;
  bool _failed = false;
  bool _useNative = false;
  bool _eligible = false;

  @override
  void initState() {
    super.initState();
    _probe();
  }

  Future<void> _probe() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      final supported = await _capability.invokeMethod<bool>('supported') ?? false;
      if (mounted && supported) setState(() => _supported = true);
    } catch (_) {
      // Flutter remains the visible fallback when native support is unavailable.
    }
  }

  Map<String, Object> _values() => {
    'selected': widget.selectedIndex,
    'dark': Theme.of(context).brightness == Brightness.dark,
    'accent': Theme.of(context).colorScheme.primary.toARGB32(),
  };

  void _created(int id) {
    if (!mounted || !_useNative) return;
    _viewChannel?.setMethodCallHandler(null);
    final channel = MethodChannel('maofan/glass-navigation/$id');
    _viewChannel = channel;
    channel.setMethodCallHandler((call) async {
      if (mounted && _useNative && identical(_viewChannel, channel) && call.method == 'selected' && call.arguments is int) {
        final index = call.arguments as int;
        if (index >= 0 && index < 4) widget.onSelected(index);
      }
    });
    _sync();
  }

  Future<void> _sync() async {
    final channel = _viewChannel;
    if (channel == null || !mounted || _failed) return;
    try {
      await channel.invokeMethod<void>('update', _values());
    } catch (_) {
      if (mounted && identical(_viewChannel, channel)) {
        channel.setMethodCallHandler(null);
        _viewChannel = null;
        setState(() => _failed = true);
      }
    }
  }

  @override
  void didUpdateWidget(covariant NativeGlassNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_useNative && oldWidget.selectedIndex != widget.selectedIndex) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A removed platform view cannot receive updates. Detach its channel
    // while the adaptive bar is visible so returning to it can create a
    // fresh view without an old MissingPluginException disabling the bridge.
    // Use the safe width of the active window (including Split View).
    // Leave the home indicator and landscape sensor housing outside UIKit.
    final safeWidth = MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal;
    // Flutter margins (24), the UIKit stack edges (10) and its three
    // gaps (6) share the width with four equal buttons. Leave room for
    // the longest label, 书籍设置, even with moderate text enlargement.
    final labelSize = MediaQuery.textScalerOf(context).scale(12);
    final buttonWidth = (safeWidth - 40) / 4;
    _eligible = labelSize <= 18 && buttonWidth >= labelSize * 4 + 4 &&
        !MediaQuery.highContrastOf(context) && !MediaQuery.boldTextOf(context) && safeWidth >= 320;
    if (!_eligible) {
      _useNative = false;
      _viewChannel?.setMethodCallHandler(null);
      _viewChannel = null;
    } else {
      _sync();
    }
  }

  @override
  void dispose() {
    _viewChannel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    // A nested pane can be narrower than its MediaQuery, especially when
    // resizing an iPad window or restoring a secondary navigation pane.
    final padding = MediaQuery.paddingOf(context);
    final label = MediaQuery.textScalerOf(context).scale(12);
    final usable = box.maxWidth - padding.horizontal;
    _useNative = _eligible && usable >= 320 && (usable - 40) / 4 >= label * 4 + 4 &&
        box.maxHeight >= 78 + padding.bottom;
    if (!_useNative) {
      _viewChannel?.setMethodCallHandler(null);
      _viewChannel = null;
    }
    // Large accessibility text uses the existing Flutter adaptive bar rather
    // than compressing four labels into a fixed-height native surface.
    if (!_supported || _failed || !_useNative) {
      return widget.fallback;
    }
    return SafeArea(top: false,
      child: Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: SizedBox(height: 70, child: UiKitView(
          viewType: 'maofan/glass-navigation',
          layoutDirection: Directionality.of(context),
          creationParams: _values(),
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: _created,
        )),
      ),
    );
  });
}
