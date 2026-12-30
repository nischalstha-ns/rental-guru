import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth_scope.dart';
import '../../../../core/offline/offline_cache.dart';
import '../../../../core/services/supabase_service.dart';
import '../../data/models/lease_model.dart';

final myLeasesProvider = FutureProvider.autoDispose<List<LeaseModel>>((ref) {
  if (watchAuthUid(ref) == null) return Future.value([]);
  return cachedList<LeaseModel>(
    ref: ref,
    name: 'leases',
    label: 'leases',
    fetch: () async {
      final data = await SupabaseService.client
          .from('leases')
          .select()
          .order('created_at', ascending: false)
          .limit(200);
      return (data as List)
          .map((j) => LeaseModel.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList();
    },
    toJson: (l) => l.toJson(),
    fromJson: LeaseModel.fromJson,
  );
});

final leaseDetailProvider =
    FutureProvider.autoDispose.family<LeaseModel, String>((ref, id) async {
  watchAuthUid(ref);
  final data = await SupabaseService.client
      .from('leases')
      .select()
      .eq('id', id)
      .single();
  return LeaseModel.fromJson(Map<String, dynamic>.from(data));
});
