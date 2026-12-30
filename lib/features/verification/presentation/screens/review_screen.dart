import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';

class ReviewSubmissionScreen extends StatelessWidget {
  const ReviewSubmissionScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Review Submission')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.fact_check_outlined, size: 64),
            const SizedBox(height: 16),
            const Text(
              'Your documents were uploaded and are waiting for admin review. '
              'You can check the result on the verification status screen.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => context.go(RouteName.verificationStatus),
              child: const Text('Check Verification Status'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => context.go(RouteName.dashboard),
              child: const Text('Go to Dashboard'),
            ),
          ],
        ),
      ),
    );
  }
}
