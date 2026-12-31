import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/services/supabase_service.dart';
import '../../core/utils/error_mapper.dart';
import '../../core/utils/text_file.dart';
import '../../core/widgets/app_toast.dart';
import 'better_logic.dart';
import 'better_repository.dart';

/// Shared widgets for the better-features pass: income/history chart,
/// signature pad, photo picker, static-QR settings, 2FA settings and
/// the agreement generator dialog. Demo screens reuse the chart and
/// signature pad with labelled sample data.

String betterMoney(num v) => 'Rs ${v.toStringAsFixed(0)}';

/// Open an external link (WhatsApp / Maps) on web; elsewhere copy it
/// so the user can paste it into their own app. Honest fallback —
/// the app has no url_launcher dependency.
Future<void> openOrCopyLink(BuildContext context, String url,
    {required String label}) async {
  final opened = await openExternalUrl(url);
  if (opened) return;
  await Clipboard.setData(ClipboardData(text: url));
  AppToast.info('$label link copied. Paste it in your browser/app.',
      title: 'Link copied');
}

// ------------------------------------------------------------- chart
/// Monthly paid totals bar chart (landlord income / tenant history).
class MonthlyTotalsChart extends StatelessWidget {
  const MonthlyTotalsChart(
      {super.key,
      required this.title,
      required this.totals,
      this.sample = false});
  final String title;
  final List<MonthTotal> totals;
  final bool sample;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxTotal = totals.fold<num>(0, (a, t) => t.total > a ? t.total : a);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800)),
          Text(sample
              ? 'Sample data · paid rent per month'
              : 'Paid rent per month · BS month shown below'),
          const SizedBox(height: 16),
          if (maxTotal == 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('No paid rent in the last 6 months yet.'),
            )
          else
            SizedBox(
              height: 190,
              child: BarChart(BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: (maxTotal * 1.2).toDouble(),
                borderData: FlBorderData(show: false),
                gridData: const FlGridData(show: true, drawVerticalLine: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 52,
                      getTitlesWidget: (value, meta) => Text(
                        value >= 1000
                            ? '${(value / 1000).toStringAsFixed(0)}k'
                            : value.toStringAsFixed(0),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 34,
                      getTitlesWidget: (value, meta) {
                        final i = value.toInt();
                        if (i < 0 || i >= totals.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                              '${totals[i].label}\n${totals[i].bsLabel}',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall),
                        );
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final t = totals[group.x];
                      return BarTooltipItem(
                        '${t.label}: ${betterMoney(t.total)}'
                        '\n${t.count} payment${t.count == 1 ? '' : 's'}',
                        TextStyle(
                            color: theme.colorScheme.onInverseSurface,
                            fontWeight: FontWeight.w700),
                      );
                    },
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < totals.length; i++)
                    BarChartGroupData(x: i, barRods: [
                      BarChartRodData(
                        toY: totals[i].total.toDouble(),
                        width: 22,
                        borderRadius: BorderRadius.circular(6),
                        color: theme.colorScheme.primary,
                      ),
                    ]),
                ],
              )),
            ),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------- signature pad
/// Draw-to-sign pad. Strokes are normalised 0..1 points so they can
/// be rendered into the printable agreement as SVG. This is an
/// acknowledgement placeholder, not a certified digital signature.
class SignaturePad extends StatefulWidget {
  const SignaturePad(
      {super.key, required this.label, this.onChanged, this.height = 130});
  final String label;
  final ValueChanged<List<List<(double, double)>>>? onChanged;
  final double height;

  @override
  State<SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends State<SignaturePad> {
  final List<List<(double, double)>> _strokes = [];

  void _addPoint(Offset local, Size size) {
    final point = (
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
    setState(() {
      if (_strokes.isEmpty) _strokes.add([]);
      _strokes.last.add(point);
    });
    widget.onChanged?.call(_strokes);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
            child: Text(widget.label,
                style: const TextStyle(fontWeight: FontWeight.w700))),
        TextButton.icon(
          onPressed: _strokes.isEmpty
              ? null
              : () {
                  setState(_strokes.clear);
                  widget.onChanged?.call(_strokes);
                },
          icon: const Icon(Icons.clear, size: 16),
          label: const Text('Clear'),
        ),
      ]),
      LayoutBuilder(builder: (context, constraints) {
        final size = Size(constraints.maxWidth, widget.height);
        return GestureDetector(
          onPanStart: (d) {
            setState(() => _strokes.add([]));
            _addPoint(d.localPosition, size);
          },
          onPanUpdate: (d) => _addPoint(d.localPosition, size),
          child: Container(
            height: widget.height,
            width: double.infinity,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLowest,
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(12),
            ),
            child: CustomPaint(
              painter: _SignaturePainter(_strokes, theme.colorScheme.onSurface),
              child: _strokes.isEmpty
                  ? Center(
                      child: Text('Draw signature here',
                          style: TextStyle(
                              color: theme.colorScheme.onSurfaceVariant)))
                  : null,
            ),
          ),
        );
      }),
    ]);
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes, this.color);
  final List<List<(double, double)>> strokes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()
        ..moveTo(stroke.first.$1 * size.width, stroke.first.$2 * size.height);
      for (final point in stroke.skip(1)) {
        path.lineTo(point.$1 * size.width, point.$2 * size.height);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_SignaturePainter old) => true;
}

// ------------------------------------------------------- photo picking
/// Pick one photo (camera or gallery) and hand back its bytes.
/// Web-safe: XFile.readAsBytes, never dart:io.
Future<Uint8List?> pickPhotoBytes(BuildContext context,
    {String title = 'Add photo'}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.photo_camera_outlined),
          title: const Text('Take photo'),
          onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: const Text('Choose from gallery'),
          onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
        ),
      ]),
    ),
  );
  if (source == null) return null;
  try {
    final picked = await ImagePicker()
        .pickImage(source: source, maxWidth: 1920, imageQuality: 85);
    if (picked == null) return null;
    return await picked.readAsBytes();
  } catch (e) {
    AppToast.error('Could not open the camera/gallery: $e', title: title);
    return null;
  }
}

// ------------------------------------------------------- QR settings
/// Landlord static-QR settings (Settings screen section, landlord /
/// admin only). Upload eSewa + FonePay QR images and labels; tenants
/// see them on Pay Rent and the landlord confirms receipt manually.
class PaymentQrSettingsSection extends ConsumerStatefulWidget {
  const PaymentQrSettingsSection({super.key});
  @override
  ConsumerState<PaymentQrSettingsSection> createState() =>
      _PaymentQrSettingsSectionState();
}

class _PaymentQrSettingsSectionState
    extends ConsumerState<PaymentQrSettingsSection> {
  final _esewaLabel = TextEditingController();
  final _fonepayLabel = TextEditingController();
  final _bankLabel = TextEditingController();
  String? _esewaPath;
  String? _fonepayPath;
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _esewaLabel.dispose();
    _fonepayLabel.dispose();
    _bankLabel.dispose();
    super.dispose();
  }

  void _seed(PaymentQrSettings? settings) {
    if (_loaded) return;
    _loaded = true;
    _esewaPath = settings?.esewaQrPath;
    _fonepayPath = settings?.fonepayQrPath;
    _esewaLabel.text = settings?.esewaLabel ?? '';
    _fonepayLabel.text = settings?.fonepayLabel ?? '';
    _bankLabel.text = settings?.bankLabel ?? '';
  }

  Future<void> _upload(String method) async {
    final bytes = await pickPhotoBytes(context, title: 'Upload QR');
    if (bytes == null || !mounted) return;
    setState(() => _saving = true);
    final result =
        await ref.read(betterRepositoryProvider).uploadQrImage(method, bytes);
    if (!mounted) return;
    setState(() => _saving = false);
    result.fold(
      (l) => AppToast.error(ErrorMapper.friendly(l), title: 'QR upload failed'),
      (path) {
        setState(() {
          if (method == 'esewa') {
            _esewaPath = path;
          } else {
            _fonepayPath = path;
          }
        });
        AppToast.success(
            'QR image uploaded. Press Save QR settings to publish it '
            'to your tenants.',
            title: 'QR uploaded');
      },
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final result = await ref.read(betterRepositoryProvider).saveQrSettings(
          esewaQrPath: _esewaPath,
          esewaLabel: _esewaLabel.text,
          fonepayQrPath: _fonepayPath,
          fonepayLabel: _fonepayLabel.text,
          bankLabel: _bankLabel.text,
        );
    if (!mounted) return;
    setState(() => _saving = false);
    result.fold(
      (l) => AppToast.error(ErrorMapper.friendly(l),
          title: 'QR settings not saved'),
      (_) {
        final uid = SupabaseService.currentUser?.id;
        if (uid != null) ref.invalidate(paymentQrSettingsProvider(uid));
        AppToast.success(
            'Tenants will see these QR codes on Pay Rent. You still '
            'confirm each payment manually.',
            title: 'QR settings saved');
      },
    );
  }

  Widget _qrRow(String method, String label, String? path,
      TextEditingController controller) {
    final repo = ref.read(betterRepositoryProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            border:
                Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: path == null
              ? const Icon(Icons.qr_code_2, size: 36)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(repo.publicImageUrl(path),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.broken_image_outlined)),
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: controller,
              decoration: InputDecoration(
                  labelText: '$label account label (shown to tenant)',
                  hintText: 'e.g. 98XXXXXXXX · Your Name'),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(
                onPressed: _saving ? null : () => _upload(method),
                icon: const Icon(Icons.upload_outlined, size: 18),
                label: Text(path == null ? 'Upload QR' : 'Replace QR'),
              ),
              if (path != null)
                TextButton(
                  onPressed: () => setState(() {
                    if (method == 'esewa') {
                      _esewaPath = null;
                    } else {
                      _fonepayPath = null;
                    }
                  }),
                  child: const Text('Remove'),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) return const SizedBox.shrink();
    final settings = ref.watch(paymentQrSettingsProvider(uid));
    return settings.when(
      loading: () => const ListTile(
          leading: Icon(Icons.qr_code_2),
          title: Text('Payment QR settings'),
          subtitle: Text('Loading…')),
      error: (e, _) => ListTile(
        leading: const Icon(Icons.qr_code_2),
        title: const Text('Payment QR settings'),
        subtitle: Text(ErrorMapper.friendly(e)),
      ),
      data: (data) {
        _seed(data);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Your own eSewa / FonePay static QR. Tenants scan '
                'it on Pay Rent, pay in their app, and you confirm '
                'receipt — no gateway, no merchant secret.'),
            if (data?.setupNeeded == true) ...[
              const SizedBox(height: 8),
              const Text(betterSetupMessage,
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 14),
            _qrRow('esewa', 'eSewa', _esewaPath, _esewaLabel),
            _qrRow('fonepay', 'FonePay', _fonepayPath, _fonepayLabel),
            TextField(
              controller: _bankLabel,
              decoration: const InputDecoration(
                  labelText: 'Bank transfer label (shown to tenant)',
                  hintText: 'e.g. NIC Asia · A/C name'),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: const Text('Save QR settings'),
            ),
          ]),
        );
      },
    );
  }
}

// ------------------------------------------------------- 2FA settings
/// Two-factor (TOTP) settings via Supabase Auth MFA. Enrol shows the
/// secret to type into an authenticator app and verifies a code
/// before the factor counts as enabled. If MFA is disabled on the
/// Supabase project the error is shown plainly.
class TwoFactorSection extends ConsumerStatefulWidget {
  const TwoFactorSection({super.key});
  @override
  ConsumerState<TwoFactorSection> createState() => _TwoFactorSectionState();
}

class _TwoFactorSectionState extends ConsumerState<TwoFactorSection> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<dynamic> _factors = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final result = await SupabaseService.auth.mfa.listFactors();
      if (!mounted) return;
      setState(() {
        _factors = result.totp;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Two-factor status could not be loaded. '
            'MFA may be disabled on the Supabase project. ($e)';
      });
    }
  }

  Future<void> _enroll() async {
    setState(() => _busy = true);
    try {
      final enrolled = await SupabaseService.auth.mfa.enroll();
      if (!mounted) return;
      final codeController = TextEditingController();
      final verified = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Set up authenticator app'),
          content: SingleChildScrollView(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Add this secret to your authenticator app '
                      '(Google Authenticator, Authy…), then enter the '
                      '6-digit code it shows. Keep the secret private.'),
                  const SizedBox(height: 12),
                  SelectableText(enrolled.totp!.secret,
                      style: const TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => Clipboard.setData(
                        ClipboardData(text: enrolled.totp!.secret)),
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy secret'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: codeController,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration:
                        const InputDecoration(labelText: '6-digit code'),
                  ),
                ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Verify & enable')),
          ],
        ),
      );
      if (verified == true) {
        final challenge =
            await SupabaseService.auth.mfa.challenge(factorId: enrolled.id);
        await SupabaseService.auth.mfa.verify(
          factorId: enrolled.id,
          challengeId: challenge.id,
          code: codeController.text.trim(),
        );
        AppToast.success('Two-factor authentication is on.',
            title: '2FA enabled');
      } else {
        // Remove the unverified factor so enrol can be retried cleanly.
        try {
          await SupabaseService.auth.mfa.unenroll(enrolled.id);
        } catch (_) {}
      }
      codeController.dispose();
    } catch (e) {
      AppToast.error('Two-factor setup failed: $e', title: '2FA not enabled');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _disable(dynamic factor) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Turn off two-factor?'),
        content:
            const Text('Your account will go back to password-only sign-in.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Turn off')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await SupabaseService.auth.mfa.unenroll(factor.id as String);
      AppToast.success('Two-factor authentication is off.',
          title: '2FA disabled');
    } catch (e) {
      AppToast.error('Could not turn off two-factor: $e',
          title: '2FA unchanged');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const ListTile(
          leading: Icon(Icons.phonelink_lock_outlined),
          title: Text('Two-factor authentication (2FA)'),
          subtitle: Text('Checking…'));
    }
    final verified = _factors
        .where((f) => f.status.toString().contains('verified'))
        .toList();
    return Column(children: [
      ListTile(
        leading: const Icon(Icons.phonelink_lock_outlined),
        title: const Text('Two-factor authentication (2FA)'),
        subtitle: Text(_error ??
            (verified.isEmpty
                ? 'Off — add an authenticator app for extra security.'
                : 'On — authenticator app required at sign-in.')),
        trailing: _busy
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2))
            : verified.isEmpty
                ? FilledButton(onPressed: _enroll, child: const Text('Set up'))
                : OutlinedButton(
                    onPressed: () => _disable(verified.first),
                    child: const Text('Turn off')),
      ),
    ]);
  }
}

// ------------------------------------------------------- agreement dialog
/// Generate the printable agreement: preview text, tenant/landlord
/// signature pads, then print / save-PDF / download HTML.
Future<void> showAgreementDialog(
  BuildContext context, {
  required String propertyTitle,
  String? propertyAddress,
  String? landlordName,
  String? tenantName,
  required num monthlyRent,
  required num securityDeposit,
  DateTime? startDate,
  DateTime? endDate,
  String? leaseId,
  bool sample = false,
}) async {
  var tenantSignature = <List<(double, double)>>[];
  var landlordSignature = <List<(double, double)>>[];
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Rental Agreement / भाडा सम्झौता'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$propertyTitle · ${betterMoney(monthlyRent)}/month · '
                    'deposit ${betterMoney(securityDeposit)}'),
                if (startDate != null) Text('Start: ${adBsLabel(startDate)}'),
                if (endDate != null) Text('End: ${adBsLabel(endDate)}'),
                const SizedBox(height: 8),
                const Text('Sign below, then Print / PDF. Signature drawings '
                    'are acknowledgement placeholders, not certified '
                    'digital signatures.'),
                const SizedBox(height: 14),
                SignaturePad(
                    label: 'Tenant signature',
                    onChanged: (s) => tenantSignature = s),
                const SizedBox(height: 14),
                SignaturePad(
                    label: 'Landlord signature',
                    onChanged: (s) => landlordSignature = s),
              ]),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close')),
        TextButton.icon(
          icon: const Icon(Icons.download_outlined, size: 18),
          label: const Text('Download'),
          onPressed: () async {
            final html = agreementHtml(
              propertyTitle: propertyTitle,
              propertyAddress: propertyAddress,
              landlordName: landlordName,
              tenantName: tenantName,
              monthlyRent: monthlyRent,
              securityDeposit: securityDeposit,
              startDate: startDate,
              endDate: endDate,
              leaseId: leaseId,
              tenantSignature: tenantSignature,
              landlordSignature: landlordSignature,
            );
            final ok = await downloadTextFile('rental-agreement.html', html,
                mimeType: 'text/html');
            if (!ok) {
              await Clipboard.setData(ClipboardData(text: html));
              AppToast.info(
                  'Agreement HTML copied. Save as .html and open '
                  'it to print / save PDF.',
                  title: 'Copied HTML');
            } else {
              AppToast.success('Agreement file downloaded.',
                  title: 'Downloaded');
            }
          },
        ),
        FilledButton.icon(
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('Print / PDF'),
          onPressed: () async {
            final html = agreementHtml(
              propertyTitle: propertyTitle,
              propertyAddress: propertyAddress,
              landlordName: landlordName,
              tenantName: tenantName,
              monthlyRent: monthlyRent,
              securityDeposit: securityDeposit,
              startDate: startDate,
              endDate: endDate,
              leaseId: leaseId,
              tenantSignature: tenantSignature,
              landlordSignature: landlordSignature,
            );
            final ok = await printHtmlDocument(html);
            if (!ok) {
              await Clipboard.setData(ClipboardData(text: html));
              AppToast.info(
                  'Agreement HTML copied. Save as .html and open '
                  'it to print / save PDF.',
                  title: 'Copied HTML');
            }
          },
        ),
      ],
    ),
  );
}

/// Generated in-app alerts section (Notifications screen top).
/// Push-ready honest note included; tapping routes in-app.
class GeneratedAlertsSection extends StatelessWidget {
  const GeneratedAlertsSection({super.key, required this.alerts});
  final List<GeneratedAlert> alerts;

  @override
  Widget build(BuildContext context) {
    if (alerts.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Text('Needs attention',
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w800)),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Text('Generated in-app from your rent/repairs. '
            'Push notifications are not live yet — alerts appear '
            'here and as popups while you use the app.'),
      ),
      const SizedBox(height: 8),
      for (final alert in alerts)
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: ListTile(
            leading: Icon(
              alert.severity >= 2
                  ? Icons.warning_amber_outlined
                  : Icons.notifications_active_outlined,
              color: alert.severity >= 2
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
            title: Text(alert.title,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(alert.body),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(alert.route),
          ),
        ),
      const Divider(height: 28),
    ]);
  }
}
