import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth_scope.dart';
import '../../core/errors/failure.dart';
import '../../core/errors/result.dart';
import '../../core/services/supabase_service.dart';
import '../../core/utils/error_mapper.dart';
import 'ecosystem_models.dart';

/// Supabase access for the ecosystem tables (migration
/// 20261230050000_ecosystem.sql). Until the owner applies that SQL,
/// reads return empty data with `migrationNeeded` set — never a crash
/// and never fake rows. Writes validate bounds in Dart mirroring the
/// DB checks, and check affected rows so an RLS-filtered write is
/// never reported as success.
bool _isMissingTable(Object e) {
  final t = e.toString();
  return t.contains('PGRST205') ||
      t.contains('42P01') ||
      t.contains('does not exist') ||
      t.contains('Could not find the table');
}

String? _boundText(String? v, int max, String label) =>
    v != null && v.trim().length > max
        ? '$label must be $max characters or fewer.'
        : null;

String? _boundAmount(num v, String label, {bool allowZero = true}) {
  if (!v.isFinite || v < 0 || (!allowZero && v == 0) || v > 100000000) {
    return '$label must be ${allowZero ? '0' : 'above 0'} to '
        'Rs 10,00,00,000.';
  }
  return null;
}

class EcosystemRepository {
  Future<List<Map<String, dynamic>>> _rows(String table,
      {String orderBy = 'created_at', int limit = 500}) async {
    final data = await SupabaseService.client
        .from(table)
        .select()
        .order(orderBy, ascending: false)
        .limit(limit);
    return (data as List)
        .map((j) => Map<String, dynamic>.from(j as Map))
        .toList();
  }

  Future<Result<EcosystemData, Failure>> load() async {
    if (SupabaseService.currentUser == null) {
      return Result.failure(const Failure.auth('Please sign in.'));
    }
    try {
      final results = await Future.wait([
        _rows('buildings'),
        _rows('room_units'),
        _rows('utility_bills'),
        _rows('ledger_entries', orderBy: 'entry_date'),
        _rows('deposit_records'),
        _rows('billing_configs'),
        _rows('agreement_documents'),
        _rows('activity_logs', limit: 200),
      ]);
      return Result.success(EcosystemData(
        buildings: results[0].map(Building.fromJson).toList(),
        rooms: results[1].map(RoomUnit.fromJson).toList(),
        utilityBills: results[2].map(UtilityBill.fromJson).toList(),
        ledger: results[3].map(LedgerEntry.fromJson).toList(),
        deposits: results[4].map(DepositRecord.fromJson).toList(),
        billingConfigs: results[5].map(BillingConfig.fromJson).toList(),
        agreements: results[6].map(AgreementDoc.fromJson).toList(),
        activity: results[7].map(ActivityEntry.fromJson).toList(),
      ));
    } catch (e, st) {
      if (_isMissingTable(e)) {
        return const Result.success(EcosystemData(migrationNeeded: true));
      }
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> _insert(
      String table, Map<String, dynamic> row) async {
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      return Result.failure(const Failure.auth('Please sign in.'));
    }
    try {
      await SupabaseService.client
          .from(table)
          .insert({...row, 'landlord_id': uid});
      return const Result.success(null);
    } catch (e, st) {
      if (_isMissingTable(e)) {
        return Result.failure(const Failure.validation({
          'setup': 'Database setup pending: apply migration '
              '20261230050000_ecosystem.sql in Supabase first.'
        }));
      }
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> _update(
      String table, String id, Map<String, dynamic> patch) async {
    if (SupabaseService.currentUser == null) {
      return Result.failure(const Failure.auth('Please sign in.'));
    }
    try {
      final updated = await SupabaseService.client
          .from(table)
          .update(patch)
          .eq('id', id)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Nothing was updated. You may not own this record, '
            'or it no longer exists.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      if (_isMissingTable(e)) {
        return Result.failure(const Failure.validation({
          'setup': 'Database setup pending: apply migration '
              '20261230050000_ecosystem.sql in Supabase first.'
        }));
      }
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> addBuilding(
      {required String name, String? city, int floors = 1}) async {
    final err = name.trim().isEmpty
        ? 'Building name is required.'
        : _boundText(name, 255, 'Building name') ??
            _boundText(city, 100, 'City') ??
            (floors < 1 || floors > 200 ? 'Floors must be 1-200.' : null);
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    return _insert('buildings',
        {'name': name.trim(), 'city': city?.trim(), 'floors': floors});
  }

  Future<Result<void, Failure>> addRoom(
      {required String name,
      String? buildingId,
      String? propertyId,
      int floor = 0,
      num monthlyRent = 0,
      String status = 'vacant'}) async {
    final err = name.trim().isEmpty
        ? 'Room name is required.'
        : _boundText(name, 255, 'Room name') ??
            _boundAmount(monthlyRent, 'Rent') ??
            (floor < -5 || floor > 200 ? 'Floor must be -5 to 200.' : null) ??
            (!['vacant', 'occupied', 'maintenance', 'off_market']
                    .contains(status)
                ? 'Unknown room status.'
                : null);
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    return _insert('room_units', {
      'name': name.trim(),
      'building_id': buildingId,
      'property_id': propertyId,
      'floor': floor,
      'monthly_rent': monthlyRent,
      'status': status,
    });
  }

  Future<Result<void, Failure>> setRoomStatus(String id, String status) =>
      _update('room_units', id, {'status': status});

  Future<Result<void, Failure>> addUtilityBill(
      {required String utilityType,
      String? propertyId,
      String? periodLabel,
      num units = 0,
      num ratePerUnit = 0,
      num fixedCharge = 0,
      DateTime? dueDate,
      String? note,
      num? previousReading,
      num? currentReading,
      String? meterPhotoPath}) async {
    final err = (!['electricity', 'water', 'internet', 'gas', 'waste', 'other']
                .contains(utilityType)
            ? 'Unknown utility type.'
            : null) ??
        _boundAmount(units, 'Units') ??
        _boundAmount(ratePerUnit, 'Rate') ??
        _boundAmount(fixedCharge, 'Fixed charge') ??
        _boundText(periodLabel, 50, 'Period') ??
        _boundText(note, 2000, 'Note');
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    final payload = <String, dynamic>{
      'utility_type': utilityType,
      'property_id': propertyId,
      'period_label': periodLabel?.trim(),
      'units': units,
      'rate_per_unit': ratePerUnit,
      'fixed_charge': fixedCharge,
      'status': 'unpaid',
      'due_date': dueDate?.toIso8601String().split('T').first,
      'note': note?.trim(),
      if (previousReading != null) 'previous_reading': previousReading,
      if (currentReading != null) 'current_reading': currentReading,
      if (meterPhotoPath != null) 'meter_photo_path': meterPhotoPath,
    };
    final result = await _insert('utility_bills', payload);
    // Pre-migration database: retry without meter columns so the
    // bill itself is never lost.
    if (result.isFailure &&
        (previousReading != null ||
            currentReading != null ||
            meterPhotoPath != null)) {
      payload.remove('previous_reading');
      payload.remove('current_reading');
      payload.remove('meter_photo_path');
      return _insert('utility_bills', payload);
    }
    return result;
  }

  /// Record a (partial or full) utility payment; status is derived.
  Future<Result<void, Failure>> payUtilityBill(
      UtilityBill bill, num amount) async {
    final err = _boundAmount(amount, 'Payment', allowZero: false);
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    final paid = bill.amountPaid + amount;
    final status = paid >= bill.total ? 'paid' : 'partial';
    return _update('utility_bills', bill.id, {
      'amount_paid': paid,
      'status': status,
      if (status == 'paid') 'paid_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<Result<void, Failure>> addLedgerEntry(
      {required String kind,
      required String category,
      required num amount,
      String? propertyId,
      DateTime? entryDate,
      String? paymentMethod,
      String? note}) async {
    final err = (!['income', 'expense'].contains(kind)
            ? 'Kind must be income or expense.'
            : null) ??
        (category.trim().isEmpty ? 'Category is required.' : null) ??
        _boundText(category, 100, 'Category') ??
        _boundAmount(amount, 'Amount', allowZero: false) ??
        _boundText(note, 2000, 'Note');
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    return _insert('ledger_entries', {
      'kind': kind,
      'category': category.trim().toLowerCase(),
      'amount': amount,
      'property_id': propertyId,
      'entry_date':
          (entryDate ?? DateTime.now()).toIso8601String().split('T').first,
      'payment_method': paymentMethod,
      'note': note?.trim(),
    });
  }

  Future<Result<void, Failure>> addDeposit(
      {required num amountHeld,
      String? propertyId,
      String? leaseId,
      String? note}) async {
    final err = _boundAmount(amountHeld, 'Deposit', allowZero: false) ??
        _boundText(note, 2000, 'Note');
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    return _insert('deposit_records', {
      'amount_held': amountHeld,
      'property_id': propertyId,
      'lease_id': leaseId,
      'status': 'held',
      'received_at': DateTime.now().toUtc().toIso8601String(),
      'note': note?.trim(),
    });
  }

  /// Refund part/all of a deposit after deductions; status derived
  /// from remaining refundable balance.
  Future<Result<void, Failure>> refundDeposit(DepositRecord deposit,
      {required num refundAmount, num extraDeductions = 0}) async {
    final err = _boundAmount(refundAmount, 'Refund') ??
        _boundAmount(extraDeductions, 'Deductions');
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    final deductions = deposit.deductions + extraDeductions;
    final refunded = deposit.amountRefunded + refundAmount;
    if (deductions + refunded > deposit.amountHeld) {
      return Result.failure(Failure.validation({
        'x': 'Refund + deductions cannot exceed the deposit held '
            '(Rs ${deposit.amountHeld}).'
      }));
    }
    final remaining = deposit.amountHeld - deductions - refunded;
    final status = remaining <= 0
        ? (refunded > 0 ? 'refunded' : 'forfeited')
        : (refunded > 0 ? 'partially_refunded' : 'held');
    return _update('deposit_records', deposit.id, {
      'amount_refunded': refunded,
      'deductions': deductions,
      'status': status,
      if (refunded > 0) 'refunded_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<Result<void, Failure>> saveBillingConfig(BillingConfig c) async {
    final err =
        (!['monthly', 'quarterly', 'half_yearly', 'yearly'].contains(c.cycle)
                ? 'Unknown billing cycle.'
                : null) ??
            (c.dueDay < 1 || c.dueDay > 28 ? 'Due day must be 1-28.' : null) ??
            (c.graceDays < 0 || c.graceDays > 90
                ? 'Grace days must be 0-90.'
                : null) ??
            (!['none', 'flat', 'percent'].contains(c.lateFeeType)
                ? 'Unknown late fee type.'
                : null) ??
            _boundAmount(c.lateFeeValue, 'Late fee') ??
            (c.lateFeeType == 'percent' && c.lateFeeValue > 100
                ? 'Late fee percent cannot exceed 100.'
                : null) ??
            (c.vatRatePercent < 0 || c.vatRatePercent > 100
                ? 'VAT rate must be 0-100%.'
                : null) ??
            _boundText(c.panVatNumber, 50, 'PAN/VAT number');
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    final row = c.toJson()..remove('id');
    if (c.id.isEmpty) return _insert('billing_configs', row);
    return _update('billing_configs', c.id, row..remove('landlord_id'));
  }

  Future<Result<void, Failure>> addAgreement(
      {required String title,
      String docType = 'agreement',
      String? propertyId,
      String? leaseId,
      DateTime? startDate,
      DateTime? expiryDate,
      String? note}) async {
    final err = title.trim().isEmpty
        ? 'Title is required.'
        : _boundText(title, 255, 'Title') ??
            _boundText(note, 2000, 'Note') ??
            (startDate != null &&
                    expiryDate != null &&
                    expiryDate.isBefore(startDate)
                ? 'Expiry date cannot be before start date.'
                : null);
    if (err != null) return Result.failure(Failure.validation({'x': err}));
    return _insert('agreement_documents', {
      'title': title.trim(),
      'doc_type': docType,
      'property_id': propertyId,
      'lease_id': leaseId,
      'start_date': startDate?.toIso8601String().split('T').first,
      'expiry_date': expiryDate?.toIso8601String().split('T').first,
      'note': note?.trim(),
    });
  }
}

final ecosystemRepositoryProvider =
    Provider<EcosystemRepository>((ref) => EcosystemRepository());

final ecosystemDataProvider =
    FutureProvider.autoDispose<EcosystemData>((ref) async {
  if (watchAuthUid(ref) == null) return const EcosystemData();
  final result = await ref.read(ecosystemRepositoryProvider).load();
  return result.fold((f) => throw f, (v) => v);
});
