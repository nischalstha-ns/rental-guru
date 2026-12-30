import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/failure.dart';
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
      {required String leaseId, required num amount, String note = ''}) async {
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
          .select('tenant_id,status')
          .eq('id', leaseId)
          .single();
      if (lease['tenant_id'] != uid) {
        return Result.failure(
            const Failure.auth('This lease does not belong to you.'));
      }
      await SupabaseService.client.from('payments').insert({
        'lease_id': leaseId,
        'tenant_id': uid,
        'amount': amount,
        'payment_type': 'rent',
        'due_date': DateTime.now().toIso8601String().split('T').first,
        'payment_status': 'pending',
        if (note.trim().isNotEmpty) 'transaction_reference': note.trim(),
      });
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final paymentRepositoryProvider =
    Provider<PaymentRepositoryImpl>((ref) => PaymentRepositoryImpl());
final paymentListProvider = FutureProvider<List<PaymentModel>>((ref) async {
  final result = await ref.read(paymentRepositoryProvider).list();
  return result.fold((f) => throw f, (v) => v);
});
