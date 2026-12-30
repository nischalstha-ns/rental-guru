import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../payments/domain/providers/payment_provider.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';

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
  String? _error;
  num? _monthlyRent;

  @override
  void initState() {
    super.initState();
    _loadLease();
  }

  Future<void> _loadLease() async {
    try {
      final lease = await SupabaseService.client
          .from('leases')
          .select('monthly_rent')
          .eq('id', widget.leaseId)
          .single();
      if (!mounted) return;
      setState(() {
        _monthlyRent = lease['monthly_rent'] as num;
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
    final result = await ref.read(paymentRepositoryProvider).makePayment(
        leaseId: widget.leaseId, amount: amount, note: _noteCtrl.text.trim());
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
            Text('Monthly rent: Rs. ${_monthlyRent!.toStringAsFixed(0)}',
                style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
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
