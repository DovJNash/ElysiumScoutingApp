import 'package:flutter/widgets.dart';

/// The Android back button / back gesture inside a role screen: the deepest
/// visible [BackHandler] that wants it goes back one step (robot list to
/// match list, form step to the step before...). When none wants it, the
/// role screen goes to its first tab, and from there the app closes.
class AppBack extends ChangeNotifier {
  AppBack._();
  static final AppBack instance = AppBack._();

  final List<_BackHandlerState> _handlers = [];

  /// Some visible screen wants the next back press.
  bool get wantsBack => _handlers.any((h) => h._wants);

  /// Gives the back press to the deepest visible handler that wants it.
  bool handle() {
    for (final handler in _handlers.reversed) {
      if (handler._wants) {
        handler.widget.onBack();
        return true;
      }
    }
    return false;
  }

  void _changed() {
    WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
  }
}

/// Wants the back press while [enabled] and on screen (not in a hidden tab).
class BackHandler extends StatefulWidget {
  final bool enabled;
  final VoidCallback onBack;
  final Widget child;

  const BackHandler({
    super.key,
    required this.enabled,
    required this.onBack,
    required this.child,
  });

  @override
  State<BackHandler> createState() => _BackHandlerState();
}

class _BackHandlerState extends State<BackHandler> {
  bool _visible = true;

  bool get _wants => mounted && widget.enabled && _visible;

  @override
  void initState() {
    super.initState();
    AppBack.instance._handlers.add(this);
    AppBack.instance._changed();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.of(context);
    if (visible != _visible) {
      _visible = visible;
      AppBack.instance._changed();
    }
  }

  @override
  void didUpdateWidget(covariant BackHandler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) AppBack.instance._changed();
  }

  @override
  void dispose() {
    AppBack.instance._handlers.remove(this);
    AppBack.instance._changed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    TickerMode.of(context); // rebuild (and re-check) when the tab changes
    return widget.child;
  }
}

/// While a form is being filled in, the role screen hides its navigation
/// and the event so the form gets the whole screen.
class FormFocus extends ChangeNotifier {
  FormFocus._();
  static final FormFocus instance = FormFocus._();

  final Set<Object> _open = {};
  final Set<Object> _full = {};

  bool get active => _open.isNotEmpty;

  /// The form has a top of its own (the live match screen, V2.3): the blue
  /// bar hides too.
  bool get fullScreen => _full.isNotEmpty;

  void _set(Object owner, {required bool open, bool full = false}) {
    final changed = [
      open ? _open.add(owner) : _open.remove(owner),
      full ? _full.add(owner) : _full.remove(owner),
    ];
    if (changed.contains(true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
    }
  }

  @visibleForTesting
  void debugReset() {
    _open.clear();
    _full.clear();
  }
}

/// Put around a form: the role screen goes full screen while it is shown.
class FormFocusMarker extends StatefulWidget {
  /// The form has a top of its own now, so the blue bar hides as well.
  final bool fullScreen;
  final Widget child;
  const FormFocusMarker({
    super.key,
    this.fullScreen = false,
    required this.child,
  });

  @override
  State<FormFocusMarker> createState() => _FormFocusMarkerState();
}

class _FormFocusMarkerState extends State<FormFocusMarker> {
  @override
  void initState() {
    super.initState();
    FormFocus.instance._set(this, open: true, full: widget.fullScreen);
  }

  @override
  void didUpdateWidget(covariant FormFocusMarker oldWidget) {
    super.didUpdateWidget(oldWidget);
    FormFocus.instance._set(this, open: true, full: widget.fullScreen);
  }

  @override
  void dispose() {
    FormFocus.instance._set(this, open: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
