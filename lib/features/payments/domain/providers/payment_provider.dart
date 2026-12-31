import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth_scope.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/offline/offline_cache.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../data/models/payment_model.dart';

class PaymentRepositoryImpl {
  Future<Result<List<PaymentModel>, Failure>> list() async {
    try {
      final data = await SupabaseService.client
          .from('payments')
          .select()
          .order('due_date', ascending: false)
          .limit(500);
      return Result.success((data as List)
          .map(
              (j) => PaymentModel.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList());
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  /// Records a payment as *pending verification*. Only landlord/admin can
  /// mark it paid (enforced by RLS + trigger); tenant cannot self-confirm.
  Future<Result<void, Failure>> makePayment(
      {required String leaseId,
      required num amount,
      String note = '',
      String method = 'other',
      String? proofPath}) async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null) {
        return Result.failure(const Failure.auth('Please sign in.'));
      }
      if (!amount.isFinite || amount <= 0 || amount > 10000000) {
        return Result.failure(const Failure.validation(
            {'amount': 'Enter a valid amount (max Rs 1,00,00,000).'}));
      }
      if (note.trim().length > 255) {
        return Result.failure(const Failure.validation(
            {'note': 'Reference must be 255 characters or fewer.'}));
      }
      final lease = await SupabaseService.client
          .from('leases')
          .select('tenant_id,status,monthly_rent,security_deposit')
          .eq('id', leaseId)
          .single();
      if (lease['tenant_id'] != uid) {
        return Result.failure(
            const Failure.auth('This lease does not belong to you.'));
      }
      // Audit §3.3: status was fetched but never checked — payments
      // could be recorded against draft/expired/terminated leases.
      if (lease['status'] != 'active') {
        return Result.failure(Failure.validation({
          'lease': 'This lease is ${lease['status']}, so rent cannot be '
              'recorded against it.'
        }));
      }
      // DB guard cap: at most a year of rent + deposit (audit §2.6).
      final cap = (lease['monthly_rent'] as num) * 12 +
          (lease['security_deposit'] as num);
      if (amount > cap) {
        return Result.failure(Failure.validation({
          'amount': 'Amount is more than 12 months rent + deposit '
              '(max Rs ${cap.toStringAsFixed(0)}).'
        }));
      }
      final row = <String, dynamic>{
        'lease_id': leaseId,
        'tenant_id': uid,
        'amount': amount,
        'payment_type': 'rent',
        'due_date': DateTime.now().toIso8601String().split('T').first,
        'payment_status': 'pending',
        if (note.trim().isNotEmpty) 'transaction_reference': note.trim(),
        // Static-QR method/proof (migration 20261231070000). The
        // reference note also carries the method label so the
        // landlord can see it even before that migration lands.
        'payment_method': method,
        if (proofPath != null && proofPath.isNotEmpty)
          'payment_proof_path': proofPath,
      };
      try {
        await SupabaseService.client.from('payments').insert(row);
      } catch (e) {
        final t = e.toString();
        final missingColumn = t.contains('PGRST204') ||
            t.contains('42703') ||
            t.contains('payment_method') ||
            t.contains('payment_proof_path');
        if (!missingColumn) rethrow;
        // Pre-migration database: record the payment the old way
        // rather than losing it; method stays in the note.
        row.remove('payment_method');
        row.remove('payment_proof_path');
        await SupabaseService.client.from('payments').insert(row);
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  /// Landlord/admin confirms a pending payment as paid (audit §3.3:
  /// previously no Dart update existed, so payments could never become
  /// `paid` and every collected figure stayed Rs 0). RLS + guard allow
  /// only the lease landlord (or admin); 0 affected rows = no permission
  /// or already confirmed, never a false success.
  Future<Result<void, Failure>> confirmPaid(String paymentId) async {
    try {
      if (SupabaseService.currentUser == null) {
        return Result.failure(const Failure.auth('Please sign in.'));
      }
      final updated = await SupabaseService.client
          .from('payments')
          .update({
            'payment_status': 'paid',
            'paid_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', paymentId)
          .inFilter('payment_status', ['pending', 'partial', 'overdue'])
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Payment was not confirmed. Only the lease landlord or an '
            'admin can confirm it, and it may already be paid.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final paymentRepositoryProvider =
    Provider<PaymentRepositoryImpl>((ref) => PaymentRepositoryImpl());
final paymentListProvider =
    FutureProvider.autoDispose<List<PaymentModel>>((ref) {
  watchAuthUid(ref);
  return cachedList<PaymentModel>(
    ref: ref,
    name: 'payments',
    label: 'payments',
    fetch: () async {
      final result = await ref.read(paymentRepositoryProvider).list();
      return result.fold((f) => throw f, (v) => v);
    },
    toJson: (p) => p.toJson(),
    fromJson: PaymentModel.fromJson,
  );
});
