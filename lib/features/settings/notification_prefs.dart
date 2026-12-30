import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notification preferences saved on THIS device only.
///
/// Honest scope: Rent Guru has no push-notification service yet, so these
/// switches control the in-app alert popups on this device (the master
/// switch is checked by the app shell before showing a popup). Alerts
/// themselves are still created and always remain readable in the
/// Notifications screen. Category switches are stored now so they take
/// effect as soon as category-aware delivery exists.
class NotificationPrefs {
  const NotificationPrefs({
    this.master = true,
    this.rentDue = true,
    this.payments = true,
    this.repairs = true,
    this.messages = true,
    this.announcements = true,
  });

  final bool master;
  final bool rentDue;
  final bool payments;
  final bool repairs;
  final bool messages;
  final bool announcements;

  NotificationPrefs copyWith({
    bool? master,
    bool? rentDue,
    bool? payments,
    bool? repairs,
    bool? messages,
    bool? announcements,
  }) =>
      NotificationPrefs(
        master: master ?? this.master,
        rentDue: rentDue ?? this.rentDue,
        payments: payments ?? this.payments,
        repairs: repairs ?? this.repairs,
        messages: messages ?? this.messages,
        announcements: announcements ?? this.announcements,
      );

  Map<String, bool> toJson() => {
        'master': master,
        'rentDue': rentDue,
        'payments': payments,
        'repairs': repairs,
        'messages': messages,
        'announcements': announcements,
      };

  factory NotificationPrefs.fromJson(Map<String, dynamic> json) =>
      NotificationPrefs(
        master: json['master'] as bool? ?? true,
        rentDue: json['rentDue'] as bool? ?? true,
        payments: json['payments'] as bool? ?? true,
        repairs: json['repairs'] as bool? ?? true,
        messages: json['messages'] as bool? ?? true,
        announcements: json['announcements'] as bool? ?? true,
      );
}

class NotificationPrefsNotifier extends StateNotifier<NotificationPrefs> {
  NotificationPrefsNotifier() : super(const NotificationPrefs()) {
    _restore();
  }

  static const _prefix = 'rent_guru_notif_';

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      bool read(String key) => prefs.getBool('$_prefix$key') ?? true;
      state = NotificationPrefs(
        master: read('master'),
        rentDue: read('rentDue'),
        payments: read('payments'),
        repairs: read('repairs'),
        messages: read('messages'),
        announcements: read('announcements'),
      );
    } catch (_) {}
  }

  Future<void> set(NotificationPrefs next) async {
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in next.toJson().entries) {
        await prefs.setBool('$_prefix${entry.key}', entry.value);
      }
    } catch (_) {}
  }
}

final notificationPrefsProvider =
    StateNotifierProvider<NotificationPrefsNotifier, NotificationPrefs>(
        (_) => NotificationPrefsNotifier());
