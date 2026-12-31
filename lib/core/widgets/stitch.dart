import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router/route_names.dart';
import '../../app/theme/app_theme.dart';
import '../../app/theme/theme_mode_provider.dart';
import '../i18n/app_language.dart';
import '../offline/offline_cache.dart';
import '../realtime/realtime_sync.dart';
import '../services/supabase_service.dart';
import '../utils/error_mapper.dart';
import '../../features/settings/notification_prefs.dart';
import 'app_toast.dart';
import '../../features/auth/domain/providers/auth_provider.dart';
import '../../features/leases/domain/providers/lease_provider.dart';
import '../../features/maintenance/domain/providers/maintenance_provider.dart';
import '../../features/admin/domain/admin_repository.dart';
import '../../features/applications/domain/providers/application_provider.dart';
import '../../features/applications/presentation/screens/manage_tenants_screen.dart';
import '../../features/messages/messages_screen.dart';
import '../../features/notifications_screen.dart';
import '../../features/payments/domain/providers/payment_provider.dart';
import '../../features/properties/domain/providers/property_provider.dart';
import '../../features/ecosystem/ecosystem_repository.dart';

/// Shared Stitch-style building blocks + app shell (sidebar/header).

class StatusPill extends StatelessWidget {
  const StatusPill(this.label, {super.key, this.color});
  final String label;
  final Color? color;

  static Color _for(String s) {
    final v = s.toLowerCase();
    if (v.contains('paid') ||
        v.contains('active') ||
        v.contains('approved') ||
        v.contains('verified') ||
        v.contains('completed') ||
        v.contains('available')) {
      return AppColors.green;
    }
    if (v.contains('pending') ||
        v.contains('review') ||
        v.contains('due') ||
        v.contains('progress')) {
      return AppColors.amber;
    }
    if (v.contains('reject') ||
        v.contains('overdue') ||
        v.contains('suspend') ||
        v.contains('cancel') ||
        v.contains('fail')) {
      return AppColors.red;
    }
    return AppColors.navy;
  }

  @override
  Widget build(BuildContext context) {
    final base = color ?? _for(label);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = dark ? Color.lerp(base, Colors.white, 0.45)! : base;
    return Semantics(
      label: 'Status: $label',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
              color: c.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999)),
          child: Text(label,
              style: TextStyle(
                  color: c, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }
}

class KpiCard extends StatelessWidget {
  const KpiCard(
      {super.key,
      required this.label,
      required this.value,
      required this.icon,
      this.trend,
      this.positive = true,
      this.onTap});
  final String label;
  final String value;
  final IconData icon;
  final String? trend;
  final bool positive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Semantics(
      button: onTap != null,
      label: '$label: $value${trend == null ? '' : ', $trend'}',
      child: ExcludeSemantics(
        child: Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                            color: t.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10)),
                        child: Icon(icon,
                            color: t.colorScheme.onPrimaryContainer, size: 20),
                      ),
                      const SizedBox(width: 8),
                      if (trend != null)
                        Flexible(
                            child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                              color: (positive
                                      ? t.colorScheme.secondary
                                      : t.colorScheme.error)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(
                                positive
                                    ? Icons.trending_up
                                    : Icons.trending_down,
                                size: 13,
                                color: positive
                                    ? t.colorScheme.secondary
                                    : t.colorScheme.error),
                            const SizedBox(width: 3),
                            Flexible(
                                child: Text(trend!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: positive
                                            ? t.colorScheme.secondary
                                            : t.colorScheme.error))),
                          ]),
                        )),
                    ]),
                    const SizedBox(height: 10),
                    Text(value,
                        style: t.textTheme.headlineSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodySmall
                            ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard(
      {super.key, required this.title, required this.child, this.action});
  final String title;
  final Widget child;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                Expanded(
                    child: Semantics(
                  header: true,
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleMedium),
                )),
                if (action != null) Flexible(child: action!),
              ]),
              const SizedBox(height: 14),
              child,
            ]),
      ),
    );
  }
}

class NavItem {
  const NavItem(this.label, this.icon, this.route, {this.matchPrefix});
  final String label;
  final IconData icon;
  final String route;
  final String? matchPrefix;
}

// Simple words first: Home, Homes, Rent, Repairs. Everything else is
// one tap away in the sidebar / More sheet.
const shellNav = <NavItem>[
  NavItem('Home', Icons.home_outlined, RouteName.dashboard),
  NavItem('Homes', Icons.home_work_outlined, RouteName.propertyListing,
      matchPrefix: '/properties'),
  NavItem('Rent', Icons.payments_outlined, RouteName.paymentHistory),
  NavItem('Reminders', Icons.alarm_outlined, RouteName.reminders),
  NavItem('Repairs', Icons.build_outlined, RouteName.maintenanceList),
  NavItem('Requests', Icons.assignment_outlined, RouteName.myApplications),
  NavItem('Alerts', Icons.notifications_outlined, RouteName.notifications),
  NavItem('Messages', Icons.chat_bubble_outline, RouteName.messages),
  NavItem('Reports', Icons.bar_chart_outlined, RouteName.reports),
  NavItem('Manage', Icons.apartment_outlined, RouteName.ecosystem),
  NavItem('Profile', Icons.person_outline, RouteName.profile),
  NavItem('Settings', Icons.settings_outlined, RouteName.settings),
];

const adminNav = <NavItem>[
  NavItem('Overview', Icons.dashboard_outlined, RouteName.adminDashboard),
  NavItem('Users', Icons.people_outline, RouteName.userManagement),
  NavItem('Verifications', Icons.verified_user_outlined,
      RouteName.verificationQueue),
  NavItem('Property Approvals', Icons.home_outlined,
      RouteName.propertyApprovalQueue),
  NavItem('Audit Logs', Icons.fact_check_outlined, RouteName.auditLogViewer),
  NavItem('Suspended', Icons.block_outlined, RouteName.suspendedAccounts),
  NavItem(
      'Notifications', Icons.notifications_outlined, RouteName.notifications),
  NavItem('Settings', Icons.settings_outlined, RouteName.settings),
];

/// Landlord (property owner) navigation — owner tools, not tenant pages.
const landlordNav = <NavItem>[
  NavItem('Owner Home', Icons.dashboard_outlined, RouteName.landlordDashboard,
      matchPrefix: '/landlord/dashboard'),
  NavItem('My Properties', Icons.home_work_outlined, RouteName.myProperties,
      matchPrefix: '/landlord/properties'),
  NavItem('Tenants', Icons.people_outline, RouteName.tenantList,
      matchPrefix: '/landlord/tenants'),
  NavItem('Rent & Pricing', Icons.payments_outlined, RouteName.paymentTracking,
      matchPrefix: '/landlord/payments'),
  NavItem(
      'Applications', Icons.assignment_outlined, RouteName.landlordApplications,
      matchPrefix: '/landlord/applications'),
  NavItem('Leases', Icons.description_outlined, RouteName.leaseManagement,
      matchPrefix: '/landlord/leases'),
  NavItem('Repairs', Icons.build_outlined, RouteName.maintenanceManagement,
      matchPrefix: '/landlord/maintenance'),
  NavItem('Manage', Icons.apartment_outlined, RouteName.ecosystem),
  NavItem('Reports', Icons.bar_chart_outlined, RouteName.reports),
  NavItem('Alerts', Icons.notifications_outlined, RouteName.notifications),
  NavItem('Messages', Icons.chat_bubble_outline, RouteName.messages),
  NavItem('Profile', Icons.person_outline, RouteName.profile),
  NavItem('Settings', Icons.settings_outlined, RouteName.settings),
];

/// Property-manager navigation — assigned properties only, no pricing.
const managerNav = <NavItem>[
  NavItem('Manager Home', Icons.dashboard_outlined, RouteName.managerDashboard,
      matchPrefix: '/manager/dashboard'),
  NavItem(
      'Assigned Homes', Icons.home_work_outlined, RouteName.assignedProperties,
      matchPrefix: '/manager/properties'),
  NavItem('Tenants', Icons.people_outline, RouteName.managerTenantManagement,
      matchPrefix: '/manager/tenants'),
  NavItem('Applications', Icons.assignment_outlined,
      RouteName.managerApplicationManagement,
      matchPrefix: '/manager/applications'),
  NavItem(
      'Leases', Icons.description_outlined, RouteName.managerLeaseManagement,
      matchPrefix: '/manager/leases'),
  NavItem('Payments', Icons.payments_outlined, RouteName.managerPaymentTracking,
      matchPrefix: '/manager/payments'),
  NavItem(
      'Repairs', Icons.build_outlined, RouteName.managerMaintenanceManagement),
  NavItem('Alerts', Icons.notifications_outlined, RouteName.notifications),
  NavItem('Messages', Icons.chat_bubble_outline, RouteName.messages),
  NavItem('Profile', Icons.person_outline, RouteName.profile),
  NavItem('Settings', Icons.settings_outlined, RouteName.settings),
];

/// Navigation for [role]; demo routes map to their demo role so the demo
/// landlord never sees the tenant shell.
List<NavItem> navForRole(String? role, String location) {
  if (location == RouteName.demoLandlord) return landlordNav;
  if (location == RouteName.demoAdmin || location.startsWith('/admin')) {
    return adminNav;
  }
  if (location == RouteName.demoTenant) return shellNav;
  return switch (role) {
    'landlord' => landlordNav,
    'property_manager' => managerNav,
    'admin' => adminNav,
    _ => shellNav,
  };
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.compact = false, this.onDark = false});
  final bool compact;
  final bool onDark;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Rent Guru',
      child: ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: onDark ? Colors.white : AppColors.navy,
                borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.home_rounded,
                color: onDark ? AppColors.navy : Colors.white, size: 20),
          ),
          if (!compact) ...[
            const SizedBox(width: 10),
            Flexible(
                child: Text('RENTGURU',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: onDark
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface))),
          ],
        ]),
      ),
    );
  }
}

/// White left sidebar + top header on wide screens, icon rail on medium
/// screens, bottom nav on mobile. Wraps authenticated sections via router.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _searchCtrl = TextEditingController();
  late final RealtimeSync _realtime = RealtimeSync(
    ref,
    onNotificationInsert: (title, body) {
      // Settings > Notification preferences (this device): when the
      // master switch is off, alerts still land in Notifications
      // but no popup interrupts the user.
      if (!ref.read(notificationPrefsProvider).master) return;
      AppToast.info(body, title: title);
    },
  );
  String? _profileErrorShown;
  String? _dueAlertsUid;
  ProviderSubscription<AsyncValue<AuthState>>? _authSub;

  @override
  void initState() {
    super.initState();
    // New notification arrival -> popup, wherever the user is in the app.
    _authSub = ref.listenManual(authStateProvider, (_, next) {
      _realtime.syncForUser(
        next.valueOrNull?.user?.id,
        onChannelError: () => AppToast.warning(
          'Live updates are reconnecting. New updates may be delayed.',
          title: 'Connection update',
        ),
      );
      _generateDueAlerts(next.valueOrNull?.user?.id);
      final profileError = next.valueOrNull?.profileError;
      if (profileError != null &&
          profileError.isNotEmpty &&
          profileError != _profileErrorShown) {
        _profileErrorShown = profileError;
        AppToast.warning(profileError, title: 'Account update');
      }
    }, fireImmediately: true);
  }

  /// Rent-due / overdue / lease-expiry alerts are generated server-side
  /// (deduped), once per signed-in user per app session. New rows then
  /// arrive through the realtime channel below as popups.
  Future<void> _generateDueAlerts(String? uid) async {
    if (uid == null || uid == _dueAlertsUid) return;
    _dueAlertsUid = uid;
    try {
      final created = await SupabaseService.client.rpc('generate_due_alerts');
      final count = created is num ? created.toInt() : 0;
      if (count > 0) {
        ref.invalidate(notificationsProvider);
        AppToast.warning(
          'You have $count new rent/lease alert${count == 1 ? '' : 's'}. '
          'Open Notifications to see them.',
          title: 'New alerts',
        );
      }
    } catch (_) {
      // Migration not applied yet or offline: alerts simply do not
      // generate; the rest of the app keeps working.
      _dueAlertsUid = null;
    }
  }

  @override
  void dispose() {
    _authSub?.close();
    _realtime.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _active(NavItem n) =>
      widget.location == n.route ||
      (n.matchPrefix != null && widget.location.startsWith(n.matchPrefix!));

  void _submitSearch(String value) {
    final q = value.trim();
    context.go(q.isEmpty
        ? RouteName.propertyListing
        : '${RouteName.propertyListing}?q=${Uri.encodeQueryComponent(q)}');
  }

  Future<void> _signOut() async {
    try {
      final uid = SupabaseService.currentUser?.id;
      await SupabaseService.auth.signOut();
      // Cached rent/payment data is per-user; do not leave it on a
      // shared device for the next account.
      if (uid != null) await OfflineCache.clearScope(uid);
      ref.read(staleDataProvider.notifier).state = const {};
      // Drop every user-scoped cache so the next account on this device
      // never sees this user's rows (audit §4.1). Providers are also
      // autoDispose + auth-keyed; this is belt and braces for any
      // still-listened provider during navigation to login.
      ref.invalidate(myApplicationsProvider);
      ref.invalidate(approvedApplicationsProvider);
      ref.invalidate(reviewApplicationsProvider);
      ref.invalidate(applicationDetailProvider);
      ref.invalidate(myLeasesProvider);
      ref.invalidate(leaseDetailProvider);
      ref.invalidate(maintenanceRequestsProvider);
      ref.invalidate(paymentListProvider);
      ref.invalidate(myPropertiesProvider);
      ref.invalidate(propertyListProvider);
      ref.invalidate(propertyDetailProvider);
      ref.invalidate(notificationsProvider);
      ref.invalidate(messagesProvider);
      ref.invalidate(tenantInvitesProvider);
      ref.invalidate(approvedTenantNamesProvider);
      ref.invalidate(pendingPropertiesProvider);
      ref.invalidate(pendingIdentitiesProvider);
      ref.invalidate(adminUsersProvider);
      ref.invalidate(suspendedUsersProvider);
      ref.invalidate(auditLogsProvider);
      ref.invalidate(ecosystemDataProvider);
      AppToast.success('You have been signed out.', title: 'Signed out');
      if (mounted) context.go(RouteName.login);
    } catch (e) {
      AppToast.error(ErrorMapper.friendly(e), title: 'Sign out failed');
    }
  }

  void _showMore(List<NavItem> items) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final n in items)
              ListTile(
                leading: Icon(n.icon),
                title: Text(ref.read(appLanguageProvider).t(n.label)),
                selected: _active(n),
                onTap: () {
                  Navigator.pop(sheetContext);
                  context.go(n.route);
                },
              ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: Text(ref.read(appLanguageProvider).t('Sign out')),
              onTap: () {
                Navigator.pop(sheetContext);
                _signOut();
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Plain banner when signed in but profile/database setup incomplete.
  Widget _profileBanner() {
    final message = ref.watch(authStateProvider).value?.profileError;
    if (message == null || message.isEmpty) return const SizedBox.shrink();
    return MaterialBanner(
      content: Text(message),
      leading: const Icon(Icons.info_outline, color: AppColors.amber),
      backgroundColor: AppColors.amber.withValues(alpha: 0.12),
      actions: [
        TextButton(
          onPressed: () => ref.invalidate(authStateProvider),
          child: Text(ref.watch(appLanguageProvider).t('Retry')),
        ),
      ],
    );
  }

  /// Shown when any screen is serving the offline cache copy.
  Widget _staleBanner() => StaleDataBanner(onRetry: () {
        ref.invalidate(paymentListProvider);
        ref.invalidate(myLeasesProvider);
        ref.invalidate(myPropertiesProvider);
        ref.invalidate(propertyListProvider);
        ref.invalidate(maintenanceRequestsProvider);
        ref.invalidate(notificationsProvider);
      });

  Widget _header({required bool compact}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 64,
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 24),
      decoration: BoxDecoration(
          color: cs.surface,
          border: Border(bottom: BorderSide(color: cs.outlineVariant))),
      child: Row(children: [
        if (compact)
          IconButton(
            tooltip: ref.watch(appLanguageProvider).t('Search homes'),
            icon: Icon(Icons.search, color: cs.onSurfaceVariant),
            onPressed: () => context.go(RouteName.propertyListing),
          )
        else
          // Flexible search: shrinks instead of overflowing narrow widths.
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  hintText:
                      ref.watch(appLanguageProvider).t('Search properties…'),
                  prefixIcon:
                      Icon(Icons.search, size: 19, color: cs.onSurfaceVariant),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip:
                              ref.watch(appLanguageProvider).t('Clear search'),
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                        ),
                  fillColor: cs.surfaceContainerLow,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: _submitSearch,
              ),
            ),
          ),
        const Spacer(),
        LanguageToggleButton(compact: compact),
        const SizedBox(width: 6),
        const ThemeModeMenuButton(),
        IconButton(
          tooltip: ref.watch(appLanguageProvider).t('Notifications'),
          icon: Icon(Icons.notifications_outlined, color: cs.onSurfaceVariant),
          onPressed: () => context.go(RouteName.notifications),
        ),
        const SizedBox(width: 8),
        Semantics(
          button: true,
          label: ref.watch(appLanguageProvider).t('Profile'),
          child: ExcludeSemantics(
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              focusColor: cs.primary.withValues(alpha: 0.18),
              onTap: () => context.go(RouteName.profile),
              child: CircleAvatar(
                radius: 17,
                backgroundColor: cs.primary,
                child: Icon(Icons.person, size: 18, color: cs.onPrimary),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authStateProvider).valueOrNull?.role;
    final isAdmin = widget.location.startsWith('/admin') ||
        widget.location == RouteName.demoAdmin;
    final items = navForRole(role, widget.location);
    final width = MediaQuery.sizeOf(context).width;
    // Breakpoints: >=1024 full sidebar, 720-1023 icon rail, <720 bottom nav.
    if (width < 720) {
      // Role-wise mobile bottom nav. Tenant (Smart Rent design):
      // Home / Properties / Alerts / Profile. Landlord (owner):
      // Owner Home / Properties / Tenants / Rent. Manager similar.
      final isLandlordShell = items == landlordNav;
      final isManagerShell = items == managerNav;
      final tenantMobile = !isAdmin &&
          !isLandlordShell &&
          !isManagerShell &&
          (widget.location == RouteName.dashboard ||
              widget.location == RouteName.demoTenant ||
              widget.location.startsWith('/properties') ||
              widget.location == RouteName.notifications ||
              widget.location == RouteName.profile);
      final primary = tenantMobile
          ? const [
              NavItem('Home', Icons.home, RouteName.dashboard),
              NavItem('Properties', Icons.domain, RouteName.propertyListing,
                  matchPrefix: '/properties'),
              NavItem('Alerts', Icons.notifications, RouteName.notifications),
              NavItem('Profile', Icons.person, RouteName.profile),
            ]
          : items.take(4).toList();
      final idx = primary.indexWhere(_active);
      return Scaffold(
        body: Column(children: [
          _header(compact: true),
          _profileBanner(),
          _staleBanner(),
          Expanded(child: widget.child),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: idx < 0 ? (tenantMobile ? 0 : 4) : idx,
          destinations: [
            for (final n in primary)
              NavigationDestination(
                  icon: Icon(n.icon,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                  selectedIcon: Icon(n.icon,
                      color: Theme.of(context).colorScheme.onPrimaryContainer),
                  label: ref.watch(appLanguageProvider).t(n.label)),
            if (!tenantMobile)
              NavigationDestination(
                  icon: Icon(Icons.more_horiz,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                  selectedIcon: Icon(Icons.more_horiz,
                      color: Theme.of(context).colorScheme.onPrimaryContainer),
                  label: ref.watch(appLanguageProvider).t('More')),
          ],
          onDestinationSelected: (i) {
            if (i < primary.length) {
              context.go(primary[i].route);
            } else {
              _showMore(items.skip(4).toList());
            }
          },
        ),
      );
    }
    final rail = width < 1024;
    return Scaffold(
      body: Row(children: [
        Container(
          width: rail ? 76 : 248,
          decoration: BoxDecoration(
              border: Border(
                  right: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant))),
          child: Material(
              color: Theme.of(context).colorScheme.surface,
              child: Column(children: [
                Padding(
                    padding: EdgeInsets.fromLTRB(
                        rail ? 12 : 20, 22, rail ? 12 : 20, 18),
                    child: Align(
                        alignment:
                            rail ? Alignment.center : Alignment.centerLeft,
                        child: Wordmark(compact: rail))),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final n in items)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Material(
                            color: _active(n)
                                ? Theme.of(context)
                                    .colorScheme
                                    .primaryContainer
                                    .withValues(alpha: 0.55)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            child: rail
                                ? IconButton(
                                    tooltip: ref
                                        .watch(appLanguageProvider)
                                        .t(n.label),
                                    icon: Icon(n.icon,
                                        size: 21,
                                        color: _active(n)
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant),
                                    onPressed: () => context.go(n.route),
                                  )
                                : ListTile(
                                    dense: true,
                                    selected: _active(n),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(10)),
                                    leading: Icon(n.icon,
                                        size: 20,
                                        color: _active(n)
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant),
                                    title: Text(
                                        ref
                                            .watch(appLanguageProvider)
                                            .t(n.label),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: _active(n)
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: _active(n)
                                                ? Theme.of(context)
                                                    .colorScheme
                                                    .primary
                                                : Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant)),
                                    onTap: () => context.go(n.route),
                                  ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                if (rail)
                  IconButton(
                    tooltip: ref.watch(appLanguageProvider).t('Sign out'),
                    icon: Icon(Icons.logout,
                        size: 20,
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                    onPressed: _signOut,
                  )
                else
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.logout,
                        size: 20,
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                    title: Text(ref.watch(appLanguageProvider).t('Sign out'),
                        style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant)),
                    onTap: _signOut,
                  ),
                const SizedBox(height: 12),
              ])),
        ),
        Expanded(
          child: Column(children: [
            _header(compact: rail),
            _profileBanner(),
            _staleBanner(),
            Expanded(child: widget.child),
          ]),
        ),
      ]),
    );
  }
}
