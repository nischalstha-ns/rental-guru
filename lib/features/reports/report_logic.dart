import 'dart:convert';

import '../leases/data/models/lease_model.dart';
import '../maintenance/data/models/maintenance_request_model.dart';
import '../payments/data/models/payment_model.dart';
import '../properties/data/models/property_model.dart';
import '../reminders/reminders_logic.dart' show isUnpaid;

/// Pure report calculations (monthly summary, occupancy, overdue,
/// exports) so they can be unit tested without widgets or network.

class MonthSummary {
  final DateTime month; // first day of month
  final num collected; // paid, by paid_at (fallback due_date)
  final num due; // everything due that month
  final num unpaid; // due that month and still unpaid
  final int paymentCount;
  const MonthSummary({
    required this.month,
    required this.collected,
    required this.due,
    required this.unpaid,
    required this.paymentCount,
  });

  double get collectionRate => due == 0 ? 0 : collected / due;
}

/// Last [months] calendar months ending with the current month,
/// oldest first.
List<MonthSummary> monthlySummaries(List<PaymentModel> payments,
    {int months = 6, DateTime? now}) {
  final today = now ?? DateTime.now();
  final out = <MonthSummary>[];
  for (var i = months - 1; i >= 0; i--) {
    final month = DateTime(today.year, today.month - i, 1);
    bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;
    var collected = 0.0, due = 0.0, unpaid = 0.0;
    var count = 0;
    for (final p in payments) {
      if (inMonth(p.dueDate)) {
        due += p.amount;
        count++;
        if (isUnpaid(p)) unpaid += p.amount;
      }
      if (p.paymentStatus.toLowerCase() == 'paid' &&
          inMonth(p.paidAt ?? p.dueDate)) {
        collected += p.amount;
      }
    }
    out.add(MonthSummary(
      month: month,
      collected: collected,
      due: due,
      unpaid: unpaid,
      paymentCount: count,
    ));
  }
  return out;
}

class Occupancy {
  final int totalHomes;
  final int occupiedHomes;
  final int availableHomes;
  final int activeLeases;
  const Occupancy({
    required this.totalHomes,
    required this.occupiedHomes,
    required this.availableHomes,
    required this.activeLeases,
  });

  /// Null when there are no homes to measure (e.g. tenant view) —
  /// the UI must say so instead of showing a made-up percentage.
  double? get rate => totalHomes == 0 ? null : occupiedHomes / totalHomes;
}

Occupancy occupancyOf(List<PropertyModel> properties, List<LeaseModel> leases) {
  final active =
      leases.where((l) => l.status.toLowerCase() == 'active').toList();
  final propertyIds = properties.map((p) => p.id).toSet();
  final occupied = active
      .map((l) => l.propertyId)
      .where(propertyIds.contains)
      .toSet()
      .length;
  final available = properties
      .where((p) => p.availabilityStatus.toLowerCase().contains('avail'))
      .length;
  return Occupancy(
    totalHomes: properties.length,
    occupiedHomes: occupied,
    availableHomes: available,
    activeLeases: active.length,
  );
}

class OverdueItem {
  final PaymentModel payment;
  final int daysOverdue;
  const OverdueItem(this.payment, this.daysOverdue);
}

/// Unpaid and past due, most overdue first.
List<OverdueItem> overduePayments(List<PaymentModel> payments,
    {DateTime? now, int limit = 10}) {
  final today = now ?? DateTime.now();
  final day = DateTime(today.year, today.month, today.day);
  final items = <OverdueItem>[];
  for (final p in payments) {
    if (!isUnpaid(p)) continue;
    final dueDay = DateTime(p.dueDate.year, p.dueDate.month, p.dueDate.day);
    final days = day.difference(dueDay).inDays;
    if (days > 0) items.add(OverdueItem(p, days));
  }
  items.sort((a, b) => b.daysOverdue.compareTo(a.daysOverdue));
  return items.take(limit).toList();
}

String paymentsCsv(List<PaymentModel> payments) {
  // Quote every text cell and neutralise spreadsheet formula injection:
  // a reference starting with = + - @ (or tab/CR) would otherwise run as
  // a formula when pasted into Excel/Sheets.
  String esc(Object? v) {
    var s = (v ?? '').toString();
    if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  final rows = <String>[
    'date_due,amount_rs,type,status,paid_at,reference',
    for (final p in payments)
      [
        p.dueDate.toIso8601String().split('T').first,
        p.amount,
        esc(p.paymentType),
        esc(p.paymentStatus),
        p.paidAt?.toIso8601String().split('T').first ?? '',
        esc(p.transactionReference ?? ''),
      ].join(','),
  ];
  return rows.join('\n');
}

/// Full JSON backup of what this account can see. It is a copy for the
/// user's own records — there is no import/restore, and the UI says so.
String backupJson({
  required List<PaymentModel> payments,
  required List<LeaseModel> leases,
  required List<PropertyModel> properties,
  required List<MaintenanceRequestModel> maintenance,
  DateTime? now,
}) {
  return const JsonEncoder.withIndent('  ').convert({
    'app': 'Rent Guru',
    'backup_version': 1,
    'exported_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'counts': {
      'payments': payments.length,
      'leases': leases.length,
      'properties': properties.length,
      'maintenance_requests': maintenance.length,
    },
    'payments': payments.map((p) => p.toJson()).toList(),
    'leases': leases.map((l) => l.toJson()).toList(),
    'properties': properties.map((p) => p.toJson()).toList(),
    'maintenance_requests': maintenance.map((m) => m.toJson()).toList(),
  });
}
