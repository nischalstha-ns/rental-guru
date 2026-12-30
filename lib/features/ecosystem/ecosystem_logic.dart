import 'dart:convert';

import '../leases/data/models/lease_model.dart';
import '../payments/data/models/payment_model.dart';
import '../properties/data/models/property_model.dart';
import 'ecosystem_models.dart';

/// Pure ecosystem calculations: late fee, VAT, billing cycles,
/// utility splits, deposit balances, financial reports, agreement
/// expiry, exports/backup, audit filtering. Unit-tested, no network.

num round2(num v) => (v * 100).round() / 100;

// --- Late fee -------------------------------------------------------
class LateFeeResult {
  final num fee;
  final int daysLate; // after grace
  final bool inGrace;
  const LateFeeResult(this.fee, this.daysLate, this.inGrace);
}

LateFeeResult lateFee({
  required num amountDue,
  required DateTime dueDate,
  required BillingConfig config,
  DateTime? asOf,
}) {
  final today = asOf ?? DateTime.now();
  final day = DateTime(today.year, today.month, today.day);
  final due = DateTime(dueDate.year, dueDate.month, dueDate.day);
  final rawLate = day.difference(due).inDays;
  if (rawLate <= config.graceDays || amountDue <= 0) {
    return LateFeeResult(0, 0, rawLate > 0);
  }
  final daysLate = rawLate - config.graceDays;
  num fee = switch (config.lateFeeType) {
    'flat' => config.lateFeeValue,
    'percent' => amountDue * config.lateFeeValue / 100,
    _ => 0,
  };
  if (config.lateFeeCap != null && fee > config.lateFeeCap!) {
    fee = config.lateFeeCap!;
  }
  if (fee < 0) fee = 0;
  return LateFeeResult(round2(fee), daysLate, false);
}

// --- VAT ------------------------------------------------------------
class VatSplit {
  final num net, vat, gross;
  const VatSplit(this.net, this.vat, this.gross);
}

/// Splits [amount] per config. Disabled VAT => net == gross, vat 0.
/// Inclusive: amount already contains VAT. Exclusive: VAT added on top.
VatSplit vatSplit(num amount, BillingConfig config) {
  if (!config.vatEnabled || config.vatRatePercent <= 0 || amount <= 0) {
    return VatSplit(round2(amount), 0, round2(amount));
  }
  final rate = config.vatRatePercent / 100;
  if (config.vatInclusive) {
    final net = amount / (1 + rate);
    return VatSplit(round2(net), round2(amount - net), round2(amount));
  }
  final vat = amount * rate;
  return VatSplit(round2(amount), round2(vat), round2(amount + vat));
}

// --- Billing cycles -------------------------------------------------
int cycleMonths(String cycle) => switch (cycle) {
      'quarterly' => 3,
      'half_yearly' => 6,
      'yearly' => 12,
      _ => 1,
    };

/// Next [count] due dates on/after [from], anchored to config.dueDay
/// (clamped 1-28 so February never skips), stepping by cycle length.
List<DateTime> upcomingDueDates(BillingConfig config,
    {DateTime? from, int count = 6}) {
  final start = from ?? DateTime.now();
  final step = cycleMonths(config.cycle);
  final day = config.dueDay.clamp(1, 28);
  var cursor = DateTime(start.year, start.month, day);
  final startDay = DateTime(start.year, start.month, start.day);
  // First reach the next anchor day, then step by the cycle length
  // (stepping by the cycle here would skip whole months).
  while (cursor.isBefore(startDay)) {
    cursor = DateTime(cursor.year, cursor.month + 1, day);
  }
  return [
    for (var i = 0; i < count; i++)
      DateTime(cursor.year, cursor.month + step * i, day)
  ];
}

/// Amount billed per cycle from a monthly rent.
num cycleAmount(num monthlyRent, BillingConfig config) =>
    round2(monthlyRent * cycleMonths(config.cycle));

// --- Utility split --------------------------------------------------
/// Split a shared utility total equally across [shares] rooms/tenants.
/// Remainder paisa go to the first share so parts sum exactly to total.
List<num> splitEqually(num total, int shares) {
  if (shares <= 0) return const [];
  final each = round2(total / shares);
  final parts = List<num>.filled(shares, each);
  parts[0] = round2(total - each * (shares - 1));
  return parts;
}

// --- Financial reports ----------------------------------------------
class FinancialSummary {
  final num rentCollected, otherIncome, expenses, utilityCollected;
  final num depositsHeld, depositsRefundable, utilityOutstanding;
  final int propertyCount, roomCount, occupiedRooms;
  const FinancialSummary(
      {required this.rentCollected,
      required this.otherIncome,
      required this.expenses,
      required this.utilityCollected,
      required this.depositsHeld,
      required this.depositsRefundable,
      required this.utilityOutstanding,
      required this.propertyCount,
      required this.roomCount,
      required this.occupiedRooms});
  num get totalIncome => rentCollected + otherIncome + utilityCollected;
  num get net => totalIncome - expenses;
  double? get roomOccupancyRate =>
      roomCount == 0 ? null : occupiedRooms / roomCount;
}

FinancialSummary financialSummary({
  required List<PaymentModel> payments,
  required List<LedgerEntry> ledger,
  required List<UtilityBill> utilityBills,
  required List<DepositRecord> deposits,
  required List<PropertyModel> properties,
  required List<RoomUnit> rooms,
}) {
  num sum(Iterable<num> xs) => xs.fold<num>(0, (a, b) => a + b);
  return FinancialSummary(
    rentCollected: sum(payments
        .where((p) => p.paymentStatus.toLowerCase() == 'paid')
        .map((p) => p.amount)),
    otherIncome: sum(ledger.where((e) => e.isIncome).map((e) => e.amount)),
    expenses: sum(ledger.where((e) => !e.isIncome).map((e) => e.amount)),
    utilityCollected: sum(utilityBills.map((b) => b.amountPaid)),
    depositsHeld: sum(deposits.map((d) => d.amountHeld)),
    depositsRefundable: sum(deposits.map((d) => d.refundable)),
    utilityOutstanding: sum(utilityBills.map((b) => b.balance)),
    propertyCount: properties.length,
    roomCount: rooms.length,
    occupiedRooms: rooms.where((r) => r.isOccupied).length,
  );
}

class PropertyFinance {
  final String propertyId, title;
  final num income, expenses;
  final int activeLeases;
  const PropertyFinance(this.propertyId, this.title, this.income, this.expenses,
      this.activeLeases);
  num get net => income - expenses;
}

/// Multi-property rollup: paid rent (via lease->property) + ledger
/// income/expense tagged to the property. Untagged ledger rows are
/// portfolio-level and excluded here (counted in the summary above).
List<PropertyFinance> perPropertyFinance({
  required List<PropertyModel> properties,
  required List<LeaseModel> leases,
  required List<PaymentModel> payments,
  required List<LedgerEntry> ledger,
}) {
  final leaseProperty = {for (final l in leases) l.id: l.propertyId};
  return [
    for (final p in properties)
      PropertyFinance(
        p.id,
        p.title,
        payments
                .where((pay) =>
                    pay.paymentStatus.toLowerCase() == 'paid' &&
                    leaseProperty[pay.leaseId] == p.id)
                .fold<num>(0, (s, pay) => s + pay.amount) +
            ledger
                .where((e) => e.isIncome && e.propertyId == p.id)
                .fold<num>(0, (s, e) => s + e.amount),
        ledger
            .where((e) => !e.isIncome && e.propertyId == p.id)
            .fold<num>(0, (s, e) => s + e.amount),
        leases
            .where((l) =>
                l.propertyId == p.id && l.status.toLowerCase() == 'active')
            .length,
      )
  ]..sort((a, b) => b.net.compareTo(a.net));
}

/// Ledger income/expense by category, largest first.
Map<String, num> ledgerByCategory(List<LedgerEntry> ledger,
    {required bool income}) {
  final out = <String, num>{};
  for (final e in ledger.where((e) => e.isIncome == income)) {
    out[e.category] = (out[e.category] ?? 0) + e.amount;
  }
  final entries = out.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return Map.fromEntries(entries);
}

// --- Agreement expiry -----------------------------------------------
enum ExpiryBucket { expired, within30, within90, later, noDate }

ExpiryBucket expiryBucket(DateTime? expiry, {DateTime? now}) {
  if (expiry == null) return ExpiryBucket.noDate;
  final today = now ?? DateTime.now();
  final days = DateTime(expiry.year, expiry.month, expiry.day)
      .difference(DateTime(today.year, today.month, today.day))
      .inDays;
  if (days < 0) return ExpiryBucket.expired;
  if (days <= 30) return ExpiryBucket.within30;
  if (days <= 90) return ExpiryBucket.within90;
  return ExpiryBucket.later;
}

List<AgreementDoc> agreementsByExpiry(List<AgreementDoc> docs) {
  final sorted = [...docs]..sort((a, b) {
      if (a.expiryDate == null && b.expiryDate == null) return 0;
      if (a.expiryDate == null) return 1;
      if (b.expiryDate == null) return -1;
      return a.expiryDate!.compareTo(b.expiryDate!);
    });
  return sorted;
}

// --- Audit filtering --------------------------------------------------
List<ActivityEntry> filterActivity(List<ActivityEntry> items,
    {String query = '', String? entity}) {
  final q = query.trim().toLowerCase();
  return items.where((a) {
    if (entity != null && entity.isNotEmpty && a.entity != entity) {
      return false;
    }
    if (q.isEmpty) return true;
    return a.action.toLowerCase().contains(q) ||
        a.entity.toLowerCase().contains(q) ||
        (a.entityId ?? '').toLowerCase().contains(q) ||
        (a.actorId ?? '').toLowerCase().contains(q);
  }).toList();
}

// --- Exports / backup -------------------------------------------------
String _csvCell(Object? v) {
  var s = (v ?? '').toString();
  if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
  return '"${s.replaceAll('"', '""')}"';
}

String ledgerCsv(List<LedgerEntry> ledger) => [
      'date,kind,category,amount_rs,property_id,method,note',
      for (final e in ledger)
        [
          e.entryDate.toIso8601String().split('T').first,
          _csvCell(e.kind),
          _csvCell(e.category),
          e.amount,
          _csvCell(e.propertyId ?? ''),
          _csvCell(e.paymentMethod ?? ''),
          _csvCell(e.note ?? ''),
        ].join(','),
    ].join('\n');

String utilityCsv(List<UtilityBill> bills) => [
      'type,period,units,rate,fixed,total_rs,paid_rs,balance_rs,status,due',
      for (final b in bills)
        [
          _csvCell(b.utilityType),
          _csvCell(b.periodLabel ?? ''),
          b.units,
          b.ratePerUnit,
          b.fixedCharge,
          round2(b.total),
          b.amountPaid,
          round2(b.balance),
          _csvCell(b.status),
          b.dueDate?.toIso8601String().split('T').first ?? '',
        ].join(','),
    ].join('\n');

String depositsCsv(List<DepositRecord> deposits) => [
      'status,held_rs,deductions_rs,refunded_rs,refundable_rs,property_id,note',
      for (final d in deposits)
        [
          _csvCell(d.status),
          d.amountHeld,
          d.deductions,
          d.amountRefunded,
          round2(d.refundable),
          _csvCell(d.propertyId ?? ''),
          _csvCell(d.note ?? ''),
        ].join(','),
    ].join('\n');

/// Full ecosystem backup (v2). Copy for the owner's records; import
/// below validates and previews — it never writes silently.
String ecosystemBackupJson(EcosystemData data, {DateTime? now}) {
  return const JsonEncoder.withIndent('  ').convert({
    'app': 'Rent Guru',
    'backup_version': 2,
    'exported_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'counts': {
      'buildings': data.buildings.length,
      'rooms': data.rooms.length,
      'utility_bills': data.utilityBills.length,
      'ledger_entries': data.ledger.length,
      'deposits': data.deposits.length,
      'billing_configs': data.billingConfigs.length,
      'agreements': data.agreements.length,
    },
    'buildings': data.buildings.map((e) => e.toJson()).toList(),
    'rooms': data.rooms.map((e) => e.toJson()).toList(),
    'utility_bills': data.utilityBills.map((e) => e.toJson()).toList(),
    'ledger_entries': data.ledger.map((e) => e.toJson()).toList(),
    'deposits': data.deposits.map((e) => e.toJson()).toList(),
    'billing_configs': data.billingConfigs.map((e) => e.toJson()).toList(),
    'agreements': data.agreements.map((e) => e.toJson()).toList(),
  });
}

class BackupPreview {
  final Map<String, int> counts;
  final String? error;
  const BackupPreview(this.counts, [this.error]);
  bool get isValid => error == null;
  int get total => counts.values.fold(0, (a, b) => a + b);
}

/// Validate a pasted backup before any restore step. Returns counts
/// per section; malformed / foreign JSON is rejected with a reason.
BackupPreview previewBackup(String text) {
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return const BackupPreview({}, 'That is not valid JSON.');
  }
  if (decoded is! Map<String, dynamic>) {
    return const BackupPreview({}, 'Backup must be a JSON object.');
  }
  if (decoded['app'] != 'Rent Guru') {
    return const BackupPreview({}, 'Not a Rent Guru backup file.');
  }
  const sections = [
    'buildings',
    'rooms',
    'utility_bills',
    'ledger_entries',
    'deposits',
    'billing_configs',
    'agreements',
  ];
  final counts = <String, int>{};
  for (final s in sections) {
    final v = decoded[s];
    if (v == null) {
      counts[s] = 0;
    } else if (v is List) {
      counts[s] = v.length;
    } else {
      return BackupPreview({}, 'Section "$s" is not a list.');
    }
  }
  return BackupPreview(counts);
}
