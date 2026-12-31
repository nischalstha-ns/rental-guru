/// Ecosystem consolidation models (2026-12-30): buildings/rooms,
/// utility bills, expense/income ledger, deposits/refunds, billing
/// config (late fee + VAT + cycle), agreement documents, activity log.
/// Plain tolerant models matching migration 20261230050000_ecosystem.sql.
num _num(Object? v, [num fallback = 0]) =>
    v is num ? v : num.tryParse('${v ?? ''}') ?? fallback;
int _int(Object? v, [int fallback = 0]) => _num(v, fallback).toInt();
String _str(Object? v, [String fallback = '']) =>
    v is String && v.isNotEmpty ? v : fallback;
String? _strOrNull(Object? v) => v is String && v.isNotEmpty ? v : null;
DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v) : (v is DateTime ? v : null);
bool _bool(Object? v, [bool fallback = false]) => v is bool ? v : fallback;

class Building {
  final String id, landlordId, name;
  final String? addressLine, city;
  final int floors;
  final DateTime? createdAt;
  const Building(
      {required this.id,
      required this.landlordId,
      required this.name,
      this.addressLine,
      this.city,
      this.floors = 1,
      this.createdAt});
  factory Building.fromJson(Map<String, dynamic> j) => Building(
      id: _str(j['id']),
      landlordId: _str(j['landlord_id']),
      name: _str(j['name'], 'Building'),
      addressLine: _strOrNull(j['address_line']),
      city: _strOrNull(j['city']),
      floors: _int(j['floors'], 1),
      createdAt: _date(j['created_at']));
  Map<String, dynamic> toJson() => {
        'id': id,
        'landlord_id': landlordId,
        'name': name,
        'address_line': addressLine,
        'city': city,
        'floors': floors,
        'created_at': createdAt?.toIso8601String(),
      };
}

class RoomUnit {
  final String id,
      landlordId,
      name,
      status; // vacant|occupied|maintenance|off_market
  final String? buildingId, propertyId;
  final int floor;
  final num monthlyRent;
  const RoomUnit(
      {required this.id,
      required this.landlordId,
      required this.name,
      this.buildingId,
      this.propertyId,
      this.floor = 0,
      this.monthlyRent = 0,
      this.status = 'vacant'});
  bool get isOccupied => status == 'occupied';
  factory RoomUnit.fromJson(Map<String, dynamic> j) => RoomUnit(
      id: _str(j['id']),
      landlordId: _str(j['landlord_id']),
      name: _str(j['name'], 'Room'),
      buildingId: _strOrNull(j['building_id']),
      propertyId: _strOrNull(j['property_id']),
      floor: _int(j['floor']),
      monthlyRent: _num(j['monthly_rent']),
      status: _str(j['status'], 'vacant'));
  Map<String, dynamic> toJson() => {
        'id': id,
        'landlord_id': landlordId,
        'building_id': buildingId,
        'property_id': propertyId,
        'name': name,
        'floor': floor,
        'monthly_rent': monthlyRent,
        'status': status,
      };
}

class UtilityBill {
  final String id,
      landlordId,
      utilityType,
      status; // electricity|water|internet|gas|waste|other ; unpaid|paid|partial
  final String? propertyId,
      roomUnitId,
      leaseId,
      tenantId,
      periodLabel,
      note,
      meterPhotoPath;
  final num units, ratePerUnit, fixedCharge, amountPaid;
  final num? previousReading, currentReading;
  final DateTime? dueDate, paidAt;
  const UtilityBill(
      {required this.id,
      required this.landlordId,
      required this.utilityType,
      this.propertyId,
      this.roomUnitId,
      this.leaseId,
      this.tenantId,
      this.periodLabel,
      this.note,
      this.units = 0,
      this.ratePerUnit = 0,
      this.fixedCharge = 0,
      this.amountPaid = 0,
      this.status = 'unpaid',
      this.dueDate,
      this.paidAt,
      this.previousReading,
      this.currentReading,
      this.meterPhotoPath});
  num get total => units * ratePerUnit + fixedCharge;
  num get balance => (total - amountPaid).clamp(0, double.infinity);
  bool get isOverdue =>
      status != 'paid' &&
      dueDate != null &&
      dueDate!.isBefore(DateTime.now()) &&
      balance > 0;
  factory UtilityBill.fromJson(Map<String, dynamic> j) => UtilityBill(
      id: _str(j['id']),
      landlordId: _str(j['landlord_id']),
      utilityType: _str(j['utility_type'], 'other'),
      propertyId: _strOrNull(j['property_id']),
      roomUnitId: _strOrNull(j['room_unit_id']),
      leaseId: _strOrNull(j['lease_id']),
      tenantId: _strOrNull(j['tenant_id']),
      periodLabel: _strOrNull(j['period_label']),
      note: _strOrNull(j['note']),
      units: _num(j['units']),
      ratePerUnit: _num(j['rate_per_unit']),
      fixedCharge: _num(j['fixed_charge']),
      amountPaid: _num(j['amount_paid']),
      status: _str(j['status'], 'unpaid'),
      dueDate: _date(j['due_date']),
      paidAt: _date(j['paid_at']),
      previousReading:
          j['previous_reading'] == null ? null : _num(j['previous_reading']),
      currentReading:
          j['current_reading'] == null ? null : _num(j['current_reading']),
      meterPhotoPath: _strOrNull(j['meter_photo_path']));
  Map<String, dynamic> toJson() => {
        'id': id,
        'landlord_id': landlordId,
        'property_id': propertyId,
        'room_unit_id': roomUnitId,
        'lease_id': leaseId,
        'tenant_id': tenantId,
        'utility_type': utilityType,
        'period_label': periodLabel,
        'units': units,
        'rate_per_unit': ratePerUnit,
        'fixed_charge': fixedCharge,
        'amount_paid': amountPaid,
        'status': status,
        'due_date': dueDate?.toIso8601String().split('T').first,
        'paid_at': paidAt?.toIso8601String(),
        'note': note,
        'previous_reading': previousReading,
        'current_reading': currentReading,
        'meter_photo_path': meterPhotoPath,
      };
}

class LedgerEntry {
  final String id, landlordId, kind, category; // kind: income|expense
  final String? propertyId, buildingId, note, paymentMethod;
  final num amount;
  final DateTime entryDate;
  const LedgerEntry(
      {required this.id,
      required this.landlordId,
      required this.kind,
      required this.category,
      required this.amount,
      required this.entryDate,
      this.propertyId,
      this.buildingId,
      this.note,
      this.paymentMethod});
  bool get isIncome => kind == 'income';
  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
      id: _str(j['id']),
      landlordId: _str(j['landlord_id']),
      kind: _str(j['kind'], 'expense'),
      category: _str(j['category'], 'other'),
      amount: _num(j['amount']),
      entryDate: _date(j['entry_date']) ?? DateTime.now(),
      propertyId: _strOrNull(j['property_id']),
      buildingId: _strOrNull(j['building_id']),
      note: _strOrNull(j['note']),
      paymentMethod: _strOrNull(j['payment_method']));
  Map<String, dynamic> toJson() => {
        'id': id,
        'landlord_id': landlordId,
        'property_id': propertyId,
        'building_id': buildingId,
        'kind': kind,
        'category': category,
        'amount': amount,
        'entry_date': entryDate.toIso8601String().split('T').first,
        'payment_method': paymentMethod,
        'note': note,
      };
}

class DepositRecord {
  final String id,
      landlordId,
      status; // held|partially_refunded|refunded|forfeited
  final String? propertyId, leaseId, tenantId, note;
  final num amountHeld, amountRefunded, deductions;
  final DateTime? receivedAt, refundedAt;
  const DepositRecord(
      {required this.id,
      required this.landlordId,
      this.propertyId,
      this.leaseId,
      this.tenantId,
      this.note,
      this.amountHeld = 0,
      this.amountRefunded = 0,
      this.deductions = 0,
      this.status = 'held',
      this.receivedAt,
      this.refundedAt});
  num get refundable =>
      (amountHeld - deductions - amountRefunded).clamp(0, double.infinity);
  factory DepositRecord.fromJson(Map<String, dynamic> j) => DepositRecord(
      id: _str(j['id']),
      landlordId: _str(j['landlord_id']),
      propertyId: _strOrNull(j['property_id']),
      leaseId: _strOrNull(j['lease_id']),
      tenantId: _strOrNull(j['tenant_id']),
      note: _strOrNull(j['note']),
      amountHeld: _num(j['amount_held']),
      amountRefunded: _num(j['amount_refunded']),
      deductions: _num(j['deductions']),
      status: _str(j['status'], 'held'),
      receivedAt: _date(j['received_at']),
      refundedAt: _date(j['refunded_at']));
  Map<String, dynamic> toJson() => {
        'id': id,
        'landlord_id': landlordId,
        'property_id': propertyId,
        'lease_id': leaseId,
        'tenant_id': tenantId,
        'amount_held': amountHeld,
        'amount_refunded': amountRefunded,
        'deductions': deductions,
        'status': status,
        'received_at': receivedAt?.toIso8601String(),
        'refunded_at': refundedAt?.toIso8601String(),
        'note': note,
      };
}

/// Per-landlord (optionally per-property) billing rules. VAT is a
/// configuration for invoices/receipts only — the app does not file
/// tax or claim IRD approval.
class BillingConfig {
  final String id, landlordId;
  final String? propertyId;
  final String cycle; // monthly|quarterly|half_yearly|yearly
  final int dueDay; // 1-28 anchor
  final int graceDays;
  final String lateFeeType; // none|flat|percent
  final num lateFeeValue;
  final num? lateFeeCap;
  final bool vatEnabled;
  final num vatRatePercent; // Nepal standard 13 when enabled by owner
  final bool vatInclusive;
  final String? panVatNumber;
  const BillingConfig(
      {required this.id,
      required this.landlordId,
      this.propertyId,
      this.cycle = 'monthly',
      this.dueDay = 1,
      this.graceDays = 5,
      this.lateFeeType = 'none',
      this.lateFeeValue = 0,
      this.lateFeeCap,
      this.vatEnabled = false,
      this.vatRatePercent = 13,
      this.vatInclusive = false,
      this.panVatNumber});
  factory BillingConfig.fromJson(Map<String, dynamic> j) => BillingConfig(
      id: _str(j['id']),
      landlordId: _str(j['landlord_id']),
      propertyId: _strOrNull(j['property_id']),
      cycle: _str(j['cycle'], 'monthly'),
      dueDay: _int(j['due_day'], 1).clamp(1, 28),
      graceDays: _int(j['grace_days'], 5).clamp(0, 90),
      lateFeeType: _str(j['late_fee_type'], 'none'),
      lateFeeValue: _num(j['late_fee_value']),
      lateFeeCap: j['late_fee_cap'] == null ? null : _num(j['late_fee_cap']),
      vatEnabled: _bool(j['vat_enabled']),
      vatRatePercent: _num(j['vat_rate_percent'], 13),
      vatInclusive: _bool(j['vat_inclusive']),
      panVatNumber: _strOrNull(j['pan_vat_number']));
  Map<String, dynamic> toJson() => {
        'id': id,
        'landlord_id': landlordId,
        'property_id': propertyId,
        'cycle': cycle,
        'due_day': dueDay,
        'grace_days': graceDays,
        'late_fee_type': lateFeeType,
        'late_fee_value': lateFeeValue,
        'late_fee_cap': lateFeeCap,
        'vat_enabled': vatEnabled,
        'vat_rate_percent': vatRatePercent,
        'vat_inclusive': vatInclusive,
        'pan_vat_number': panVatNumber,
      };
  BillingConfig copyWith(
          {String? cycle,
          int? dueDay,
          int? graceDays,
          String? lateFeeType,
          num? lateFeeValue,
          num? lateFeeCap,
          bool? vatEnabled,
          num? vatRatePercent,
          bool? vatInclusive,
          String? panVatNumber}) =>
      BillingConfig(
          id: id,
          landlordId: landlordId,
          propertyId: propertyId,
          cycle: cycle ?? this.cycle,
          dueDay: dueDay ?? this.dueDay,
          graceDays: graceDays ?? this.graceDays,
          lateFeeType: lateFeeType ?? this.lateFeeType,
          lateFeeValue: lateFeeValue ?? this.lateFeeValue,
          lateFeeCap: lateFeeCap ?? this.lateFeeCap,
          vatEnabled: vatEnabled ?? this.vatEnabled,
          vatRatePercent: vatRatePercent ?? this.vatRatePercent,
          vatInclusive: vatInclusive ?? this.vatInclusive,
          panVatNumber: panVatNumber ?? this.panVatNumber);
}

class AgreementDoc {
  final String id, landlordId, title, docType; // agreement|id_copy|pan|other
  final String? propertyId, leaseId, tenantId, filePath, note;
  final DateTime? startDate, expiryDate;
  const AgreementDoc(
      {required this.id,
      required this.landlordId,
      required this.title,
      this.docType = 'agreement',
      this.propertyId,
      this.leaseId,
      this.tenantId,
      this.filePath,
      this.note,
      this.startDate,
      this.expiryDate});
  factory AgreementDoc.fromJson(Map<String, dynamic> j) => AgreementDoc(
      id: _str(j['id']),
      landlordId: _str(j['landlord_id']),
      title: _str(j['title'], 'Agreement'),
      docType: _str(j['doc_type'], 'agreement'),
      propertyId: _strOrNull(j['property_id']),
      leaseId: _strOrNull(j['lease_id']),
      tenantId: _strOrNull(j['tenant_id']),
      filePath: _strOrNull(j['file_path']),
      note: _strOrNull(j['note']),
      startDate: _date(j['start_date']),
      expiryDate: _date(j['expiry_date']));
  Map<String, dynamic> toJson() => {
        'id': id,
        'landlord_id': landlordId,
        'property_id': propertyId,
        'lease_id': leaseId,
        'tenant_id': tenantId,
        'title': title,
        'doc_type': docType,
        'file_path': filePath,
        'start_date': startDate?.toIso8601String().split('T').first,
        'expiry_date': expiryDate?.toIso8601String().split('T').first,
        'note': note,
      };
}

class ActivityEntry {
  final String id, action, entity;
  final String? actorId, entityId;
  final DateTime? createdAt;
  const ActivityEntry(
      {required this.id,
      required this.action,
      required this.entity,
      this.actorId,
      this.entityId,
      this.createdAt});
  factory ActivityEntry.fromJson(Map<String, dynamic> j) => ActivityEntry(
      id: _str(j['id']),
      action: _str(j['action']),
      entity: _str(j['entity']),
      actorId: _strOrNull(j['actor_id'] ?? j['performed_by']),
      entityId: _strOrNull(j['entity_id']),
      createdAt: _date(j['created_at']));
}

/// Everything the ecosystem hub loads in one go. [migrationNeeded] is
/// true when the new tables do not exist yet — the UI must say so
/// plainly instead of showing empty data as if it were real.
class EcosystemData {
  final List<Building> buildings;
  final List<RoomUnit> rooms;
  final List<UtilityBill> utilityBills;
  final List<LedgerEntry> ledger;
  final List<DepositRecord> deposits;
  final List<BillingConfig> billingConfigs;
  final List<AgreementDoc> agreements;
  final List<ActivityEntry> activity;
  final bool migrationNeeded;
  const EcosystemData(
      {this.buildings = const [],
      this.rooms = const [],
      this.utilityBills = const [],
      this.ledger = const [],
      this.deposits = const [],
      this.billingConfigs = const [],
      this.agreements = const [],
      this.activity = const [],
      this.migrationNeeded = false});
  BillingConfig? get defaultConfig =>
      billingConfigs.where((c) => c.propertyId == null).firstOrNull ??
      billingConfigs.firstOrNull;
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
