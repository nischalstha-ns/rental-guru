import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// Global popup/toast notifications.
///
/// Every important outcome in the app — success, failure, warning and new
/// information — should surface through [AppToast] so the user always gets
/// visible feedback, whichever screen they are on. Toasts are rendered by
/// [ToastHost] above the navigator, so they survive navigation (e.g. a
/// "Property added" popup still shows after returning to the list).
///
/// Behaviour:
/// - success = green, error = red, info = navy, warning = amber, each with
///   its own icon and default title.
/// - Auto-dismiss (success/info 3.5s, warning 5s, error 6s) plus a close
///   button.
/// - At most 3 visible at once; the rest queue in order.
/// - Identical type+message popups within 4 seconds are de-duplicated, so
///   retries/rebuilds never spam the screen.
enum ToastType { success, error, info, warning }

class ToastData {
  const ToastData({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.duration,
  });

  final int id;
  final ToastType type;
  final String title;
  final String message;
  final Duration duration;

  String get dedupeKey => '${type.name}|$title|$message';
}

abstract final class AppToast {
  static const int maxVisible = 3;
  static const Duration _dedupeWindow = Duration(seconds: 4);

  static int _nextId = 0;
  static final List<ToastData> _visible = [];
  static final List<ToastData> _queue = [];
  static final Map<String, DateTime> _recent = {};
  static final ValueNotifier<List<ToastData>> visible =
      ValueNotifier<List<ToastData>>(const []);

  static void success(String message, {String title = 'Success'}) => _show(
      ToastType.success, title, message, const Duration(milliseconds: 3500));

  static void error(String message, {String title = 'Something failed'}) =>
      _show(ToastType.error, title, message, const Duration(seconds: 6));

  static void info(String message, {String title = 'Update'}) =>
      _show(ToastType.info, title, message, const Duration(milliseconds: 3500));

  static void warning(String message, {String title = 'Please check'}) =>
      _show(ToastType.warning, title, message, const Duration(seconds: 5));

  static void _show(
      ToastType type, String title, String message, Duration duration) {
    final text = message.trim();
    if (text.isEmpty) return;
    final toast = ToastData(
      id: _nextId++,
      type: type,
      title: title,
      message: text,
      duration: duration,
    );
    final now = DateTime.now();
    _recent.removeWhere((_, at) => now.difference(at) > _dedupeWindow);
    final last = _recent[toast.dedupeKey];
    if (last != null && now.difference(last) <= _dedupeWindow) return;
    _recent[toast.dedupeKey] = now;
    if (_visible.length < maxVisible) {
      _visible.add(toast);
    } else {
      _queue.add(toast);
    }
    _publish();
  }

  static void dismiss(int id) {
    final wasVisible = _visible.any((t) => t.id == id);
    _visible.removeWhere((t) => t.id == id);
    _queue.removeWhere((t) => t.id == id);
    if (wasVisible) {
      while (_visible.length < maxVisible && _queue.isNotEmpty) {
        _visible.add(_queue.removeAt(0));
      }
    }
    _publish();
  }

  static void _publish() => visible.value = List.unmodifiable(_visible);

  /// Test hook: clear visible, queued and de-dupe state.
  static void clearForTest() {
    _visible.clear();
    _queue.clear();
    _recent.clear();
    _publish();
  }
}

/// Convenience helpers so screens can write `context.toastSuccess('...')`.
extension ToastContext on BuildContext {
  void toastSuccess(String message, {String title = 'Success'}) =>
      AppToast.success(message, title: title);
  void toastError(String message, {String title = 'Something failed'}) =>
      AppToast.error(message, title: title);
  void toastInfo(String message, {String title = 'Update'}) =>
      AppToast.info(message, title: title);
  void toastWarning(String message, {String title = 'Please check'}) =>
      AppToast.warning(message, title: title);
}

/// Renders the toast stack above the whole app. Installed once in
/// `MaterialApp.builder`.
class ToastHost extends StatelessWidget {
  const ToastHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: ValueListenableBuilder<List<ToastData>>(
                valueListenable: AppToast.visible,
                builder: (context, toasts, _) {
                  if (toasts.isEmpty) return const SizedBox.shrink();
                  final width = MediaQuery.sizeOf(context).width;
                  final cardWidth = width < 560 ? width - 24 : 380.0;
                  return Padding(
                    padding: const EdgeInsets.only(top: 12, right: 12),
                    child: SizedBox(
                      width: cardWidth,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final toast in toasts)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _ToastCard(
                                key: ValueKey(toast.id),
                                toast: toast,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ToastCard extends StatefulWidget {
  const _ToastCard({super.key, required this.toast});

  final ToastData toast;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard> {
  Timer? _timer;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
    _timer = Timer(widget.toast.duration, _dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _dismiss() {
    _timer?.cancel();
    AppToast.dismiss(widget.toast.id);
  }

  (Color, IconData) get _style => switch (widget.toast.type) {
        ToastType.success => (AppColors.green, Icons.check_circle_rounded),
        ToastType.error => (AppColors.red, Icons.error_rounded),
        ToastType.info => (
            const Color(0xFF3B82F6),
            Icons.notifications_active_rounded
          ),
        ToastType.warning => (AppColors.amber, Icons.warning_amber_rounded),
      };

  @override
  Widget build(BuildContext context) {
    final (color, icon) = _style;
    final theme = Theme.of(context);
    // Honour the system "disable animations" accessibility setting.
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return AnimatedSlide(
      offset: _shown ? Offset.zero : const Offset(0.25, 0),
      duration: motion,
      curve: Curves.easeOut,
      child: AnimatedOpacity(
        opacity: _shown ? 1 : 0,
        duration: motion,
        child: Semantics(
          liveRegion: true,
          label: '${widget.toast.title}. ${widget.toast.message}',
          child: Material(
            color: theme.colorScheme.surface,
            elevation: 8,
            shadowColor: Colors.black.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: color.withValues(alpha: 0.45)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 6,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(14)),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
                      child: Icon(icon, color: color, size: 26),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(widget.toast.title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                    color: theme.colorScheme.onSurface)),
                            const SizedBox(height: 2),
                            Text(widget.toast.message,
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Dismiss',
                      icon: const Icon(Icons.close, size: 18),
                      color: theme.colorScheme.onSurfaceVariant,
                      onPressed: _dismiss,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
