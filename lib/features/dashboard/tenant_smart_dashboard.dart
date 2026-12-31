import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../app/router/route_names.dart';
import '../../core/widgets/app_toast.dart';

/// Smart Rent Nepal tenant dashboard (Stitch design supplied by owner):
/// indigo #3525CD/#4F46E5 on #F8F9FF, glass cards, rent countdown,
/// quick actions, current bills, maintenance history, agreement.
/// Used with real tenant data and with labelled demo sample data.
class TenantBill {
  const TenantBill(this.name, this.detail, this.amount, this.icon, this.color);
  final String name, detail;
  final num amount;
  final IconData icon;
  final Color color;
}

class TenantRepair {
  const TenantRepair(this.title, this.detail, this.status);
  final String title, detail, status;
}

class TenantSmartData {
  const TenantSmartData({
    required this.daysLeft,
    required this.rentAmount,
    required this.dueDate,
    required this.bills,
    required this.repairs,
    required this.unitLabel,
    required this.leaseTerm,
    required this.leaseEnds,
    this.leaseId,
    this.sample = false,
  });
  final int daysLeft;
  final num rentAmount;
  final DateTime? dueDate;
  final List<TenantBill> bills;
  final List<TenantRepair> repairs;
  final String unitLabel, leaseTerm, leaseEnds;
  final String? leaseId;
  final bool sample;
}

const _indigo = Color(0xFF3525CD);
const _indigo2 = Color(0xFF4F46E5);
const _green = Color(0xFF006C49);

String _rs(num v) {
  final s = v.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return 'Rs. $b';
}

String _date(DateTime? d) => d == null
    ? 'No due date yet'
    : 'Due on ${d.day} ${[
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec'
      ][d.month - 1]}, ${d.year}';

class _Glass extends StatelessWidget {
  const _Glass(
      {required this.child,
      this.padding = const EdgeInsets.all(24),
      this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: dark
                ? const Color(0xFF213145).withValues(alpha: .82)
                : Colors.white.withValues(alpha: .8),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color:
                    dark ? const Color(0xFF3D5484) : const Color(0xFFE2E8F0)),
          ),
          child: child,
        ),
      ),
    );
    return onTap == null
        ? card
        : Material(
            color: Colors.transparent,
            child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: card));
  }
}

class TenantSmartDashboard extends StatelessWidget {
  const TenantSmartDashboard({super.key, required this.data});
  final TenantSmartData data;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xFFEAF1FF) : const Color(0xFF0B1C30);
    final muted = dark ? const Color(0xFFC3C0FF) : const Color(0xFF464555);
    final primary = dark ? const Color(0xFFC3C0FF) : _indigo;
    TextStyle h(double s) => TextStyle(
        fontSize: s,
        fontWeight: FontWeight.w600,
        color: ink,
        letterSpacing: -.2);
    void demoTap(String what) => context.toastInfo(
        'Demo sample data — sign in to $what with your real account.',
        title: 'Demo mode');

    final countdown = _Glass(
      child: Column(children: [
        const Text('NEXT RENT DUE',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.6,
                color: Color(0xFF777587))),
        const SizedBox(height: 4),
        Text(
            data.daysLeft < 0
                ? '${-data.daysLeft} Days overdue'
                : '${data.daysLeft.toString().padLeft(2, '0')} Days',
            style: TextStyle(
                fontSize: 48,
                height: 1.15,
                fontWeight: FontWeight.w700,
                letterSpacing: -1,
                color: data.daysLeft < 0 ? const Color(0xFFBA1A1A) : primary)),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(_rs(data.rentAmount), style: h(20)),
          const SizedBox(width: 6),
          Text('total', style: TextStyle(color: muted, fontSize: 14)),
        ]),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
              color: _indigo.withValues(alpha: dark ? .35 : .1),
              borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.event_outlined, size: 16, color: primary),
            const SizedBox(width: 6),
            Text(_date(data.dueDate),
                style: TextStyle(
                    color: primary, fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );

    Widget action(String label, IconData icon, Color color, VoidCallback tap) =>
        _Glass(
          onTap: tap,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            CircleAvatar(
                radius: 24,
                backgroundColor: color,
                child: Icon(icon, color: Colors.white)),
            const SizedBox(height: 14),
            Text(label,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: color == _green && dark
                        ? const Color(0xFF6FFBBE)
                        : color)),
          ]),
        );

    final bills =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Current Bills', style: h(24)),
        TextButton(
            onPressed: () => data.sample
                ? demoTap('see your bills')
                : context.push(RouteName.ecosystem),
            child: const Text('View All')),
      ]),
      const SizedBox(height: 8),
      _Glass(
        padding: EdgeInsets.zero,
        child: data.bills.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                    'No current bills. Utility bills from your landlord will appear here.',
                    style: TextStyle(color: muted)))
            : Column(children: [
                for (var i = 0; i < data.bills.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                            color: data.bills[i].color.withValues(alpha: .14),
                            borderRadius: BorderRadius.circular(8)),
                        child: Icon(data.bills[i].icon,
                            color: data.bills[i].color),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(data.bills[i].name,
                                style: TextStyle(
                                    fontWeight: FontWeight.w700, color: ink)),
                            Text(data.bills[i].detail,
                                style: TextStyle(fontSize: 12, color: muted)),
                          ])),
                      Text(_rs(data.bills[i].amount), style: h(18)),
                    ]),
                  ),
                ],
              ]),
      ),
    ]);

    final repairs =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Maintenance History', style: h(24)),
      const SizedBox(height: 12),
      if (data.repairs.isEmpty)
        _Glass(
            child: Text('No maintenance requests yet.',
                style: TextStyle(color: muted)))
      else
        for (final r in data.repairs) ...[
          _Glass(
            padding: const EdgeInsets.all(16),
            onTap: () => data.sample
                ? demoTap('see maintenance')
                : context.push(RouteName.maintenanceList),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(
                  r.status.toLowerCase().contains('complet')
                      ? Icons.task_alt
                      : Icons.pending_actions,
                  color: r.status.toLowerCase().contains('complet')
                      ? const Color(0xFF059669)
                      : const Color(0xFFD97706)),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Row(children: [
                      Expanded(
                          child: Text(r.title,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700, color: ink))),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 2),
                        decoration: BoxDecoration(
                            color: (r.status.toLowerCase().contains('complet')
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFD97706))
                                .withValues(alpha: .15),
                            borderRadius: BorderRadius.circular(999)),
                        child: Text(r.status.toUpperCase(),
                            style: const TextStyle(
                                fontSize: 10, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(r.detail,
                        style: TextStyle(color: muted, fontSize: 14)),
                  ])),
            ]),
          ),
          const SizedBox(height: 12),
        ],
    ]);

    final agreement =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('My Agreement', style: h(24)),
      const SizedBox(height: 12),
      _Glass(
        padding: EdgeInsets.zero,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            height: 128,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  colors: [_indigo, _indigo2, Color(0xFF571AC0)]),
              borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Stack(children: [
              const Center(
                  child:
                      Icon(Icons.apartment, size: 64, color: Colors.white70)),
              Positioned(
                left: 16,
                bottom: 16,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .92),
                      borderRadius: BorderRadius.circular(8)),
                  child: Text(data.unitLabel,
                      style: const TextStyle(
                          color: _indigo,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('Lease Term',
                          style: TextStyle(fontSize: 12, color: muted)),
                      Text(data.leaseTerm,
                          style: TextStyle(
                              fontWeight: FontWeight.w700, color: ink)),
                    ])),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('Ends On', style: TextStyle(fontSize: 12, color: muted)),
                  Text(data.leaseEnds,
                      style:
                          TextStyle(fontWeight: FontWeight.w700, color: ink)),
                ]),
              ]),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(
                    child: OutlinedButton(
                  onPressed: () => data.sample || data.leaseId == null
                      ? (data.sample
                          ? demoTap('view your agreement')
                          : context.push(RouteName.acceptInvite))
                      : context.push('/leases/${data.leaseId}'),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: primary,
                      side: const BorderSide(color: _indigo2),
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  child: const Text('View Full PDF'),
                )),
                const SizedBox(width: 14),
                Expanded(
                    child: FilledButton(
                  onPressed: () => data.sample
                      ? demoTap('request move-out')
                      : context.push(RouteName.messages),
                  style: FilledButton.styleFrom(
                      backgroundColor: dark
                          ? const Color(0xFF93000A)
                          : const Color(0xFFFFDAD6),
                      foregroundColor:
                          dark ? Colors.white : const Color(0xFF93000A),
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  child: const Text('Request Move-out'),
                )),
              ]),
            ]),
          ),
        ]),
      ),
    ]);

    return Container(
      color: dark ? const Color(0xFF0B1C30) : const Color(0xFFF8F9FF),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth >= 900;
            final actions = Row(children: [
              Expanded(
                  child: action(
                      'Pay Rent',
                      Icons.payments,
                      _indigo2,
                      () => data.sample || data.leaseId == null
                          ? (data.sample
                              ? demoTap('pay rent')
                              : context.push(RouteName.paymentHistory))
                          : context.push('/payments/pay/${data.leaseId}'))),
              const SizedBox(width: 16),
              Expanded(
                  child: action(
                      'Maintenance',
                      Icons.build,
                      _green,
                      () => data.sample
                          ? demoTap('request maintenance')
                          : context.push(RouteName.createMaintenance))),
            ]);
            if (!wide) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    countdown,
                    const SizedBox(height: 24),
                    actions,
                    const SizedBox(height: 24),
                    bills,
                    const SizedBox(height: 24),
                    repairs,
                    const SizedBox(height: 12),
                    agreement,
                  ]);
            }
            return Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 3, child: countdown),
                const SizedBox(width: 24),
                Expanded(flex: 2, child: actions),
              ]),
              const SizedBox(height: 24),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: bills),
                const SizedBox(width: 24),
                Expanded(child: repairs),
              ]),
              const SizedBox(height: 24),
              agreement,
            ]);
          }),
        ),
      ),
    );
  }
}
