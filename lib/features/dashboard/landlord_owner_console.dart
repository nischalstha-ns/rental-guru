import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/app_theme.dart';
import '../../core/codes/user_code.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/stitch.dart';
import '../better/better_logic.dart';
import '../better/better_widgets.dart';

/// Owner-console building blocks for the landlord dashboard.
///
/// Deliberately different from the tenant Stitch dashboard: a navy
/// "Owner Console" header, portfolio KPIs, a tenant control list
/// (unique code, rent pricing, activate/suspend) and a property
/// pricing list. The same widget renders the real landlord home and
/// the labelled sample data in the landlord demo.

String ownerMoney(num v) =>
    'Rs ${NumberFormat.decimalPattern('en_IN').format(v.round())}';

class OwnerTenantRow {
  const OwnerTenantRow({
    required this.name,
    required this.code,
    required this.propertyTitle,
    required this.propertyCode,
    required this.rent,
    this.leaseStatus = 'active',
    this.accountStatus = 'active',
    this.leaseId,
    this.tenantId,
    this.propertyId,
    this.phone,
  });
  final String name;
  final String code;
  final String propertyTitle;
  final String propertyCode;
  final num rent;
  final String leaseStatus;
  final String accountStatus;
  final String? leaseId;
  final String? tenantId;
  final String? propertyId;
  final String? phone;
  bool get suspended => accountStatus == 'suspended';
}

class OwnerPropertyRow {
  const OwnerPropertyRow({
    required this.title,
    required this.code,
    required this.rent,
    required this.deposit,
    required this.occupied,
    this.propertyId,
  });
  final String title;
  final String code;
  final num rent;
  final num deposit;
  final bool occupied;
  final String? propertyId;
}

class OwnerOverdueRow {
  const OwnerOverdueRow({
    required this.tenantName,
    required this.amount,
    required this.dueDate,
    this.phone,
    this.propertyTitle,
  });
  final String tenantName;
  final num amount;
  final DateTime dueDate;
  final String? phone;
  final String? propertyTitle;
}

class LandlordOwnerConsole extends StatelessWidget {
  const LandlordOwnerConsole({
    super.key,
    required this.ownerName,
    required this.ownerCode,
    required this.tenants,
    required this.properties,
    required this.collected,
    required this.pendingAmount,
    required this.pendingCount,
    required this.openRepairs,
    this.sample = false,
    this.onConnectByCode,
    this.onAddProperty,
    this.onAddTenant,
    this.onEditTenantRent,
    this.onToggleTenant,
    this.onEditPropertyPrice,
    this.onOpenPayments,
    this.onOpenRepairs,
    this.incomeTotals = const [],
    this.overdue = const [],
  });

  final String ownerName;
  final String ownerCode;
  final List<OwnerTenantRow> tenants;
  final List<OwnerPropertyRow> properties;
  final num collected;
  final num pendingAmount;
  final int pendingCount;
  final int openRepairs;
  final bool sample;
  final VoidCallback? onConnectByCode;
  final VoidCallback? onAddProperty;
  final VoidCallback? onAddTenant;
  final void Function(OwnerTenantRow)? onEditTenantRent;
  final void Function(OwnerTenantRow)? onToggleTenant;
  final void Function(OwnerPropertyRow)? onEditPropertyPrice;
  final VoidCallback? onOpenPayments;
  final VoidCallback? onOpenRepairs;
  final List<MonthTotal> incomeTotals;
  final List<OwnerOverdueRow> overdue;

  void _sampleTap() => AppToast.info(
      'Demo sample only. Sign in as a landlord to control real tenants '
      'and pricing.',
      title: 'Demo Mode');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final occupied = properties.where((p) => p.occupied).length;
    final monthlyPotential = tenants.fold<num>(0, (sum, t) => sum + t.rent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- Owner header (navy, unlike the tenant indigo glass UI) ----
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0B1C30), AppColors.navy],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.apartment, color: Colors.white, size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Owner Console',
                      style: theme.textTheme.headlineSmall?.copyWith(
                          color: Colors.white, fontWeight: FontWeight.w800)),
                ),
              ]),
              const SizedBox(height: 6),
              Text(
                'Namaste, $ownerName — you control your properties, '
                'tenants and pricing here.',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                CodeChip(ownerCode, label: 'My landlord code'),
                FilledButton.icon(
                  onPressed: sample ? _sampleTap : onConnectByCode,
                  icon: const Icon(Icons.link, size: 18),
                  label: const Text('Connect tenant by code'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54)),
                  onPressed: sample ? _sampleTap : onAddProperty,
                  icon: const Icon(Icons.add_home_outlined, size: 18),
                  label: const Text('Add Property'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54)),
                  onPressed: sample ? _sampleTap : onAddTenant,
                  icon: const Icon(Icons.person_add_alt_outlined, size: 18),
                  label: const Text('Invite Tenant'),
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // ---- Portfolio KPIs ----
        LayoutBuilder(builder: (context, con) {
          final cols = con.maxWidth >= 900
              ? 4
              : con.maxWidth >= 560
                  ? 2
                  : 1;
          return GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              mainAxisExtent: 172,
            ),
            children: [
              KpiCard(
                  label:
                      'Properties · $occupied of ${properties.length} occupied',
                  value: '${properties.length}',
                  icon: Icons.home_work_outlined,
                  trend: properties.isEmpty
                      ? null
                      : '${(occupied * 100 / properties.length).round()}% occupied'),
              KpiCard(
                  label: 'Tenants under you',
                  value: '${tenants.length}',
                  icon: Icons.people_outline,
                  trend:
                      '${tenants.where((t) => t.suspended).length} suspended',
                  positive: tenants.every((t) => !t.suspended)),
              KpiCard(
                  label: 'Collected rent (paid)',
                  value: ownerMoney(collected),
                  icon: Icons.payments_outlined,
                  trend:
                      pendingCount == 0 ? 'All clear' : '$pendingCount pending',
                  positive: pendingCount == 0,
                  onTap: sample ? _sampleTap : onOpenPayments),
              KpiCard(
                  label:
                      'Pending · monthly rent roll ${ownerMoney(monthlyPotential)}',
                  value: ownerMoney(pendingAmount),
                  icon: Icons.pending_actions_outlined,
                  trend: openRepairs == 0 ? null : '$openRepairs repairs open',
                  positive: pendingAmount == 0,
                  onTap: sample ? _sampleTap : onOpenPayments),
            ],
          );
        }),
        if (incomeTotals.isNotEmpty) ...[
          const SizedBox(height: 16),
          MonthlyTotalsChart(
              title: 'Monthly income (paid rent)',
              totals: incomeTotals,
              sample: sample),
        ],
        if (overdue.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Overdue tenants — follow up',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final o in overdue)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: Icon(Icons.warning_amber_outlined,
                    color: theme.colorScheme.error),
                title: Text('${o.tenantName} · ${ownerMoney(o.amount)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${o.propertyTitle ?? 'Property'} · due '
                    '${adBsLabel(o.dueDate)}'),
                trailing: FilledButton.icon(
                  onPressed: () {
                    final link = whatsappLink(
                        o.phone,
                        'Namaste ${o.tenantName}, friendly reminder '
                        'from Rent Guru: rent of '
                        '${ownerMoney(o.amount)}'
                        '${o.propertyTitle == null ? '' : ' for ${o.propertyTitle}'} '
                        'was due ${adBsLabel(o.dueDate)} and is '
                        'overdue. Please pay and share the '
                        'reference. Dhanyabad!');
                    if (sample) {
                      _sampleTap();
                    } else if (link == null) {
                      AppToast.warning(
                          'No valid mobile number saved for this '
                          'tenant yet.',
                          title: 'WhatsApp');
                    } else {
                      openOrCopyLink(context, link, label: 'WhatsApp');
                    }
                  },
                  icon: const Icon(Icons.chat_outlined, size: 18),
                  label: const Text('WhatsApp'),
                ),
              ),
            ),
        ],
        const SizedBox(height: 22),
        // ---- Tenant control ----
        Row(children: [
          Expanded(
              child: Text('My Tenants — control & pricing',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800))),
          TextButton.icon(
            onPressed: sample ? _sampleTap : onConnectByCode,
            icon: const Icon(Icons.qr_code_2),
            label: const Text('Connect by code'),
          ),
        ]),
        const SizedBox(height: 8),
        if (tenants.isEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('No tenants yet'),
              subtitle: const Text(
                  'Ask your tenant for their RG-T code, then connect '
                  'them to your property — or invite by email/phone.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: sample ? _sampleTap : onConnectByCode,
            ),
          )
        else
          for (final t in tenants)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        child: Icon(Icons.person,
                            color: theme.colorScheme.onPrimaryContainer),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.name,
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            Text('${t.propertyTitle} · ${t.propertyCode}',
                                style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                      StatusPill(t.suspended
                          ? 'Suspended'
                          : t.leaseStatus == 'active'
                              ? 'Active'
                              : t.leaseStatus),
                    ]),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      CodeChip(t.code, label: 'Tenant code'),
                      Chip(
                        avatar: const Icon(Icons.payments_outlined, size: 16),
                        label: Text('${ownerMoney(t.rent)}/month'),
                        visualDensity: VisualDensity.compact,
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(
                        onPressed: sample
                            ? _sampleTap
                            : () => onEditTenantRent?.call(t),
                        icon: const Icon(Icons.price_change_outlined, size: 18),
                        label: const Text('Set rent / pricing'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final link = whatsappLink(
                              t.phone,
                              'Namaste ${t.name}, friendly reminder '
                              'from Rent Guru: rent of '
                              '${ownerMoney(t.rent)} for '
                              '${t.propertyTitle} is due. Please pay '
                              'and share the reference. Dhanyabad!');
                          if (sample) {
                            _sampleTap();
                          } else if (link == null) {
                            AppToast.warning(
                                'No valid mobile number saved for '
                                'this tenant yet.',
                                title: 'WhatsApp');
                          } else {
                            openOrCopyLink(context, link, label: 'WhatsApp');
                          }
                        },
                        icon: const Icon(Icons.chat_outlined, size: 18),
                        label: const Text('WhatsApp'),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            sample ? _sampleTap : () => onToggleTenant?.call(t),
                        icon: Icon(
                            t.suspended
                                ? Icons.check_circle_outline
                                : Icons.block_outlined,
                            size: 18),
                        label: Text(t.suspended ? 'Activate' : 'Suspend'),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 14),
        // ---- Property pricing ----
        Text('Property Pricing — you set the price',
            style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (properties.isEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.home_work_outlined),
              title: const Text('List your first property'),
              subtitle: const Text(
                  'Add a home, set its rent, then connect a tenant.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: sample ? _sampleTap : onAddProperty,
            ),
          )
        else
          for (final p in properties)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: p.occupied
                      ? AppColors.green.withValues(alpha: 0.15)
                      : theme.colorScheme.surfaceContainerHighest,
                  child: Icon(Icons.apartment,
                      color: p.occupied
                          ? AppColors.green
                          : theme.colorScheme.onSurfaceVariant),
                ),
                title: Text(p.title,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle:
                    Text('${p.code} · ${p.occupied ? 'Occupied' : 'Vacant'} · '
                        'Deposit ${ownerMoney(p.deposit)}'),
                trailing: Wrap(spacing: 6, children: [
                  Chip(
                      label: Text('${ownerMoney(p.rent)}/mo'),
                      visualDensity: VisualDensity.compact),
                  IconButton(
                    tooltip: 'Edit pricing',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: sample
                        ? _sampleTap
                        : () => onEditPropertyPrice?.call(p),
                  ),
                ]),
              ),
            ),
        if (openRepairs > 0) ...[
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: sample ? _sampleTap : onOpenRepairs,
            icon: const Icon(Icons.build_outlined),
            label: Text('Repairs ($openRepairs open)'),
          ),
        ],
      ],
    );
  }
}
