import 'dart:convert';
import 'dart:math' as math;

import '../maintenance/data/models/maintenance_request_model.dart';
import '../payments/data/models/payment_model.dart';
import '../properties/data/models/property_model.dart';

/// Pure logic for the "better features" pass (2026-12-31): BS dates,
/// static-QR payment methods, WhatsApp/map links, meter maths,
/// income/overdue rollups, generated in-app alerts, agreement
/// documents and admin exports. No widgets, no network — unit tested.

// ---------------------------------------------------------------- BS date
/// Bikram Sambat conversion for the published table below.
///
/// BS month lengths are set year-by-year by Nepal's calendar
/// committee, so a formula would be wrong. This table covers
/// BS 2079–2084 (14 Apr 2022 – 12 Apr 2028); 2084 is the standard
/// provisional projection. Dates outside the table return null and
/// the UI shows the AD date only — never a guessed BS date.
class BsDate {
  const BsDate(this.year, this.month, this.day);
  final int year;
  final int month; // 1..12
  final int day;

  static const monthNames = [
    'Baisakh',
    'Jestha',
    'Ashadh',
    'Shrawan',
    'Bhadra',
    'Ashwin',
    'Kartik',
    'Mangsir',
    'Poush',
    'Magh',
    'Falgun',
    'Chaitra',
  ];
  static const monthNamesNe = [
    'वैशाख',
    'जेठ',
    'असार',
    'साउन',
    'भदौ',
    'असोज',
    'कात्तिक',
    'मंसिर',
    'पुस',
    'माघ',
    'फागुन',
    'चैत',
  ];

  String get monthName => monthNames[month - 1];
  String format() => '$day $monthName $year BS';
  String formatShort() =>
      '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')} BS';

  @override
  bool operator ==(Object other) =>
      other is BsDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;
  @override
  int get hashCode => Object.hash(year, month, day);
  @override
  String toString() => format();
}

/// (BS year, AD date of 1 Baisakh, month lengths Baisakh..Chaitra)
const _bsTable = <(int, (int, int, int), List<int>)>[
  (2079, (2022, 4, 14), [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30]),
  (2080, (2023, 4, 14), [31, 32, 31, 32, 31, 30, 30, 30, 29, 29, 30, 30]),
  (2081, (2024, 4, 13), [31, 32, 31, 32, 31, 30, 30, 30, 29, 30, 29, 31]),
  (2082, (2025, 4, 14), [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30]),
  (2083, (2026, 4, 14), [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30]),
  (2084, (2027, 4, 14), [31, 31, 32, 31, 31, 30, 30, 30, 29, 30, 30, 30]),
];

BsDate? adToBs(DateTime ad) {
  final day = DateTime(ad.year, ad.month, ad.day);
  for (final (year, start, months) in _bsTable) {
    final startDay = DateTime(start.$1, start.$2, start.$3);
    final yearDays = months.fold<int>(0, (a, b) => a + b);
    final offset = day.difference(startDay).inDays;
    if (offset < 0 || offset >= yearDays) continue;
    var remaining = offset;
    for (var m = 0; m < 12; m++) {
      if (remaining < months[m]) return BsDate(year, m + 1, remaining + 1);
      remaining -= months[m];
    }
  }
  return null;
}

/// "31 Dec 2026 · 16 Poush 2083 BS" style label; AD only outside table.
String adBsLabel(DateTime ad) {
  const adMonths = [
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
    'Dec',
  ];
  final adPart = '${ad.day} ${adMonths[ad.month - 1]} ${ad.year}';
  final bs = adToBs(ad);
  return bs == null ? adPart : '$adPart · ${bs.format()}';
}

// ------------------------------------------------------- payment methods
/// How the tenant says they paid. eSewa/FonePay are static-QR
/// (landlord's own QR image, cashier-style manual confirmation by the
/// landlord) — there is no payment-gateway API or merchant secret in
/// the app, and a payment only becomes "paid" when the landlord
/// confirms it, exactly like every other recorded payment.
enum PayMethod {
  esewa('esewa', 'eSewa QR'),
  fonepay('fonepay', 'FonePay QR'),
  bank('bank', 'Bank transfer'),
  cash('cash', 'Cash'),
  other('other', 'Other');

  const PayMethod(this.code, this.label);
  final String code;
  final String label;

  bool get needsQr => this == PayMethod.esewa || this == PayMethod.fonepay;

  static PayMethod fromCode(String? code) => PayMethod.values.firstWhere(
        (m) => m.code == (code ?? '').toLowerCase(),
        orElse: () => PayMethod.other,
      );
}

// ------------------------------------------------------------ links
/// Normalise a Nepali mobile number to international digits for
/// wa.me links. Returns null when it does not look like a mobile.
String? normalizeNepalPhone(String? raw) {
  if (raw == null) return null;
  var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00977')) digits = digits.substring(5);
  if (digits.startsWith('977') && digits.length == 13) {
    digits = digits.substring(3);
  }
  if (digits.length == 10 && digits.startsWith('9')) return '977$digits';
  return null;
}

String? whatsappLink(String? phone, String message) {
  final normalized = normalizeNepalPhone(phone);
  if (normalized == null) return null;
  return 'https://wa.me/$normalized?text=${Uri.encodeComponent(message)}';
}

/// Google Maps link from saved coordinates, else an address search.
/// Null when the property has neither — no invented pin.
String? mapLink(PropertyModel p) {
  if (p.latitude != null && p.longitude != null) {
    return 'https://www.google.com/maps/search/?api=1'
        '&query=${p.latitude},${p.longitude}';
  }
  final query = [p.addressLine, p.city, p.district, p.province]
      .whereType<String>()
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .join(', ');
  if (query.isEmpty) return null;
  return 'https://www.google.com/maps/search/?api=1'
      '&query=${Uri.encodeComponent(query)}';
}

double haversineKm(double lat1, double lng1, double lat2, double lng2) {
  const earthKm = 6371.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLng = (lng2 - lng1) * math.pi / 180;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return earthKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

// ------------------------------------------------------------ meter maths
class MeterResult {
  const MeterResult({required this.units, required this.total, this.error});
  final num units;
  final num total;
  final String? error;
  bool get isValid => error == null;
}

/// Utility amount from meter readings. A current reading below the
/// previous one is an error (meter replaced/reset must be entered as
/// a fresh previous reading), never a negative bill.
MeterResult meterCalculation({
  required num previousReading,
  required num currentReading,
  required num ratePerUnit,
  num fixedCharge = 0,
}) {
  for (final (value, label) in [
    (previousReading, 'Previous reading'),
    (currentReading, 'Current reading'),
    (ratePerUnit, 'Rate per unit'),
    (fixedCharge, 'Fixed charge'),
  ]) {
    if (!value.isFinite || value < 0 || value > 100000000) {
      return MeterResult(
          units: 0, total: 0, error: '$label must be 0 or more.');
    }
  }
  if (currentReading < previousReading) {
    return const MeterResult(
        units: 0,
        total: 0,
        error: 'Current reading is below the previous reading. '
            'If the meter was replaced, enter the new meter start '
            'as the previous reading.');
  }
  final units = currentReading - previousReading;
  final total = (units * ratePerUnit + fixedCharge);
  return MeterResult(units: units, total: (total * 100).round() / 100);
}

// ------------------------------------------------- income / overdue
class MonthTotal {
  const MonthTotal(this.year, this.month, this.total, this.count);
  final int year;
  final int month;
  final num total;
  final int count;
  String get label {
    const names = [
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
      'Dec',
    ];
    return '${names[month - 1]} ${year % 100}';
  }

  /// BS month containing the middle of this AD month (for chart axis).
  String get bsLabel {
    final bs = adToBs(DateTime(year, month, 15));
    return bs == null ? label : bs.monthName.substring(0, 3);
  }
}

/// Paid totals for the last [months] AD months, oldest first.
/// Uses paid_at when present, else the due date.
List<MonthTotal> monthlyPaidTotals(List<PaymentModel> payments,
    {int months = 6, DateTime? now}) {
  final today = now ?? DateTime.now();
  final buckets = <(int, int), (num, int)>{};
  for (var i = months - 1; i >= 0; i--) {
    final d = DateTime(today.year, today.month - i, 1);
    buckets[(d.year, d.month)] = (0, 0);
  }
  for (final p in payments) {
    if (p.paymentStatus.toLowerCase() != 'paid') continue;
    final when = (p.paidAt ?? p.dueDate).toLocal();
    final key = (when.year, when.month);
    final current = buckets[key];
    if (current == null) continue;
    buckets[key] = (current.$1 + p.amount, current.$2 + 1);
  }
  return [
    for (final e in buckets.entries)
      MonthTotal(e.key.$1, e.key.$2, e.value.$1, e.value.$2),
  ];
}

bool isOverduePayment(PaymentModel p, {DateTime? now}) {
  final status = p.paymentStatus.toLowerCase();
  if (status == 'paid' || status == 'cancelled' || status == 'refunded') {
    return false;
  }
  final today = now ?? DateTime.now();
  final due = DateTime(p.dueDate.year, p.dueDate.month, p.dueDate.day);
  return due.isBefore(DateTime(today.year, today.month, today.day));
}

/// Unpaid + past due, most overdue first.
List<PaymentModel> overduePayments(List<PaymentModel> payments,
    {DateTime? now}) {
  final out = payments.where((p) => isOverduePayment(p, now: now)).toList()
    ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return out;
}

// ------------------------------------------------- generated in-app alerts
/// An alert derived on-device from rows the user can already see.
/// Honest scope: Rent Guru has no push service (no FCM/APNs sender),
/// so these are in-app alerts, generated fresh each open. Server
/// notifications (rent due/maintenance triggers) still arrive in the
/// same inbox; generated ones are labelled and never stored.
class GeneratedAlert {
  const GeneratedAlert(
      {required this.id,
      required this.title,
      required this.body,
      required this.route,
      required this.severity});
  final String id;
  final String title;
  final String body;
  final String route;
  final int severity; // 0 info, 1 soon, 2 overdue/urgent
}

List<GeneratedAlert> generatedAlerts({
  required List<PaymentModel> payments,
  required List<MaintenanceRequestModel> maintenance,
  required bool isTenant,
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final todayDay = DateTime(today.year, today.month, today.day);
  final alerts = <GeneratedAlert>[];
  for (final p in payments) {
    final status = p.paymentStatus.toLowerCase();
    if (status == 'paid' || status == 'cancelled' || status == 'refunded') {
      continue;
    }
    final due = DateTime(p.dueDate.year, p.dueDate.month, p.dueDate.day);
    final days = due.difference(todayDay).inDays;
    if (days > 7) continue;
    final amount = 'Rs ${p.amount.toStringAsFixed(0)}';
    alerts.add(GeneratedAlert(
      id: 'pay-${p.id}',
      title: days < 0
          ? 'Rent overdue'
          : days == 0
              ? 'Rent due today'
              : 'Rent due in $days day${days == 1 ? '' : 's'}',
      body: '$amount due ${adBsLabel(p.dueDate)}'
          '${isTenant ? ' — pay and share the reference.' : ' — follow up with the tenant.'}',
      route: isTenant ? '/payments' : '/landlord/payments',
      severity: days < 0 ? 2 : (days <= 2 ? 1 : 0),
    ));
  }
  for (final m in maintenance) {
    final status = m.status.toLowerCase();
    if (status == 'completed' || status == 'cancelled') continue;
    final urgent = m.priority.toLowerCase() == 'urgent' ||
        m.priority.toLowerCase() == 'emergency' ||
        m.priority.toLowerCase() == 'high';
    alerts.add(GeneratedAlert(
      id: 'maint-${m.id}',
      title: 'Repair ${status.replaceAll('_', ' ')}',
      body: m.title.isEmpty ? m.description : m.title,
      route: isTenant ? '/maintenance' : '/landlord/maintenance',
      severity: urgent ? 2 : 1,
    ));
  }
  alerts.sort((a, b) => b.severity.compareTo(a.severity));
  return alerts;
}

// ------------------------------------------------------- agreement document
String _esc(Object? v) => (v ?? '')
    .toString()
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// Signature-pad strokes (normalised 0..1 points) as an inline SVG
/// for the printable agreement. Empty strokes => a blank sign line.
String signatureSvg(List<List<(double, double)>> strokes,
    {int width = 320, int height = 110}) {
  final paths = <String>[];
  for (final stroke in strokes) {
    if (stroke.length < 2) continue;
    final points = stroke
        .map((p) => '${(p.$1.clamp(0, 1) * width).toStringAsFixed(1)},'
            '${(p.$2.clamp(0, 1) * height).toStringAsFixed(1)}')
        .join(' ');
    paths.add('<polyline points="$points" fill="none" '
        'stroke="#14213d" stroke-width="2.4" stroke-linecap="round" '
        'stroke-linejoin="round"/>');
  }
  if (paths.isEmpty) return '';
  return '<svg width="$width" height="$height" '
      'viewBox="0 0 $width $height" xmlns="http://www.w3.org/2000/svg">'
      '${paths.join()}</svg>';
}

/// Printable rental agreement (HTML -> browser print / Save as PDF,
/// same route as receipts; no PDF package in the app). Only fields
/// the caller actually has are printed. The signature pad drawing is
/// an acknowledgement placeholder, not a certified digital signature.
String agreementHtml({
  required String propertyTitle,
  String? propertyAddress,
  String? landlordName,
  String? tenantName,
  required num monthlyRent,
  required num securityDeposit,
  DateTime? startDate,
  DateTime? endDate,
  String? leaseId,
  List<List<(double, double)>> tenantSignature = const [],
  List<List<(double, double)>> landlordSignature = const [],
}) {
  String row(String k, String v) =>
      '<tr><td class="k">${_esc(k)}</td><td>${_esc(v)}</td></tr>';
  String money(num v) => 'Rs ${v.toStringAsFixed(0)}';
  final rows = [
    row('Property', propertyTitle),
    if (propertyAddress != null && propertyAddress.trim().isNotEmpty)
      row('Address', propertyAddress.trim()),
    if (landlordName != null && landlordName.trim().isNotEmpty)
      row('Landlord', landlordName.trim()),
    if (tenantName != null && tenantName.trim().isNotEmpty)
      row('Tenant', tenantName.trim()),
    row('Monthly rent', money(monthlyRent)),
    row('Security deposit', money(securityDeposit)),
    if (startDate != null) row('Start date', adBsLabel(startDate)),
    if (endDate != null) row('End date', adBsLabel(endDate)),
    if (leaseId != null && leaseId.isNotEmpty) row('Lease ID', leaseId),
  ].join('\n');
  String signBlock(String label, List<List<(double, double)>> strokes) {
    final svg = signatureSvg(strokes);
    return '<div class="sign"><div class="signbox">'
        '${svg.isEmpty ? '<span class="hint">Sign here</span>' : svg}'
        '</div><div class="signlabel">${_esc(label)}</div></div>';
  }

  return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<title>Rental Agreement — ${_esc(propertyTitle)}</title>
<style>
  body{font-family:Arial,Helvetica,sans-serif;color:#14213d;margin:40px;}
  .card{max-width:720px;margin:auto;border:2px solid #14213d;border-radius:12px;padding:32px;}
  h1{font-size:24px;margin:0 0 4px;}
  .sub{color:#555;margin:0 0 18px;}
  table{width:100%;border-collapse:collapse;}
  td{padding:9px 6px;border-bottom:1px solid #e3e6ee;font-size:15px;}
  td.k{color:#555;width:34%;}
  .terms{margin-top:18px;font-size:14px;line-height:1.55;}
  .signs{display:flex;gap:32px;margin-top:36px;flex-wrap:wrap;}
  .sign{flex:1;min-width:260px;}
  .signbox{height:110px;border-bottom:2px solid #14213d;display:flex;align-items:flex-end;}
  .hint{color:#aaa;font-size:13px;padding-bottom:6px;}
  .signlabel{margin-top:8px;font-size:14px;color:#333;}
  .foot{margin-top:24px;color:#777;font-size:12px;}
  @media print{body{margin:0}.card{border:none}}
</style></head><body><div class="card">
<h1>Rental Agreement / भाडा सम्झौता</h1>
<p class="sub">Generated by Rent Guru on ${_esc(adBsLabel(DateTime.now()))}</p>
<table>$rows</table>
<div class="terms">
<p>The tenant agrees to pay the monthly rent above on or before the due
date each month, keep the property in good condition, and inform the
landlord of repairs needed. The landlord agrees to provide the property
as described and return the security deposit at the end of the lease,
less any agreed deductions for damage or unpaid bills.</p>
<p>Both parties should read this document fully, fill any missing
details, and keep a signed copy. This generated document is a starting
template, not legal advice.</p>
</div>
<div class="signs">
${signBlock('Tenant signature', tenantSignature)}
${signBlock('Landlord signature', landlordSignature)}
</div>
<p class="foot">Signature drawings are acknowledgement placeholders
captured in the app, not certified digital signatures.</p>
</div></body></html>''';
}

// ------------------------------------------------------- admin exports
String _csvCell(Object? v) {
  var s = (v ?? '').toString();
  if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
  return '"${s.replaceAll('"', '""')}"';
}

String auditCsv(List<Map<String, dynamic>> logs) => [
      'created_at,action,entity,entity_id,performed_by',
      for (final log in logs)
        [
          _csvCell(log['created_at']),
          _csvCell(log['action']),
          _csvCell(log['entity']),
          _csvCell(log['entity_id']),
          _csvCell(log['performed_by']),
        ].join(','),
    ].join('\n');

/// Combined admin backup: counts + the audit rows the admin can
/// already see. Deliberately metadata-only (no `changes` payloads,
/// no other users' private records beyond admin-visible audit rows).
String adminBackupJson(List<Map<String, dynamic>> logs, {DateTime? now}) {
  return const JsonEncoder.withIndent('  ').convert({
    'app': 'Rent Guru',
    'backup_version': 3,
    'kind': 'admin_audit_backup',
    'exported_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
    'counts': {'audit_logs': logs.length},
    'audit_logs': [
      for (final log in logs)
        {
          'id': log['id'],
          'created_at': log['created_at'],
          'action': log['action'],
          'entity': log['entity'],
          'entity_id': log['entity_id'],
          'performed_by': log['performed_by'],
        },
    ],
  });
}
