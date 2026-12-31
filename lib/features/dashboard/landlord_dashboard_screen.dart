import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/auth_scope.dart';
import '../../../../core/codes/user_code.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../auth/domain/providers/auth_provider.dart';
import '../leases/domain/providers/lease_provider.dart';
import '../maintenance/domain/providers/maintenance_provider.dart';
import '../payments/domain/providers/payment_provider.dart';
import '../properties/domain/providers/property_provider.dart';
import 'landlord_owner_console.dart';
import '../better/better_logic.dart';

/// Tenant profile facts the landlord may see for their own tenants
/// (RLS `can_view_profile` allows lease-related profiles).
final landlordTenantProfilesProvider =
    FutureProvider.autoDispose<Map<String, Map<String, dynamic>>>((ref) async {
  if (watchAuthUid(ref) == null) return const {};
  final leases = await ref.watch(myLeasesProvider.future);
  final ids = leases.map((l) => l.tenantId).toSet().toList();
  if (ids.isEmpty) return const {};
  try {
    final data = await SupabaseService.client
        .from('profiles')
        .select('id, full_name, role, account_status, user_code, phone')
        .inFilter('id', ids);
    return {
      for (final row in data as List)
        (row as Map)['id'].toString(): Map<String, dynamic>.from(row),
    };
  } catch (_) {
    // user_code column not migrated yet: retry without it.
    try {
      final data = await SupabaseService.client
          .from('profiles')
          .select('id, full_name, role, account_status, phone')
          .inFilter('id', ids);
      return {
        for (final row in data as List)
          (row as Map)['id'].toString(): Map<String, dynamic>.from(row),
      };
    } catch (_) {
      return const {};
    }
  }
});

/// Landlord home = Owner Console. Distinct from the tenant Stitch
/// dashboard: the owner controls tenants (unique code, activate /
/// suspend) and pricing (per-tenant lease rent + per-property rent).
class LandlordDashboardScreen extends ConsumerWidget {
  const LandlordDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final properties = ref.watch(myPropertiesProvider);
    final payments = ref.watch(paymentListProvider);
    final maintenance = ref.watch(maintenanceRequestsProvider);
    final leases = ref.watch(myLeasesProvider);
    final tenantProfiles = ref.watch(landlordTenantProfilesProvider);
    final auth = ref.watch(authStateProvider).valueOrNull;

    final props = properties.valueOrNull ?? const [];
    final leaseList = (leases.valueOrNull ?? const [])
        .where((l) => l.status.toLowerCase() != 'terminated')
        .toList();
    final profiles = tenantProfiles.valueOrNull ?? const {};
    final propById = {for (final p in props) p.id: p};

    final tenants = [
      for (final l in leaseList)
        OwnerTenantRow(
          name: (profiles[l.tenantId]?['full_name'] as String?)
                      ?.trim()
                      .isNotEmpty ==
                  true
              ? profiles[l.tenantId]!['full_name'] as String
              : 'Tenant ${l.tenantId.substring(0, 8)}…',
          code: UserCode.forUser(l.tenantId,
              role: 'tenant',
              stored: profiles[l.tenantId]?['user_code'] as String?),
          propertyTitle: propById[l.propertyId]?.title ?? 'Property',
          propertyCode: propById[l.propertyId]?.displayCode ??
              UserCode.forProperty(l.propertyId),
          rent: l.monthlyRent,
          leaseStatus: l.status,
          accountStatus:
              profiles[l.tenantId]?['account_status'] as String? ?? 'active',
          leaseId: l.id,
          tenantId: l.tenantId,
          propertyId: l.propertyId,
          phone: profiles[l.tenantId]?['phone'] as String?,
        ),
    ];
    final occupiedIds = leaseList
        .where((l) => l.status.toLowerCase() == 'active')
        .map((l) => l.propertyId)
        .toSet();
    final propertyRows = [
      for (final p in props)
        OwnerPropertyRow(
          title: p.title,
          code: p.displayCode,
          rent: p.monthlyRent,
          deposit: p.securityDeposit,
          occupied: occupiedIds.contains(p.id) ||
              p.availabilityStatus.toLowerCase().contains('rented') ||
              p.availabilityStatus.toLowerCase().contains('occup'),
          propertyId: p.id,
        ),
    ];
    final pays = payments.valueOrNull ?? const [];
    final collected = pays
        .where((p) => p.paymentStatus.toLowerCase() == 'paid')
        .fold<num>(0, (s, p) => s + p.amount);
    final pending =
        pays.where((p) => p.paymentStatus.toLowerCase() != 'paid').toList();
    final openRepairs = (maintenance.valueOrNull ?? const [])
        .where((m) => !['completed', 'closed', 'cancelled']
            .contains(m.status.toLowerCase()))
        .length;

    Future<void> refresh() async {
      ref.invalidate(myPropertiesProvider);
      ref.invalidate(paymentListProvider);
      ref.invalidate(maintenanceRequestsProvider);
      ref.invalidate(myLeasesProvider);
      ref.invalidate(landlordTenantProfilesProvider);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Landlord Dashboard')),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          padding: const EdgeInsets.all(20),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: LandlordOwnerConsole(
                  ownerName:
                      auth?.user?.userMetadata?['full_name'] as String? ??
                          'Landlord',
                  ownerCode: auth?.userCode ??
                      UserCode.forUser(auth?.user?.id ?? 'landlord',
                          role: 'landlord'),
                  tenants: tenants,
                  properties: propertyRows,
                  collected: collected,
                  pendingAmount: pending.fold<num>(0, (s, p) => s + p.amount),
                  pendingCount: pending.length,
                  openRepairs: openRepairs,
                  onConnectByCode: () =>
                      _connectByCode(context, ref, propertyRows, refresh),
                  onAddProperty: () => context.push(RouteName.addProperty),
                  onAddTenant: () => context.push(RouteName.tenantList),
                  onEditTenantRent: (t) => _editRent(context, ref, t, refresh),
                  onToggleTenant: (t) =>
                      _toggleTenant(context, ref, t, refresh),
                  onEditPropertyPrice: (p) =>
                      _editPropertyPrice(context, ref, p, refresh),
                  onOpenPayments: () => context.push(RouteName.paymentTracking),
                  onOpenRepairs: () =>
                      context.push(RouteName.maintenanceManagement),
                  incomeTotals: monthlyPaidTotals(pays),
                  overdue: [
                    for (final pay in overduePayments(pays))
                      OwnerOverdueRow(
                        tenantName: tenants
                                .where((t) => t.tenantId == pay.tenantId)
                                .firstOrNull
                                ?.name ??
                            'Tenant',
                        amount: pay.amount,
                        dueDate: pay.dueDate,
                        phone: profiles[pay.tenantId]?['phone'] as String?,
                        propertyTitle: tenants
                            .where((t) => t.tenantId == pay.tenantId)
                            .firstOrNull
                            ?.propertyTitle,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Connect a tenant to one of my properties using their RG-T code.
  /// Server RPC verifies ownership + tenant role and creates the lease.
  Future<void> _connectByCode(
    BuildContext context,
    WidgetRef ref,
    List<OwnerPropertyRow> properties,
    Future<void> Function() refresh,
  ) async {
    if (properties.isEmpty) {
      AppToast.warning('Add a property first, then connect your tenant.',
          title: 'No property yet');
      return;
    }
    final codeCtrl = TextEditingController();
    final rentCtrl =
        TextEditingController(text: properties.first.rent.round().toString());
    var propertyId = properties.first.propertyId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          title: const Text('Connect tenant by code'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Ask your tenant to open Profile and share their '
                  'RG-T code. Connecting creates their lease on your '
                  'property at the rent you set.'),
              const SizedBox(height: 12),
              TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                    labelText: 'Tenant code (RG-T-XXXXXX)',
                    prefixIcon: Icon(Icons.qr_code_2)),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: propertyId,
                decoration: const InputDecoration(labelText: 'Property'),
                items: [
                  for (final p in properties)
                    DropdownMenuItem(
                        value: p.propertyId,
                        child: Text('${p.title} (${p.code})')),
                ],
                onChanged: (v) => setState(() {
                  propertyId = v;
                  final p = properties.firstWhere((e) => e.propertyId == v);
                  rentCtrl.text = p.rent.round().toString();
                }),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: rentCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Monthly rent for this tenant (Rs)',
                    prefixIcon: Icon(Icons.payments_outlined)),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Connect tenant')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final code = UserCode.normalize(codeCtrl.text);
    final rent = num.tryParse(rentCtrl.text.trim());
    if (code == null || rent == null || rent <= 0 || propertyId == null) {
      AppToast.error('Enter a valid RG-T code and rent amount.',
          title: 'Check the details');
      return;
    }
    try {
      await SupabaseService.client.rpc('connect_tenant_by_code', params: {
        'p_user_code': code,
        'p_property_id': propertyId,
        'p_monthly_rent': rent,
      });
      await refresh();
      AppToast.success('Tenant $code connected at ${ownerMoney(rent)}/month.',
          title: 'Tenant connected');
    } catch (e) {
      AppToast.error(
          ErrorMapper.isMissingTable(e) ||
                  e.toString().contains('connect_tenant_by_code')
              ? 'Code connect needs the latest database update '
                  '(20261231060000). Ask the app owner to apply it, '
                  'or invite the tenant by email/phone meanwhile.'
              : ErrorMapper.friendly(e),
          title: 'Could not connect');
    }
  }

  /// Landlord sets this tenant's rent (lease pricing).
  Future<void> _editRent(BuildContext context, WidgetRef ref, OwnerTenantRow t,
      Future<void> Function() refresh) async {
    final ctrl = TextEditingController(text: t.rent.round().toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Rent for ${t.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${t.code} · ${t.propertyTitle} (${t.propertyCode})'),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'Monthly rent (Rs)',
                helperText: 'Applies to this tenant\'s lease from now.'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save pricing')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final rent = num.tryParse(ctrl.text.trim());
    if (rent == null || rent <= 0 || t.leaseId == null) {
      AppToast.error('Enter a rent amount above zero.', title: 'Invalid rent');
      return;
    }
    try {
      await SupabaseService.client
          .from('leases')
          .update({'monthly_rent': rent}).eq('id', t.leaseId!);
      await refresh();
      AppToast.success('${t.name} rent set to ${ownerMoney(rent)}/month.',
          title: 'Pricing updated');
    } catch (e) {
      AppToast.error(ErrorMapper.friendly(e), title: 'Could not update rent');
    }
  }

  /// Landlord activates/suspends their own tenant (server RPC checks
  /// the lease relationship; a landlord cannot touch other users).
  Future<void> _toggleTenant(BuildContext context, WidgetRef ref,
      OwnerTenantRow t, Future<void> Function() refresh) async {
    final suspend = !t.suspended;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(suspend ? 'Suspend ${t.name}?' : 'Activate ${t.name}?'),
        content: Text(suspend
            ? 'The tenant (${t.code}) will see an account-suspended '
                'screen and cannot use the app until you activate them.'
            : 'The tenant (${t.code}) can use the app again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(suspend ? 'Suspend' : 'Activate')),
        ],
      ),
    );
    if (ok != true || !context.mounted || t.tenantId == null) return;
    try {
      await SupabaseService.client.rpc('landlord_set_tenant_status', params: {
        'p_tenant_id': t.tenantId,
        'p_status': suspend ? 'suspended' : 'active',
      });
      await refresh();
      AppToast.success('${t.name} ${suspend ? 'suspended' : 'activated'}.',
          title: 'Tenant updated');
    } catch (e) {
      AppToast.error(
          e.toString().contains('landlord_set_tenant_status')
              ? 'Suspend/activate needs the latest database update '
                  '(20261231060000). Ask the app owner to apply it.'
              : ErrorMapper.friendly(e),
          title: 'Could not update tenant');
    }
  }

  /// Landlord sets the listed price of a property.
  Future<void> _editPropertyPrice(BuildContext context, WidgetRef ref,
      OwnerPropertyRow p, Future<void> Function() refresh) async {
    final rentCtrl = TextEditingController(text: p.rent.round().toString());
    final depositCtrl =
        TextEditingController(text: p.deposit.round().toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Pricing — ${p.title}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(p.code),
          const SizedBox(height: 12),
          TextField(
            controller: rentCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Monthly rent (Rs)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: depositCtrl,
            keyboardType: TextInputType.number,
            decoration:
                const InputDecoration(labelText: 'Security deposit (Rs)'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save pricing')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final rent = num.tryParse(rentCtrl.text.trim());
    final deposit = num.tryParse(depositCtrl.text.trim());
    if (rent == null ||
        rent <= 0 ||
        deposit == null ||
        deposit < 0 ||
        p.propertyId == null) {
      AppToast.error('Enter valid rent and deposit amounts.',
          title: 'Invalid pricing');
      return;
    }
    try {
      await SupabaseService.client.from('properties').update({
        'monthly_rent': rent,
        'security_deposit': deposit,
      }).eq('id', p.propertyId!);
      await refresh();
      AppToast.success('${p.title} priced at ${ownerMoney(rent)}/month.',
          title: 'Pricing updated');
    } catch (e) {
      AppToast.error(ErrorMapper.friendly(e),
          title: 'Could not update pricing');
    }
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
