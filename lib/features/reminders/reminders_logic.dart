import '../leases/data/models/lease_model.dart';
import '../payments/data/models/payment_model.dart';
import '../properties/data/models/property_model.dart';

/// Pure rent-reminder logic (no widgets, no network) so it is unit
/// testable. A reminder is an unpaid payment that is overdue, due
/// today, or due within the next [dueSoonDays] days. Lease-expiry
/// reminders cover active leases ending within [expirySoonDays] days.

const int dueSoonDays = 7;
const int expirySoonDays = 30;

enum ReminderBucket { overdue, dueToday, dueSoon }

class RentReminder {
  final PaymentModel payment;
  final LeaseModel? lease;
  final String? propertyTitle;
  final int daysUntilDue; // negative = overdue by that many days
  const RentReminder({
    required this.payment,
    this.lease,
    this.propertyTitle,
    required this.daysUntilDue,
  });

  ReminderBucket get bucket => daysUntilDue < 0
      ? ReminderBucket.overdue
      : daysUntilDue == 0
          ? ReminderBucket.dueToday
          : ReminderBucket.dueSoon;

  String get whenLabel => switch (bucket) {
        ReminderBucket.overdue =>
          'Overdue by ${-daysUntilDue} day${daysUntilDue == -1 ? '' : 's'}',
        ReminderBucket.dueToday => 'Due today',
        ReminderBucket.dueSoon =>
          'Due in $daysUntilDue day${daysUntilDue == 1 ? '' : 's'}',
      };
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

bool isUnpaid(PaymentModel p) =>
    p.paymentStatus.toLowerCase() != 'paid' &&
    p.paymentStatus.toLowerCase() != 'cancelled';

List<RentReminder> buildRentReminders({
  required List<PaymentModel> payments,
  required List<LeaseModel> leases,
  required List<PropertyModel> properties,
  DateTime? now,
}) {
  final today = _day(now ?? DateTime.now());
  final leaseById = {for (final l in leases) l.id: l};
  final titleById = {for (final p in properties) p.id: p.title};
  final reminders = <RentReminder>[];
  for (final payment in payments) {
    if (!isUnpaid(payment)) continue;
    final days = _day(payment.dueDate).difference(today).inDays;
    if (days > dueSoonDays) continue;
    final lease = leaseById[payment.leaseId];
    reminders.add(RentReminder(
      payment: payment,
      lease: lease,
      propertyTitle: lease == null ? null : titleById[lease.propertyId],
      daysUntilDue: days,
    ));
  }
  reminders.sort((a, b) {
    final byDays = a.daysUntilDue.compareTo(b.daysUntilDue);
    return byDays != 0 ? byDays : b.payment.amount.compareTo(a.payment.amount);
  });
  return reminders;
}

class LeaseExpiryReminder {
  final LeaseModel lease;
  final String? propertyTitle;
  final int daysUntilEnd;
  const LeaseExpiryReminder({
    required this.lease,
    this.propertyTitle,
    required this.daysUntilEnd,
  });
}

List<LeaseExpiryReminder> buildLeaseExpiryReminders({
  required List<LeaseModel> leases,
  required List<PropertyModel> properties,
  DateTime? now,
}) {
  final today = _day(now ?? DateTime.now());
  final titleById = {for (final p in properties) p.id: p.title};
  final out = <LeaseExpiryReminder>[];
  for (final lease in leases) {
    if (lease.status.toLowerCase() != 'active' || lease.endDate == null) {
      continue;
    }
    final days = _day(lease.endDate!).difference(today).inDays;
    if (days < 0 || days > expirySoonDays) continue;
    out.add(LeaseExpiryReminder(
      lease: lease,
      propertyTitle: titleById[lease.propertyId],
      daysUntilEnd: days,
    ));
  }
  out.sort((a, b) => a.daysUntilEnd.compareTo(b.daysUntilEnd));
  return out;
}

/// Ready-to-paste reminder message (WhatsApp/SMS/email). The app cannot
/// message a tenant directly — notifications are server-generated and
/// RLS does not let a landlord insert into another user's inbox — so
/// the honest action is copy-and-send from the user's own app.
String reminderMessage(RentReminder r, {String? tenantName}) {
  final p = r.payment;
  final due = p.dueDate.toLocal().toString().split(' ').first;
  final home = (r.propertyTitle == null || r.propertyTitle!.trim().isEmpty)
      ? ''
      : ' for ${r.propertyTitle!.trim()}';
  final name = (tenantName == null || tenantName.trim().isEmpty)
      ? ''
      : ' ${tenantName.trim()}';
  final timing = switch (r.bucket) {
    ReminderBucket.overdue => 'was due on $due and is now overdue',
    ReminderBucket.dueToday => 'is due today ($due)',
    ReminderBucket.dueSoon => 'is due on $due',
  };
  return 'Namaste$name, friendly reminder from Rent Guru: rent of '
      'Rs ${p.amount.toStringAsFixed(0)}$home $timing. '
      'Please pay and share the reference. Dhanyabad!';
}
