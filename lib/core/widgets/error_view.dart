import 'package:flutter/material.dart';

import '../utils/error_mapper.dart';
import 'app_toast.dart';

/// Displays a plain-language error message with an optional retry button.
class ErrorView extends StatefulWidget {
  final String message;
  final String? actionLabel;
  final VoidCallback? onRetry;

  const ErrorView({
    super.key,
    required this.message,
    this.actionLabel,
    this.onRetry,
  });

  /// Builds an [ErrorView] from any thrown error / Failure, mapping it to a
  /// friendly message (never a raw exception string).
  factory ErrorView.fromError(
    Object? error, {
    Key? key,
    String? actionLabel,
    VoidCallback? onRetry,
  }) {
    return ErrorView(
      key: key,
      message: ErrorMapper.friendly(error),
      actionLabel: actionLabel,
      onRetry: onRetry,
    );
  }

  @override
  State<ErrorView> createState() => _ErrorViewState();
}

class _ErrorViewState extends State<ErrorView> {
  @override
  void initState() {
    super.initState();
    // Every problem also pops up, not only inline. AppToast de-duplicates
    // identical messages, so rebuilds/retries do not spam.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppToast.error(widget.message);
    });
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final onRetry = widget.onRetry;
    final actionLabel = widget.actionLabel;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(Icons.error_outline,
                  size: 48, color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(actionLabel ?? 'Retry'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
