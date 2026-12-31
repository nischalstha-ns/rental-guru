import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/router/route_names.dart';
import '../../app/theme/app_theme.dart';
import '../../app/theme/theme_mode_provider.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/stitch.dart';
import '../dashboard/landlord_owner_console.dart';
import '../dashboard/tenant_smart_dashboard.dart';

/// Safe, read-only demo dashboards.
///
/// This screen deliberately uses only the sample data declared below. It does
/// not read from or write to Supabase, so it can be shown without an account
/// and before the database tables have been created.
enum DemoRole { tenant, landlord, admin }

extension on DemoRole {
  String get label => switch (this) {
        DemoRole.tenant => 'Tenant',
        DemoRole.landlord => 'Landlord',
        DemoRole.admin => 'Admin',
      };

  String get route => switch (this) {
        DemoRole.tenant => RouteName.demoTenant,
        DemoRole.landlord => RouteName.demoLandlord,
        DemoRole.admin => RouteName.demoAdmin,
      };

  String get greeting => switch (this) {
        DemoRole.tenant => 'Namaste, Demo Tenant',
        DemoRole.landlord => 'Namaste, Demo Landlord',
        DemoRole.admin => 'Rental Guru Admin',
      };

  String get subtitle => switch (this) {
        DemoRole.tenant => 'Your home, rent and requests at a glance.',
        DemoRole.landlord => 'Properties, tenants and collections at a glance.',
        DemoRole.admin => 'Platform activity and review queues at a glance.',
      };
}

class DemoDashboardScreen extends StatelessWidget {
  const DemoDashboardScreen({super.key, required this.role});

  final DemoRole role;

  void _exitDemo(BuildContext context) {
    context.toastInfo('You have exited the demo. Sign in to use your account.',
        title: 'Demo exited');
    context.go(RouteName.login);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rent Guru Dashboard'),
        actions: [
          const ThemeModeMenuButton(),
          const Chip(
            avatar: Icon(Icons.science_outlined, size: 18),
            label: Text('DEMO'),
          ),
          IconButton(
            tooltip: 'Exit demo',
            icon: const Icon(Icons.logout),
            onPressed: () => _exitDemo(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DemoBanner(theme: theme),
                  const SizedBox(height: 20),
                  Text(role.greeting,
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(role.subtitle,
                      style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final item in DemoRole.values)
                        ChoiceChip(
                          label: Text('${item.label} demo'),
                          selected: item == role,
                          onSelected: (_) {
                            if (item == role) return;
                            context.toastInfo(
                                'You are now viewing the ${item.label} demo '
                                'with sample data.',
                                title: 'Demo role switched');
                            context.go(item.route);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (role == DemoRole.tenant) ...[
                    TenantSmartDashboard(
                      data: TenantSmartData(
                        sample: true,
                        daysLeft: 5,
                        rentAmount: 45000,
                        dueDate: DateTime.now().add(const Duration(days: 5)),
                        bills: const [
                          TenantBill('Electricity', 'Meter Reading: 1240 kWh',
                              1450, Icons.electric_bolt, Color(0xFFD97706)),
                          TenantBill('Water', 'Fixed monthly rate', 800,
                              Icons.water_drop, Color(0xFF2563EB)),
                          TenantBill('Internet', 'Vianet 200 Mbps', 1200,
                              Icons.wifi, Color(0xFF4F46E5)),
                        ],
                        repairs: const [
                          TenantRepair('Kitchen Tap Leak', 'Requested recently',
                              'Pending'),
                          TenantRepair(
                              'AC Servicing', 'Finished recently', 'Completed'),
                        ],
                        unitLabel: 'Verified Unit #402',
                        leaseTerm: '12 Months (Fixed)',
                        leaseEnds: 'Dec 31',
                      ),
                    ),
                    const SizedBox(height: 24),
                  ] else if (role == DemoRole.landlord) ...[
                    // Owner Console sample — distinct from tenant UI:
                    // tenant codes, pricing control, suspend/activate.
                    const LandlordOwnerConsole(
                      sample: true,
                      ownerName: 'Demo Landlord',
                      ownerCode: 'RG-L-DEMO42',
                      collected: 124000,
                      pendingAmount: 14500,
                      pendingCount: 1,
                      openRepairs: 2,
                      tenants: [
                        OwnerTenantRow(
                            name: 'Asha Sharma',
                            code: 'RG-T-ASHA42',
                            propertyTitle: 'Sunrise 2BHK, Baneshwor',
                            propertyCode: 'RG-P-SUN284',
                            rent: 28000),
                        OwnerTenantRow(
                            name: 'Bikash Rai',
                            code: 'RG-T-BIKA77',
                            propertyTitle: 'Garden View Flat, Jhamsikhel',
                            propertyCode: 'RG-P-GAR391',
                            rent: 35000),
                        OwnerTenantRow(
                            name: 'Sita KC',
                            code: 'RG-T-SITA19',
                            propertyTitle: 'Cozy Studio, Thamel',
                            propertyCode: 'RG-P-STU562',
                            rent: 14500,
                            accountStatus: 'suspended'),
                      ],
                      properties: [
                        OwnerPropertyRow(
                            title: 'Sunrise 2BHK, Baneshwor',
                            code: 'RG-P-SUN284',
                            rent: 28000,
                            deposit: 56000,
                            occupied: true),
                        OwnerPropertyRow(
                            title: 'Garden View Flat, Jhamsikhel',
                            code: 'RG-P-GAR391',
                            rent: 35000,
                            deposit: 70000,
                            occupied: true),
                        OwnerPropertyRow(
                            title: 'Cozy Studio, Thamel',
                            code: 'RG-P-STU562',
                            rent: 14500,
                            deposit: 29000,
                            occupied: false),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ] else ...[
                    _StatsGrid(role: role),
                    const SizedBox(height: 20),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final wide = constraints.maxWidth >= 860;
                        final chart = _PaymentsChart(role: role);
                        final activity = _ActivityCard(role: role);
                        if (!wide) {
                          return Column(children: [
                            chart,
                            const SizedBox(height: 16),
                            activity,
                          ]);
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: chart),
                            const SizedBox(width: 16),
                            Expanded(flex: 2, child: activity),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    Text(
                      role == DemoRole.admin
                          ? 'Properties awaiting review'
                          : 'Sample properties',
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    const _PropertyGrid(),
                    const SizedBox(height: 24),
                    _PaymentsCard(role: role),
                    const SizedBox(height: 24),
                    if (role == DemoRole.admin) ...[
                      const _AdminSections(),
                      const SizedBox(height: 24),
                    ],
                  ],
                  OutlinedButton.icon(
                    onPressed: () => _exitDemo(context),
                    icon: const Icon(Icons.login),
                    label: const Text('Exit demo and sign in'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoBanner extends StatelessWidget {
  const _DemoBanner({required this.theme});
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.tertiary),
      ),
      child: Row(children: [
        Icon(Icons.info_outline, color: theme.colorScheme.onTertiaryContainer),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Demo Mode — sample data only. Nothing here is saved or sent to Supabase.',
            style: TextStyle(
              color: theme.colorScheme.onTertiaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ]),
    );
  }
}

class _Stat {
  const _Stat(this.label, this.value, this.detail, this.icon);
  final String label;
  final String value;
  final String detail;
  final IconData icon;
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.role});
  final DemoRole role;

  List<_Stat> get stats => switch (role) {
        DemoRole.tenant => const [
            _Stat('Monthly rent', 'Rs. 18,000', 'Due 5 Jan', Icons.payments),
            _Stat(
                'Lease ends', '2083 Ashar', '6 months left', Icons.description),
            _Stat(
                'Maintenance', '1 open', 'Tap repair in progress', Icons.build),
            _Stat('Saved homes', '4', '2 in Kathmandu', Icons.favorite),
          ],
        DemoRole.landlord => const [
            _Stat('Properties', '6', '5 occupied', Icons.home_work),
            _Stat('Collected', 'Rs. 1,24,000', 'This month', Icons.payments),
            _Stat('Applications', '3 new', 'Review pending', Icons.assignment),
            _Stat('Maintenance', '2 open', '1 urgent', Icons.build),
          ],
        DemoRole.admin => const [
            _Stat('Users', '1,248', '+38 this week', Icons.people),
            _Stat('Properties', '386', '12 awaiting approval', Icons.home_work),
            _Stat('Verifications', '19 pending', 'Oldest: 2 days',
                Icons.verified_user),
            _Stat('Rent tracked', 'Rs. 48.6L', 'This month', Icons.analytics),
          ],
      };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 900
          ? 4
          : constraints.maxWidth >= 560
              ? 2
              : 1;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: stats.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          mainAxisExtent: 188,
        ),
        itemBuilder: (context, index) {
          final stat = stats[index];
          return KpiCard(
              label: '${stat.label} · ${stat.detail}',
              value: stat.value,
              icon: stat.icon,
              trend: stat.detail.split(' ').first);
        },
      );
    });
  }
}

class _PaymentsChart extends StatelessWidget {
  const _PaymentsChart({required this.role});
  final DemoRole role;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final values = switch (role) {
      DemoRole.tenant => [18, 18, 18, 18, 18, 18],
      DemoRole.landlord => [82, 96, 104, 98, 116, 124],
      DemoRole.admin => [310, 356, 402, 438, 462, 486],
    };
    const months = ['Shrawan', 'Bhadra', 'Ashoj', 'Kartik', 'Mangsir', 'Poush'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              role == DemoRole.tenant
                  ? 'Rent payment history'
                  : 'Monthly collections',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text('Sample amounts in thousand rupees'),
            const SizedBox(height: 24),
            SizedBox(
              height: 240,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  borderData: FlBorderData(show: false),
                  gridData:
                      const FlGridData(show: true, drawVerticalLine: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    leftTitles: const AxisTitles(
                        sideTitles:
                            SideTitles(showTitles: true, reservedSize: 42)),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, meta) => Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(months[value.toInt()].substring(0, 3)),
                        ),
                      ),
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < values.length; i++)
                      BarChartGroupData(x: i, barRods: [
                        BarChartRodData(
                          toY: values[i].toDouble(),
                          width: 24,
                          borderRadius: BorderRadius.circular(6),
                          color: theme.colorScheme.primary,
                        ),
                      ]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.role});
  final DemoRole role;

  @override
  Widget build(BuildContext context) {
    final items = switch (role) {
      DemoRole.tenant => const [
          (Icons.receipt_long, 'December rent paid', 'Receipt RG-1042'),
          (Icons.build, 'Maintenance updated', 'Plumber visit tomorrow'),
          (Icons.description, 'Lease reminder', 'Renewal discussion in Ashar'),
        ],
      DemoRole.landlord => const [
          (Icons.assignment, 'New application', '2BHK, Baneshwor'),
          (Icons.payments, 'Rent received', 'Rs. 22,000 via eSewa'),
          (Icons.build, 'Maintenance request', 'Water tap leakage'),
        ],
      DemoRole.admin => const [
          (Icons.verified_user, 'Verification queue', '19 documents pending'),
          (Icons.home_work, 'Property approvals', '12 listings to review'),
          (Icons.shield, 'Security check', 'No critical alerts'),
        ],
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Recent activity',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(child: Icon(item.$1)),
                title: Text(item.$2),
                subtitle: Text(item.$3),
              ),
          ],
        ),
      ),
    );
  }
}

class _Property {
  const _Property(this.name, this.location, this.price, this.meta, this.color);
  final String name;
  final String location;
  final String price;
  final String meta;
  final Color color;
}

class _PropertyGrid extends StatelessWidget {
  const _PropertyGrid();

  static const properties = [
    _Property('Sunrise 2BHK Apartment', 'Baneshwor, Kathmandu',
        'Rs. 28,000/month', '2 bed • 1 bath • Parking', AppColors.navy),
    _Property('Garden View Flat', 'Jhamsikhel, Lalitpur', 'Rs. 35,000/month',
        '3 bed • 2 bath • Balcony', AppColors.green),
    _Property('Cozy Studio Room', 'Thamel, Kathmandu', 'Rs. 14,500/month',
        '1 room • Furnished • Wi-Fi', AppColors.amber),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 900
          ? 3
          : constraints.maxWidth >= 600
              ? 2
              : 1;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: properties.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          mainAxisExtent: 344,
        ),
        itemBuilder: (context, index) {
          final property = properties[index];
          return Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 132,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      property.color.withValues(alpha: .75),
                      property.color,
                    ]),
                  ),
                  child: const Icon(Icons.apartment,
                      size: 64, color: Colors.white),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(property.name,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Row(children: [
                        const Icon(Icons.location_on_outlined, size: 18),
                        const SizedBox(width: 4),
                        Expanded(child: Text(property.location)),
                      ]),
                      const SizedBox(height: 8),
                      Text(property.meta),
                      const SizedBox(height: 8),
                      Text(property.price,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          )),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    });
  }
}

class _PaymentsCard extends StatelessWidget {
  const _PaymentsCard({required this.role});
  final DemoRole role;

  @override
  Widget build(BuildContext context) {
    final rows = switch (role) {
      DemoRole.tenant => const [
          ('December rent', 'Rs. 18,000', 'Paid'),
          ('November rent', 'Rs. 18,000', 'Paid'),
          ('January rent', 'Rs. 18,000', 'Due'),
        ],
      DemoRole.landlord => const [
          ('Asha Sharma — Baneshwor', 'Rs. 28,000', 'Paid'),
          ('Bikash Rai — Lalitpur', 'Rs. 35,000', 'Paid'),
          ('Sita KC — Thamel', 'Rs. 14,500', 'Pending'),
        ],
      DemoRole.admin => const [
          ('Verified payments today', 'Rs. 3,42,000', '128 records'),
          ('Pending verification', 'Rs. 86,500', '17 records'),
          ('Failed payments', 'Rs. 12,000', '3 records'),
        ],
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Payments',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            for (final row in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(child: Icon(Icons.payments)),
                title: Text(row.$1),
                subtitle: Align(
                    alignment: Alignment.centerLeft, child: StatusPill(row.$3)),
                trailing: Text(row.$2,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Superadmin-style sections (sample data, labelled demo).
class _AdminSections extends StatelessWidget {
  const _AdminSections();
  @override
  Widget build(BuildContext context) {
    const rows = [
      ('Landlords', '214 active', 'Active'),
      ('Subscriptions', 'Rs. 1,84,000 MRR', 'Paid'),
      ('Billing due', '23 invoices', 'Pending'),
      ('Analytics', '8,412 visits / week', 'Active'),
    ];
    return SectionCard(
      title: 'Platform · sample data',
      child: Column(children: [
        for (final r in rows)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(r.$1),
            subtitle: Text(r.$2),
            trailing: StatusPill(r.$3),
          ),
      ]),
    );
  }
}
