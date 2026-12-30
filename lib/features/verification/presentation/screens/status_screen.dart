import 'package:flutter/material.dart';
import '../../../../app/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/widgets/error_view.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';

class VerificationStatusScreen extends ConsumerWidget {
  const VerificationStatusScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authStateProvider);
    final theme = Theme.of(context);
    return Scaffold(
        appBar: AppBar(title: const Text('Verification Status')),
        body: state.when(
          data: (d) {
            final status = d.verificationStatus ??
                AppConstants.verificationStatusNotSubmitted;
            final color = switch (status) {
              AppConstants.verificationStatusApproved => AppColors.green,
              AppConstants.verificationStatusPending => AppColors.amber,
              AppConstants.verificationStatusRejected => AppColors.red,
              _ => Theme.of(context).colorScheme.onSurfaceVariant
            };
            return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                  status == AppConstants.verificationStatusApproved
                      ? Icons.verified
                      : status == AppConstants.verificationStatusRejected
                          ? Icons.error_outline
                          : Icons.pending,
                  size: 72,
                  color: color),
              const SizedBox(height: 16),
              Text('Verification: ', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(status.replaceAll('_', ' ').capitalize(),
                  style: theme.textTheme.titleMedium?.copyWith(color: color)),
              if (status != AppConstants.verificationStatusApproved &&
                  status != AppConstants.verificationStatusPending) ...[
                const SizedBox(height: 20),
                FilledButton(
                    onPressed: () => context.push(RouteName.verificationIntro),
                    child: const Text('Start Verification')),
              ],
            ]));
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorView.fromError(e,
              onRetry: () => ref.invalidate(authStateProvider)),
        ));
  }
}

extension on String {
  String capitalize() => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
