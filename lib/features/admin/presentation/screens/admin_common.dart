import 'package:flutter/material.dart';

import '../../../../core/widgets/app_toast.dart';

/// Ask for a rejection reason. Returns null if cancelled/empty.
Future<String?> askRejectionReason(BuildContext context, String what) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Reject $what?'),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLines: 3,
        maxLength: 2000,
        decoration: const InputDecoration(
          labelText: 'Reason (shown to the user)',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final reason = controller.text.trim();
            if (reason.isEmpty) {
              AppToast.warning('Please write a reason first.');
              return;
            }
            Navigator.pop(dialogContext, reason);
          },
          child: const Text('Reject'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

/// Approve / Reject button pair used by the admin queues.
class ApproveRejectButtons extends StatelessWidget {
  const ApproveRejectButtons({
    super.key,
    required this.onApprove,
    required this.onReject,
  });
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(
          child:
              OutlinedButton(onPressed: onReject, child: const Text('Reject'))),
      const SizedBox(width: 12),
      Expanded(
          child:
              FilledButton(onPressed: onApprove, child: const Text('Approve'))),
    ]);
  }
}
