import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/errors/failure.dart';
import '../../core/errors/result.dart';
import '../../core/utils/text_file.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/stitch.dart';
import '../leases/domain/providers/lease_provider.dart';
import '../payments/domain/providers/payment_provider.dart';
import '../properties/domain/providers/property_provider.dart';
import 'ecosystem_logic.dart';
import 'ecosystem_models.dart';
import 'ecosystem_repository.dart';
import '../better/better_logic.dart';
import '../better/better_repository.dart';
import '../better/better_widgets.dart';

/// Ecosystem hub ("Manage"): multi-property overview + financial
/// reports, buildings/rooms, utility bills, expense/income ledger,
/// deposits/refunds, billing cycle + late fee + VAT config,
/// agreement expiry/docs, activity audit, export/backup.
/// Until migration 20261230050000 is applied the screen shows an
/// honest setup banner; existing rent/property data still reports.
class EcosystemScreen extends ConsumerWidget {
  const EcosystemScreen({super.key});
  static String money(num v) =>
      'Rs ${NumberFormat.decimalPattern('en_IN').format(v.round())}';

  Future<void> _run(BuildContext context, WidgetRef ref,
      Future<Result<void, Failure>> op, String ok) async {
    final result = await op;
    result.fold(
      (f) => AppToast.error(f.message, title: 'Could not save'),
      (_) {
        AppToast.success(ok, title: 'Saved');
        ref.invalidate(ecosystemDataProvider);
      },
    );
  }

  Future<Map<String, String>?> _form(BuildContext context, String title,
      List<(String, String, bool)> fields) async {
    // fields: (key, label, isNumber)
    final ctrls = {for (final f in fields) f.$1: TextEditingController()};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  controller: ctrls[f.$1],
                  keyboardType: f.$3
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  decoration: InputDecoration(labelText: f.$2),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return null;
    return {for (final e in ctrls.entries) e.key: e.value.text.trim()};
  }

  num _n(String? s) => num.tryParse((s ?? '').replaceAll(',', '')) ?? 0;

  /// Meter reading: previous + current reading calculates units and
  /// total live; optional meter photo is uploaded as proof.
  Future<void> _meterBill(BuildContext context, WidgetRef ref,
      EcosystemRepository repo, String? propertyId) async {
    final ctrls = {
      'type': TextEditingController(text: 'electricity'),
      'period': TextEditingController(),
      'previous': TextEditingController(),
      'current': TextEditingController(),
      'rate': TextEditingController(),
      'fixed': TextEditingController(text: '0'),
    };
    List<int>? photoBytes;
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) {
          final calc = meterCalculation(
            previousReading: _n(ctrls['previous']!.text),
            currentReading: _n(ctrls['current']!.text),
            ratePerUnit: _n(ctrls['rate']!.text),
            fixedCharge: _n(ctrls['fixed']!.text),
          );
          Widget field(String key, String label, {bool number = true}) =>
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  controller: ctrls[key],
                  keyboardType: number
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: label),
                ),
              );
          return AlertDialog(
            title: const Text('Meter reading bill'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                field(
                    'type', 'Type: electricity/water/internet/gas/waste/other',
                    number: false),
                field('period', 'Period (e.g. Poush 2083)', number: false),
                field('previous', 'Previous meter reading'),
                field('current', 'Current meter reading'),
                field('rate', 'Rate per unit (Rs)'),
                field('fixed', 'Fixed charge (Rs)'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    calc.error ??
                        '${calc.units} units × ${money(_n(ctrls['rate']!.text))}'
                            ' + ${money(_n(ctrls['fixed']!.text))}'
                            ' = ${money(calc.total)}',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: calc.error == null
                            ? null
                            : Theme.of(dialogContext).colorScheme.error),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: Icon(photoBytes == null
                      ? Icons.add_a_photo_outlined
                      : Icons.check_circle_outline),
                  label: Text(photoBytes == null
                      ? 'Add meter photo (optional)'
                      : 'Meter photo selected'),
                  onPressed: () async {
                    final bytes = await pickPhotoBytes(dialogContext,
                        title: 'Meter photo');
                    if (bytes != null) {
                      setState(() => photoBytes = bytes);
                    }
                  },
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error!,
                        style: TextStyle(
                            color: Theme.of(dialogContext).colorScheme.error)),
                  ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if (calc.error != null) {
                    setState(() => error = calc.error);
                    return;
                  }
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('Save bill'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !context.mounted) return;
    final calc = meterCalculation(
      previousReading: _n(ctrls['previous']!.text),
      currentReading: _n(ctrls['current']!.text),
      ratePerUnit: _n(ctrls['rate']!.text),
      fixedCharge: _n(ctrls['fixed']!.text),
    );
    if (calc.error != null) {
      AppToast.error(calc.error!, title: 'Check meter reading');
      return;
    }
    String? photoPath;
    if (photoBytes != null) {
      final uploaded = await ref
          .read(betterRepositoryProvider)
          .uploadEvidencePhoto('meter', photoBytes!);
      photoPath = uploaded.fold((l) {
        AppToast.warning(
            'Meter photo could not upload; bill will save without it.',
            title: 'Photo');
        return null;
      }, (path) => path);
    }
    if (!context.mounted) return;
    await _run(
        context,
        ref,
        repo.addUtilityBill(
          utilityType: ctrls['type']!.text.trim().toLowerCase(),
          propertyId: propertyId,
          periodLabel: ctrls['period']!.text.trim().isEmpty
              ? null
              : ctrls['period']!.text.trim(),
          units: calc.units,
          ratePerUnit: _n(ctrls['rate']!.text),
          fixedCharge: _n(ctrls['fixed']!.text),
          dueDate: DateTime.now().add(const Duration(days: 7)),
          previousReading: _n(ctrls['previous']!.text),
          currentReading: _n(ctrls['current']!.text),
          meterPhotoPath: photoPath,
        ),
        'Meter bill added: ${calc.units} units, ${money(calc.total)}.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eco = ref.watch(ecosystemDataProvider);
    final payments = ref.watch(paymentListProvider).valueOrNull ?? const [];
    final leases = ref.watch(myLeasesProvider).valueOrNull ?? const [];
    final properties = ref.watch(myPropertiesProvider).valueOrNull ?? const [];
    final repo = ref.read(ecosystemRepositoryProvider);

    return DefaultTabController(
      length: 9,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Manage'),
          bottom: const TabBar(isScrollable: true, tabs: [
            Tab(text: 'Overview'),
            Tab(text: 'Buildings'),
            Tab(text: 'Utilities'),
            Tab(text: 'Money'),
            Tab(text: 'Deposits'),
            Tab(text: 'Billing'),
            Tab(text: 'Agreements'),
            Tab(text: 'Activity'),
            Tab(text: 'Export'),
          ]),
        ),
        body: eco.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorView.fromError(e,
              onRetry: () => ref.invalidate(ecosystemDataProvider)),
          data: (data) {
            final summary = financialSummary(
                payments: payments,
                ledger: data.ledger,
                utilityBills: data.utilityBills,
                deposits: data.deposits,
                properties: properties,
                rooms: data.rooms);
            final perProperty = perPropertyFinance(
                properties: properties,
                leases: leases,
                payments: payments,
                ledger: data.ledger);
            final config = data.defaultConfig ??
                const BillingConfig(id: '', landlordId: '');
            Widget banner() => data.migrationNeeded
                ? const Card(
                    color: Color(0xFFFFF3CD),
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Database setup pending: apply '
                          'supabase/migrations/20261230050000_ecosystem.sql '
                          'in the Supabase SQL Editor, then refresh. '
                          'Rent and property figures below are real; '
                          'buildings, utilities, ledger, deposits and '
                          'agreements start after that step.'),
                    ),
                  )
                : const SizedBox.shrink();
            Widget list(List<Widget> children) => RefreshIndicator(
                  onRefresh: () async =>
                      ref.refresh(ecosystemDataProvider.future),
                  child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(12),
                      children: [banner(), ...children]),
                );
            Widget empty(String msg) => Padding(
                padding: const EdgeInsets.all(24),
                child: Text(msg, textAlign: TextAlign.center));

            return TabBarView(children: [
              // Overview: multi-property + financial report
              list([
                Wrap(spacing: 10, runSpacing: 10, children: [
                  KpiCard(
                      label: 'Properties',
                      value: '${summary.propertyCount}',
                      icon: Icons.home_work_outlined),
                  KpiCard(
                      label: 'Rooms occupied',
                      value: '${summary.occupiedRooms}/${summary.roomCount}',
                      icon: Icons.meeting_room_outlined,
                      trend: summary.roomOccupancyRate == null
                          ? null
                          : '${(summary.roomOccupancyRate! * 100).round()}%'),
                  KpiCard(
                      label: 'Rent collected',
                      value: money(summary.rentCollected),
                      icon: Icons.payments_outlined),
                  KpiCard(
                      label: 'Other income',
                      value: money(summary.otherIncome),
                      icon: Icons.trending_up),
                  KpiCard(
                      label: 'Expenses',
                      value: money(summary.expenses),
                      icon: Icons.trending_down,
                      positive: false),
                  KpiCard(
                      label: 'Net',
                      value: money(summary.net),
                      icon: Icons.account_balance_wallet_outlined,
                      positive: summary.net >= 0),
                  KpiCard(
                      label: 'Utility outstanding',
                      value: money(summary.utilityOutstanding),
                      icon: Icons.electric_bolt_outlined,
                      positive: summary.utilityOutstanding == 0),
                  KpiCard(
                      label: 'Deposits refundable',
                      value: money(summary.depositsRefundable),
                      icon: Icons.savings_outlined),
                ]),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'Per-property finance',
                  child: perProperty.isEmpty
                      ? const Text('No properties yet.')
                      : Column(children: [
                          for (final p in perProperty)
                            ListTile(
                              dense: true,
                              title: Text(p.title),
                              subtitle: Text(
                                  'In ${money(p.income)} · Out ${money(p.expenses)} · ${p.activeLeases} active lease(s)'),
                              trailing: Text(money(p.net),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                            ),
                        ]),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'Expense by category',
                  child: ledgerByCategory(data.ledger, income: false).isEmpty
                      ? const Text('No expenses recorded yet.')
                      : Column(children: [
                          for (final e
                              in ledgerByCategory(data.ledger, income: false)
                                  .entries)
                            ListTile(
                                dense: true,
                                title: Text(e.key),
                                trailing: Text(money(e.value))),
                        ]),
                ),
              ]),
              // Buildings & rooms
              list([
                FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Add building'),
                    onPressed: () async {
                      final v = await _form(context, 'Add building', [
                        ('name', 'Building name', false),
                        ('city', 'City', false),
                        ('floors', 'Floors', true),
                      ]);
                      if (v == null || !context.mounted) return;
                      await _run(
                          context,
                          ref,
                          repo.addBuilding(
                              name: v['name'] ?? '',
                              city: v['city'],
                              floors: _n(v['floors']).toInt().clamp(1, 200)),
                          'Building added.');
                    }),
                const SizedBox(height: 8),
                FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Add room / unit'),
                    onPressed: () async {
                      final v = await _form(context, 'Add room / unit', [
                        ('name', 'Room name (e.g. 2B)', false),
                        ('floor', 'Floor', true),
                        ('rent', 'Monthly rent (Rs)', true),
                      ]);
                      if (v == null || !context.mounted) return;
                      await _run(
                          context,
                          ref,
                          repo.addRoom(
                              name: v['name'] ?? '',
                              buildingId: data.buildings.firstOrNull?.id,
                              propertyId: properties.firstOrNull?.id,
                              floor: _n(v['floor']).toInt(),
                              monthlyRent: _n(v['rent'])),
                          'Room added.');
                    }),
                if (data.buildings.isEmpty && data.rooms.isEmpty)
                  empty('No buildings or rooms yet.'),
                for (final b in data.buildings)
                  Card(
                      child: ListTile(
                          leading: const Icon(Icons.apartment_outlined),
                          title: Text(b.name),
                          subtitle: Text(
                              '${b.city ?? ''} · ${b.floors} floor(s) · ${data.rooms.where((r) => r.buildingId == b.id).length} room(s)'))),
                for (final r in data.rooms)
                  Card(
                      child: ListTile(
                    leading: const Icon(Icons.meeting_room_outlined),
                    title: Text('${r.name} · floor ${r.floor}'),
                    subtitle: Text(money(r.monthlyRent)),
                    trailing: PopupMenuButton<String>(
                      initialValue: r.status,
                      onSelected: (s) => _run(context, ref,
                          repo.setRoomStatus(r.id, s), 'Room updated.'),
                      itemBuilder: (_) => [
                        for (final s in [
                          'vacant',
                          'occupied',
                          'maintenance',
                          'off_market'
                        ])
                          PopupMenuItem(value: s, child: Text(s)),
                      ],
                      child: StatusPill(r.status),
                    ),
                  )),
              ]),
              // Utilities
              list([
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(
                      icon: const Icon(Icons.speed_outlined),
                      label: const Text('Meter reading bill'),
                      onPressed: () => _meterBill(
                          context, ref, repo, properties.firstOrNull?.id)),
                  OutlinedButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Add utility bill'),
                      onPressed: () async {
                        final v = await _form(context, 'Add utility bill', [
                          (
                            'type',
                            'Type: electricity/water/internet/gas/waste/other',
                            false
                          ),
                          ('period', 'Period (e.g. 2026-12)', false),
                          ('units', 'Units used', true),
                          ('rate', 'Rate per unit (Rs)', true),
                          ('fixed', 'Fixed charge (Rs)', true),
                        ]);
                        if (v == null || !context.mounted) return;
                        await _run(
                            context,
                            ref,
                            repo.addUtilityBill(
                                utilityType:
                                    (v['type'] ?? 'other').toLowerCase(),
                                propertyId: properties.firstOrNull?.id,
                                periodLabel: v['period'],
                                units: _n(v['units']),
                                ratePerUnit: _n(v['rate']),
                                fixedCharge: _n(v['fixed']),
                                dueDate: DateTime.now()
                                    .add(const Duration(days: 7))),
                            'Utility bill added.');
                      }),
                ]),
                if (data.utilityBills.isEmpty) empty('No utility bills yet.'),
                for (final b in data.utilityBills)
                  Card(
                      child: ListTile(
                    leading: const Icon(Icons.electric_bolt_outlined),
                    title: Text(
                        '${b.utilityType} ${b.periodLabel ?? ''} · ${money(b.total)}'),
                    subtitle: Text(
                        '${b.previousReading != null && b.currentReading != null ? 'Meter ${b.previousReading} → ${b.currentReading} = ' : ''}'
                        '${b.units} × ${money(b.ratePerUnit)} + ${money(b.fixedCharge)} · paid ${money(b.amountPaid)} · balance ${money(b.balance)}${b.isOverdue ? ' · OVERDUE' : ''}'
                        '${b.meterPhotoPath != null ? ' · meter photo saved' : ''}'),
                    onTap: b.meterPhotoPath == null
                        ? null
                        : () => openOrCopyLink(
                            context,
                            ref
                                .read(betterRepositoryProvider)
                                .publicImageUrl(b.meterPhotoPath!),
                            label: 'Meter photo'),
                    trailing: b.balance > 0
                        ? TextButton(
                            child: const Text('Pay'),
                            onPressed: () async {
                              final v = await _form(context, 'Pay utility bill',
                                  [('amount', 'Amount (Rs)', true)]);
                              if (v == null || !context.mounted) return;
                              await _run(
                                  context,
                                  ref,
                                  repo.payUtilityBill(b, _n(v['amount'])),
                                  'Utility payment recorded.');
                            })
                        : StatusPill(b.status),
                  )),
              ]),
              // Money ledger
              list([
                Row(children: [
                  Expanded(
                      child: FilledButton.icon(
                          icon: const Icon(Icons.add),
                          label: const Text('Add income'),
                          onPressed: () => _addLedger(context, ref, repo,
                              'income', properties.firstOrNull?.id))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: FilledButton.icon(
                          icon: const Icon(Icons.remove),
                          label: const Text('Add expense'),
                          onPressed: () => _addLedger(context, ref, repo,
                              'expense', properties.firstOrNull?.id))),
                ]),
                if (data.ledger.isEmpty)
                  empty('No income/expense entries yet.'),
                for (final e in data.ledger)
                  Card(
                      child: ListTile(
                    leading: Icon(
                        e.isIncome ? Icons.trending_up : Icons.trending_down),
                    title: Text('${e.category} · ${money(e.amount)}'),
                    subtitle: Text(
                        '${e.kind} · ${e.entryDate.toIso8601String().split('T').first}${e.note == null ? '' : ' · ${e.note}'}'),
                  )),
              ]),
              // Deposits
              list([
                FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Record deposit held'),
                    onPressed: () async {
                      final v = await _form(context, 'Record deposit', [
                        ('amount', 'Amount held (Rs)', true),
                        ('note', 'Note', false),
                      ]);
                      if (v == null || !context.mounted) return;
                      await _run(
                          context,
                          ref,
                          repo.addDeposit(
                              amountHeld: _n(v['amount']),
                              propertyId: properties.firstOrNull?.id,
                              leaseId: leases.firstOrNull?.id,
                              note: v['note']),
                          'Deposit recorded.');
                    }),
                if (data.deposits.isEmpty) empty('No deposits recorded yet.'),
                for (final d in data.deposits)
                  Card(
                      child: ListTile(
                    leading: const Icon(Icons.savings_outlined),
                    title: Text(
                        'Held ${money(d.amountHeld)} · refundable ${money(d.refundable)}'),
                    subtitle: Text(
                        '${d.status} · deductions ${money(d.deductions)} · refunded ${money(d.amountRefunded)}${d.note == null ? '' : ' · ${d.note}'}'),
                    trailing: d.refundable > 0
                        ? TextButton(
                            child: const Text('Refund'),
                            onPressed: () async {
                              final v = await _form(context, 'Refund deposit', [
                                ('amount', 'Refund amount (Rs)', true),
                                ('deduct', 'Extra deductions (Rs)', true),
                              ]);
                              if (v == null || !context.mounted) return;
                              await _run(
                                  context,
                                  ref,
                                  repo.refundDeposit(d,
                                      refundAmount: _n(v['amount']),
                                      extraDeductions: _n(v['deduct'])),
                                  'Deposit refund recorded.');
                            })
                        : StatusPill(d.status),
                  )),
              ]),
              // Billing / late fee / VAT
              _BillingTab(
                  config: config,
                  onSave: (c) => _run(context, ref, repo.saveBillingConfig(c),
                      'Billing settings saved.')),
              // Agreements
              list([
                FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Add agreement / document'),
                    onPressed: () async {
                      final v = await _form(context, 'Add agreement', [
                        ('title', 'Title', false),
                        ('months', 'Valid for (months from today)', true),
                        ('note', 'Note', false),
                      ]);
                      if (v == null || !context.mounted) return;
                      final months = _n(v['months']).toInt();
                      await _run(
                          context,
                          ref,
                          repo.addAgreement(
                              title: v['title'] ?? '',
                              propertyId: properties.firstOrNull?.id,
                              leaseId: leases.firstOrNull?.id,
                              startDate: DateTime.now(),
                              expiryDate: months > 0
                                  ? DateTime(
                                      DateTime.now().year,
                                      DateTime.now().month + months,
                                      DateTime.now().day)
                                  : null,
                              note: v['note']),
                          'Agreement saved.');
                    }),
                if (data.agreements.isEmpty &&
                    leases.where((l) => l.endDate != null).isEmpty)
                  empty('No agreements or lease end dates yet.'),
                for (final a in agreementsByExpiry(data.agreements))
                  Card(
                      child: ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(a.title),
                    subtitle: Text(a.expiryDate == null
                        ? 'No expiry date'
                        : 'Expires ${a.expiryDate!.toIso8601String().split('T').first}'),
                    trailing: StatusPill(switch (expiryBucket(a.expiryDate)) {
                      ExpiryBucket.expired => 'expired',
                      ExpiryBucket.within30 => 'due soon',
                      ExpiryBucket.within90 => 'within 90 days',
                      ExpiryBucket.later => 'active',
                      ExpiryBucket.noDate => 'no date',
                    }),
                  )),
                for (final l in leases.where((l) => l.endDate != null))
                  Card(
                      child: ListTile(
                    leading: const Icon(Icons.event_outlined),
                    title: const Text('Lease end'),
                    subtitle: Text(
                        'Ends ${l.endDate!.toIso8601String().split('T').first} · ${money(l.monthlyRent)}/month'),
                    trailing: StatusPill(switch (expiryBucket(l.endDate)) {
                      ExpiryBucket.expired => 'expired',
                      ExpiryBucket.within30 => 'due soon',
                      ExpiryBucket.within90 => 'within 90 days',
                      ExpiryBucket.later => 'active',
                      ExpiryBucket.noDate => 'no date',
                    }),
                  )),
              ]),
              // Activity / audit UI
              _ActivityTab(
                  items: data.activity, migrationNeeded: data.migrationNeeded),
              // Export / backup
              list([
                SectionCard(
                    title: 'Export & backup',
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Downloads on web; copies to clipboard '
                              'elsewhere. Backup is your own copy — '
                              'restore is preview-only, nothing is '
                              'written silently.'),
                          const SizedBox(height: 10),
                          FilledButton(
                              onPressed: () => _export(
                                  context,
                                  'rent-guru-backup.json',
                                  ecosystemBackupJson(data),
                                  'application/json'),
                              child: const Text('Download full backup (JSON)')),
                          OutlinedButton(
                              onPressed: () => _export(context, 'ledger.csv',
                                  ledgerCsv(data.ledger), 'text/csv'),
                              child: const Text('Ledger CSV')),
                          OutlinedButton(
                              onPressed: () => _export(
                                  context,
                                  'utility-bills.csv',
                                  utilityCsv(data.utilityBills),
                                  'text/csv'),
                              child: const Text('Utility bills CSV')),
                          OutlinedButton(
                              onPressed: () => _export(context, 'deposits.csv',
                                  depositsCsv(data.deposits), 'text/csv'),
                              child: const Text('Deposits CSV')),
                          OutlinedButton(
                              onPressed: () async {
                                final v = await _form(
                                    context,
                                    'Check a backup file',
                                    [('json', 'Paste backup JSON', false)]);
                                if (v == null) return;
                                final preview = previewBackup(v['json'] ?? '');
                                if (preview.isValid) {
                                  AppToast.success(
                                      'Valid backup: ${preview.total} record(s) '
                                      '${preview.counts}. Restore writes '
                                      'need the database migration and are '
                                      'not done automatically.',
                                      title: 'Backup checked');
                                } else {
                                  AppToast.error(preview.error!,
                                      title: 'Backup check');
                                }
                              },
                              child: const Text('Check / preview a backup')),
                        ])),
              ]),
            ]);
          },
        ),
      ),
    );
  }

  Future<void> _addLedger(BuildContext context, WidgetRef ref,
      EcosystemRepository repo, String kind, String? propertyId) async {
    final v = await _form(context, 'Add $kind', [
      ('category', 'Category (e.g. repair, rent, tax)', false),
      ('amount', 'Amount (Rs)', true),
      ('note', 'Note', false),
    ]);
    if (v == null || !context.mounted) return;
    await _run(
        context,
        ref,
        repo.addLedgerEntry(
            kind: kind,
            category: v['category'] ?? '',
            amount: _n(v['amount']),
            propertyId: propertyId,
            note: v['note']),
        '$kind recorded.');
  }

  Future<void> _export(BuildContext context, String filename, String content,
      String mime) async {
    final downloaded =
        await downloadTextFile(filename, content, mimeType: mime);
    if (!downloaded) {
      await Clipboard.setData(ClipboardData(text: content));
    }
    AppToast.success(downloaded ? '$filename downloaded.' : '$filename copied.',
        title: 'Export ready');
  }
}

extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

class _BillingTab extends StatefulWidget {
  final BillingConfig config;
  final Future<void> Function(BillingConfig) onSave;
  const _BillingTab({required this.config, required this.onSave});
  @override
  State<_BillingTab> createState() => _BillingTabState();
}

class _BillingTabState extends State<_BillingTab> {
  late String _cycle, _lateType;
  late bool _vat, _vatInclusive;
  late final TextEditingController _dueDay,
      _grace,
      _lateValue,
      _lateCap,
      _vatRate,
      _pan,
      _sampleRent;

  @override
  void initState() {
    super.initState();
    final c = widget.config;
    _cycle = c.cycle;
    _lateType = c.lateFeeType;
    _vat = c.vatEnabled;
    _vatInclusive = c.vatInclusive;
    _dueDay = TextEditingController(text: '${c.dueDay}');
    _grace = TextEditingController(text: '${c.graceDays}');
    _lateValue = TextEditingController(text: '${c.lateFeeValue}');
    _lateCap = TextEditingController(text: '${c.lateFeeCap ?? ''}');
    _vatRate = TextEditingController(text: '${c.vatRatePercent}');
    _pan = TextEditingController(text: c.panVatNumber ?? '');
    _sampleRent = TextEditingController(text: '20000');
  }

  BillingConfig _current() => widget.config.copyWith(
        cycle: _cycle,
        dueDay: (int.tryParse(_dueDay.text) ?? 1).clamp(1, 28),
        graceDays: (int.tryParse(_grace.text) ?? 5).clamp(0, 90),
        lateFeeType: _lateType,
        lateFeeValue: num.tryParse(_lateValue.text) ?? 0,
        lateFeeCap: num.tryParse(_lateCap.text),
        vatEnabled: _vat,
        vatRatePercent: num.tryParse(_vatRate.text) ?? 13,
        vatInclusive: _vatInclusive,
        panVatNumber: _pan.text.trim().isEmpty ? null : _pan.text.trim(),
      );

  @override
  Widget build(BuildContext context) {
    final c = _current();
    final rent = num.tryParse(_sampleRent.text) ?? 0;
    final split = vatSplit(cycleAmount(rent, c), c);
    final dues = upcomingDueDates(c, count: 4);
    return ListView(padding: const EdgeInsets.all(12), children: [
      SectionCard(
          title: 'Billing cycle, late fee & VAT',
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('VAT here is only a calculation setting for your '
                'invoices/receipts. It does not file tax and is not '
                'IRD approval. Turn it on only if you are '
                'VAT-registered.'),
            DropdownButtonFormField<String>(
              initialValue: _cycle,
              decoration: const InputDecoration(labelText: 'Cycle'),
              items: const [
                DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                DropdownMenuItem(value: 'quarterly', child: Text('Quarterly')),
                DropdownMenuItem(
                    value: 'half_yearly', child: Text('Half-yearly')),
                DropdownMenuItem(value: 'yearly', child: Text('Yearly')),
              ],
              onChanged: (v) => setState(() => _cycle = v ?? 'monthly'),
            ),
            TextField(
                controller: _dueDay,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Due day (1-28)'),
                onChanged: (_) => setState(() {})),
            TextField(
                controller: _grace,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Grace days'),
                onChanged: (_) => setState(() {})),
            DropdownButtonFormField<String>(
              initialValue: _lateType,
              decoration: const InputDecoration(labelText: 'Late fee'),
              items: const [
                DropdownMenuItem(value: 'none', child: Text('No late fee')),
                DropdownMenuItem(
                    value: 'flat', child: Text('Flat amount (Rs)')),
                DropdownMenuItem(
                    value: 'percent', child: Text('Percent of due')),
              ],
              onChanged: (v) => setState(() => _lateType = v ?? 'none'),
            ),
            TextField(
                controller: _lateValue,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Late fee value (Rs or %)'),
                onChanged: (_) => setState(() {})),
            TextField(
                controller: _lateCap,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Late fee cap (Rs, optional)'),
                onChanged: (_) => setState(() {})),
            SwitchListTile(
                title: const Text('Charge VAT'),
                value: _vat,
                onChanged: (v) => setState(() => _vat = v)),
            if (_vat) ...[
              TextField(
                  controller: _vatRate,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'VAT rate %'),
                  onChanged: (_) => setState(() {})),
              SwitchListTile(
                  title: const Text('Rent already includes VAT'),
                  value: _vatInclusive,
                  onChanged: (v) => setState(() => _vatInclusive = v)),
              TextField(
                  controller: _pan,
                  decoration:
                      const InputDecoration(labelText: 'PAN / VAT number')),
            ],
            const SizedBox(height: 8),
            TextField(
                controller: _sampleRent,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Preview monthly rent (Rs)'),
                onChanged: (_) => setState(() {})),
            const SizedBox(height: 8),
            Text('Per cycle: ${EcosystemScreen.money(split.gross)} '
                '(net ${EcosystemScreen.money(split.net)} + VAT '
                '${EcosystemScreen.money(split.vat)})'),
            Text(
                'Next due dates: ${dues.map((d) => d.toIso8601String().split('T').first).join(', ')}'),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: () => widget.onSave(_current()),
                child: const Text('Save billing settings')),
          ])),
    ]);
  }
}

class _ActivityTab extends StatefulWidget {
  final List<ActivityEntry> items;
  final bool migrationNeeded;
  const _ActivityTab({required this.items, required this.migrationNeeded});
  @override
  State<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<_ActivityTab> {
  String _q = '';
  String? _entity;
  @override
  Widget build(BuildContext context) {
    final entities = widget.items.map((a) => a.entity).toSet().toList()..sort();
    final shown = filterActivity(widget.items, query: _q, entity: _entity);
    return ListView(padding: const EdgeInsets.all(12), children: [
      const Text('Your activity on buildings, rooms, utilities, money, '
          'deposits, billing and agreements. Entries are written by '
          'the database, not the app, so they cannot be faked here. '
          'Admins see everyone in Admin > Audit Logs.'),
      const SizedBox(height: 8),
      TextField(
        decoration: const InputDecoration(
            labelText: 'Search activity', prefixIcon: Icon(Icons.search)),
        onChanged: (v) => setState(() => _q = v),
      ),
      Wrap(spacing: 6, children: [
        ChoiceChip(
            label: const Text('All'),
            selected: _entity == null,
            onSelected: (_) => setState(() => _entity = null)),
        for (final e in entities)
          ChoiceChip(
              label: Text(e),
              selected: _entity == e,
              onSelected: (_) => setState(() => _entity = e)),
      ]),
      const SizedBox(height: 8),
      if (widget.migrationNeeded)
        const Text('Apply the ecosystem migration to start the activity log.')
      else if (shown.isEmpty)
        const Text('No activity yet.'),
      for (final a in shown)
        Card(
            child: ListTile(
          leading: const Icon(Icons.fact_check_outlined),
          title: Text('${a.action} · ${a.entity}'),
          subtitle: Text(
              '${a.createdAt?.toIso8601String() ?? ''}\n${a.entityId ?? ''}'),
          isThreeLine: true,
        )),
    ]);
  }
}
