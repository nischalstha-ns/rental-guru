import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/services/supabase_service.dart';
import '../../data/models/lease_model.dart';

final myLeasesProvider = FutureProvider<List<LeaseModel>>((ref) async {
  if (SupabaseService.currentUser == null) return [];
  final data = await SupabaseService.client
      .from('leases')
      .select()
      .order('created_at', ascending: false)
      .limit(200);
  return (data as List)
      .map((j) => LeaseModel.fromJson(Map<String, dynamic>.from(j as Map)))
      .toList();
});

final leaseDetailProvider =
    FutureProvider.family<LeaseModel, String>((ref, id) async {
  final data = await SupabaseService.client
      .from('leases')
      .select()
      .eq('id', id)
      .single();
  return LeaseModel.fromJson(Map<String, dynamic>.from(data));
});
