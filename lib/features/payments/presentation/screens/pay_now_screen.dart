import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../payments/domain/providers/payment_provider.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../better/better_logic.dart';
import '../../../better/better_repository.dart';
import '../../../better/better_widgets.dart';

/// Pay Rent with static-QR methods. The tenant scans the landlord's
/// own eSewa/FonePay QR, pays in that app, then records the payment
/// here (optional proof screenshot). It stays *pending* until the
/// landlord confirms receipt — no gateway, no auto-confirm.
class PayNowScreen extends ConsumerStatefulWidget {
  final String leaseId;
  const PayNowScreen({super.key, required this.leaseId});
  @override
  ConsumerState<PayNowScreen> createState() => _PayNowScreenState();
}

class _PayNowScreenState extends ConsumerState<PayNowScreen> {
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _loading = false;
  bool _uploadingProof = false;
  String? _error;
  num? _monthlyRent;
  String? _landlordId;
  PayMethod _method = PayMethod.esewa;
  String? _proofPath;

  @override
  void initState() {
    super.initState();
    _loadLease();
  }

  Future<void> _loadLease() async {
    try {
      final lease = await SupabaseService.client
          .from('leases')
          .select('monthly_rent, landlord_id')
          .eq('id', widget.leaseId)
          .single();
      if (!mounted) return;
      setState(() {
        _monthlyRent = lease['monthly_rent'] as num;
        _landlordId = lease['landlord_id']?.toString();
        _amountCtrl.text = _monthlyRent!.toStringAsFixed(0);
      });
    } catch (e) {
      if (mounted) {
        final message = ErrorMapper.isMissingTable(e)
            ? ErrorMapper.databaseSetupMessage
            : 'Could not load this lease. Enter the amount manually.';
        setState(() => _error = message);
        context.toastError(message, title: 'Could not load lease');
      }
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _uploadProof() async {
    final bytes = await pickPhotoBytes(context, title: 'Payment proof');
    if (bytes == null || !mounted) return;
    setState(() => _uploadingProof = true);
    final result = await ref
        .read(betterRepositoryProvider)
        .uploadEvidencePhoto('payment', bytes);
    if (!mounted) return;
    setState(() => _uploadingProof = false);
    result.fold(
      (l) =>
          AppToast.error(ErrorMapper.friendly(l), title: 'Proof upload failed'),
      (path) {
        setState(() => _proofPath = path);
        AppToast.success('Payment proof attached.', title: 'Proof ready');
      },
    );
  }

  Future<void> _submit() async {
    final amount = num.tryParse(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter a valid amount greater than zero.');
      context.toastWarning('Enter a valid amount greater than zero.',
          title: 'Check the amount');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    // Method label rides in the note too, so the landlord sees how
    // it was paid even before the better-features migration lands.
    final note = [
      _method.label,
      if (_noteCtrl.text.trim().isNotEmpty) _noteCtrl.text.trim(),
    ].join(' · ');
    final result = await ref.read(paymentRepositoryProvider).makePayment(
        leaseId: widget.leaseId,
        amount: amount,
        note: note,
        method: _method.code,
        proofPath: _proofPath);
    if (!mounted) return;
    result.fold(
      (l) {
        setState(() {
          _error = ErrorMapper.friendly(l);
          _loading = false;
        });
        context.toastError(ErrorMapper.friendly(l), title: 'Payment failed');
      },
      (_) {
        ref.invalidate(paymentListProvider);
        context.toastSuccess(
            'Payment recorded as pending verification by your landlord.',
            title: 'Payment recorded');
        context.pop();
      },
    );
  }

  Widget _qrCard(PaymentQrSettings? settings) {
    final theme = Theme.of(context);
    if (!_method.needsQr && _method != PayMethod.bank) {
      return const SizedBox.shrink();
    }
    final path = settings?.qrPathFor(_method.code);
    final label = settings?.labelFor(_method.code);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Text('${_method.label} — scan & pay',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (settings?.setupNeeded == true)
            const Text(betterSetupMessage)
          else if (_method.needsQr && path == null)
            Text('Your landlord has not added a ${_method.label} yet. '
                'Ask them to add it in Settings, or pay by cash/bank '
                'and record it here.')
          else if (path != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                ref.read(betterRepositoryProvider).publicImageUrl(path),
                width: 240,
                height: 240,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox(
                    height: 120,
                    child: Center(
                        child: Icon(Icons.broken_image_outlined, size: 48))),
              ),
            ),
          if (label != null && label.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText(label,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 8),
          const Text(
              'Pay in your eSewa/FonePay app first, then record it '
              'below with the transaction reference. Your landlord '
              'confirms receipt before it shows as paid.',
              textAlign: TextAlign.center),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final qrSettings = _landlordId == null
        ? null
        : ref.watch(paymentQrSettingsProvider(_landlordId!));
    return Scaffold(
      appBar: AppBar(title: const Text('Pay Rent')),
      body: SafeArea(
          child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null)
            Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8)),
                child: Text(_error!)),
          if (_monthlyRent != null)
            Text(
                'Monthly rent: Rs. ${_monthlyRent!.toStringAsFixed(0)}'
                ' · due ${adBsLabel(DateTime.now())}',
                style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          const Text('How did you pay?',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final method in PayMethod.values)
              ChoiceChip(
                avatar: Icon(
                    method.needsQr
                        ? Icons.qr_code_2
                        : method == PayMethod.cash
                            ? Icons.money_outlined
                            : Icons.account_balance_outlined,
                    size: 18),
                label: Text(method.label),
                selected: _method == method,
                onSelected: (_) => setState(() => _method = method),
              ),
          ]),
          const SizedBox(height: 16),
          if (qrSettings == null)
            _qrCard(null)
          else
            qrSettings.when(
              data: _qrCard,
              loading: () => const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Center(child: CircularProgressIndicator())),
              error: (e, _) => Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(ErrorMapper.friendly(e))),
            ),
          TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Amount (Rs.)', prefixText: 'Rs. ')),
          const SizedBox(height: 16),
          TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                  labelText: 'Transaction reference / note (optional)')),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _uploadingProof ? null : _uploadProof,
            icon: _uploadingProof
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(_proofPath == null
                    ? Icons.receipt_long_outlined
                    : Icons.check_circle_outline),
            label: Text(_proofPath == null
                ? 'Attach payment proof screenshot (optional)'
                : 'Proof attached — tap to replace'),
          ),
          const SizedBox(height: 12),
          const Text(
              'This records the payment as pending. Your landlord/admin confirms receipt before it shows as paid.'),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _loading ? null : _submit,
            icon: _loading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.payment),
            label: const Text('Confirm Payment'),
          ),
        ]),
      )),
    );
  }
}
