import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/app_toast.dart';

/// Human-friendly unique codes for every user and property.
///
/// The database is the source of truth (`profiles.user_code`,
/// `properties.property_code`, assigned by trigger — see migration
/// 20261231060000). Until that migration is applied, [deriveUserCode] /
/// [derivePropertyCode] produce a stable code from the row id so the UI
/// always has a code to show and copy; the format matches the SQL
/// generator (`RG-T-XXXXXX` tenant, `RG-L-…` landlord, `RG-M-…` manager,
/// `RG-A-…` admin, `RG-P-…` property).
abstract final class UserCode {
  static const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  static String _suffix(String id) {
    // FNV-1a over the id, expanded to 6 unambiguous characters.
    var hash = 0x811c9dc5;
    for (final unit in id.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    final out = StringBuffer();
    var x = hash;
    for (var i = 0; i < 6; i++) {
      x = (x * 1103515245 + 12345) & 0x7fffffff;
      out.write(_alphabet[x % _alphabet.length]);
    }
    return out.toString();
  }

  static String rolePrefix(String? role) => switch (role) {
        'landlord' => 'L',
        'property_manager' => 'M',
        'admin' => 'A',
        _ => 'T',
      };

  /// Code for a user; prefers the stored [stored] value when present.
  static String forUser(String id, {String? role, String? stored}) {
    final s = stored?.trim().toUpperCase() ?? '';
    if (s.isNotEmpty) return s;
    return 'RG-${rolePrefix(role)}-${_suffix(id)}';
  }

  /// Code for a property; prefers the stored [stored] value when present.
  static String forProperty(String id, {String? stored}) {
    final s = stored?.trim().toUpperCase() ?? '';
    if (s.isNotEmpty) return s;
    return 'RG-P-${_suffix(id)}';
  }

  /// Normalise typed input (`rg t abc123`, `RGTABC123`) to `RG-T-ABC123`.
  static String? normalize(String raw) {
    final compact = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final match = RegExp(r'^RG([TLMAP])([A-Z0-9]{6})$').firstMatch(compact);
    if (match == null) return null;
    return 'RG-${match.group(1)}-${match.group(2)}';
  }

  static bool isValid(String raw) => normalize(raw) != null;
}

/// Tappable chip showing a unique code; tap copies it.
class CodeChip extends StatelessWidget {
  const CodeChip(this.code, {super.key, this.label});
  final String code;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '${label ?? 'Code'} $code. Tap to copy.',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: code));
          AppToast.success('$code copied. Share it to connect.',
              title: 'Code copied');
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: cs.primaryContainer.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.qr_code_2, size: 15, color: cs.primary),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label == null ? code : '$label $code',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: cs.onPrimaryContainer),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.copy, size: 13, color: cs.primary),
          ]),
        ),
      ),
    );
  }
}
