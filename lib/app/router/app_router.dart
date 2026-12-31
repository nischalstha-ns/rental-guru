import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/domain/providers/auth_provider.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/reset_password_screen.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/auth/presentation/screens/account_status_screen.dart';
import '../../features/dashboard/tenant_dashboard_screen.dart';
import '../../features/dashboard/landlord_dashboard_screen.dart';
import '../../features/dashboard/manager_dashboard_screen.dart';
import '../../features/demo/demo_dashboard_screen.dart';
import '../../features/admin/presentation/screens/admin_dashboard_screen.dart';
import '../../features/settings_screen.dart';
import '../../features/notifications_screen.dart';
import '../../features/messages/messages_screen.dart';
import '../../features/reminders/rent_reminders_screen.dart';
import '../../features/reports/report_screen.dart';
import '../../features/ecosystem/ecosystem_screen.dart';
import '../../features/tenants/accept_invite_screen.dart';
import '../../features/properties/presentation/screens/property_listing_screen.dart';
import '../../features/properties/presentation/screens/property_detail_screen.dart';
import '../../features/verification/presentation/screens/intro_screen.dart';
import '../../features/verification/presentation/screens/document_type_screen.dart';
import '../../features/verification/presentation/screens/document_front_screen.dart';
import '../../features/verification/presentation/screens/document_back_screen.dart';
import '../../features/verification/presentation/screens/face_capture_screen.dart';
import '../../features/verification/presentation/screens/review_screen.dart';
import '../../features/verification/presentation/screens/status_screen.dart';
import '../../features/applications/presentation/screens/application_form_screen.dart';
import '../../features/applications/presentation/screens/my_applications_screen.dart';
import '../../features/leases/presentation/screens/lease_details_screen.dart';
import '../../features/payments/presentation/screens/payment_history_screen.dart';
import '../../features/maintenance/presentation/screens/maintenance_list_screen.dart';
import '../../features/maintenance/presentation/screens/create_maintenance_screen.dart';
import '../../features/admin/presentation/screens/user_management_screen.dart';
import '../../features/admin/presentation/screens/verification_queue_screen.dart';
import '../../features/admin/presentation/screens/property_approval_screen.dart';
import '../../features/admin/presentation/screens/audit_log_screen.dart';
import '../../features/properties/presentation/screens/my_properties_screen.dart';
import '../../features/properties/presentation/screens/add_property_screen.dart';
import '../../features/applications/presentation/screens/application_detail_screen.dart';
import '../../features/applications/presentation/screens/application_review_screen.dart';
import '../../features/properties/presentation/screens/edit_property_screen.dart';
import '../../features/properties/presentation/screens/property_extras_screen.dart';
import '../../features/properties/domain/providers/property_provider.dart';
import '../../features/applications/presentation/screens/manage_tenants_screen.dart';
import '../../features/payments/presentation/screens/pay_now_screen.dart';
import '../../features/payments/presentation/screens/payment_tracking_screen.dart';
import '../../features/leases/presentation/screens/lease_management_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/profile/presentation/screens/edit_profile_screen.dart';
import '../auth_guard.dart';
import '../../core/widgets/stitch.dart';
import 'route_names.dart';

/// Notifies GoRouter whenever the auth state stream emits, so redirects
/// re-run on sign-in, sign-out and password-recovery events instead of
/// reading a stale cached value.
class AuthRouterRefresh extends ChangeNotifier {
  AuthRouterRefresh(Ref ref) {
    _subscription = ref.listen<AsyncValue<AuthState>>(
      authStateProvider,
      (_, __) => notifyListeners(),
    );
  }

  late final ProviderSubscription<AsyncValue<AuthState>> _subscription;

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }
}

/// The app router, created exactly once.
///
/// Previously a new GoRouter was constructed on every root rebuild, which
/// reset navigation to the splash screen and caused visible flicker.
/// Auth changes now reach the single router through [AuthRouterRefresh]
/// as its `refreshListenable`.
final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = AuthRouterRefresh(ref);
  ref.onDispose(refresh.dispose);
  final router = GoRouter(
    initialLocation: RouteName.splash,
    refreshListenable: refresh,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      // Demo dashboards are read-only sample data and never touch Supabase.
      if (loc == RouteName.demoTenant ||
          loc == RouteName.demoLandlord ||
          loc == RouteName.demoAdmin) {
        return null;
      }
      final authAsync = ref.read(authStateProvider);
      final authState = authAsync.valueOrNull;
      if (authState == null) {
        // Still loading the initial session/profile: stay put (the splash
        // screen waits too). refreshListenable re-runs this redirect as
        // soon as the first auth state arrives. On error, fall through to
        // the signed-out handling below rather than getting stuck.
        if (!authAsync.hasError) return null;
      }
      const publicRoutes = [
        RouteName.login,
        RouteName.register,
        RouteName.forgotPassword,
        RouteName.resetPassword,
      ];
      final isPublic = publicRoutes.contains(loc);
      if (authState == null || authState.user == null) {
        return (isPublic || loc == RouteName.splash) ? null : RouteName.login;
      }
      // A password-recovery session must finish resetting the password
      // before it can reach anything else.
      if (authState.isPasswordRecovery) {
        return loc == RouteName.resetPassword ? null : RouteName.resetPassword;
      }
      if (authState.accountStatus == 'suspended' ||
          authState.accountStatus == 'pending_review') {
        return loc == RouteName.accountStatus ? null : RouteName.accountStatus;
      }
      // The splash screen navigates itself once its animation and the
      // auth state are both ready.
      if (loc == RouteName.splash) return null;
      if (loc == RouteName.accountStatus) return authState.homeRoute;
      // Only bounce away from public pages; deep screens stay reachable.
      if (isPublic) return authState.homeRoute;
      // Role areas
      if (loc.startsWith('/admin') && authState.role != 'admin') {
        return authState.homeRoute;
      }
      if (loc.startsWith('/landlord') &&
          !['landlord', 'admin'].contains(authState.role) &&
          // Assigned managers review applications at the shared detail
          // route; every other landlord screen stays landlord/admin.
          !(authState.role == 'property_manager' &&
              loc.startsWith('/landlord/applications/'))) {
        return authState.homeRoute;
      }
      if (loc.startsWith('/manager') &&
          !['property_manager', 'admin'].contains(authState.role)) {
        return authState.homeRoute;
      }
      // Tenant-only area: landlords/managers land on their own console,
      // never the tenant (Stitch) dashboard.
      const tenantOnly = [
        RouteName.dashboard,
        RouteName.myApplications,
        RouteName.applicationForm,
        RouteName.paymentHistory,
        RouteName.createMaintenance,
      ];
      if (tenantOnly.contains(loc) &&
          !['tenant', 'admin'].contains(authState.role)) {
        return authState.homeRoute;
      }
      // Manage/reports stay reachable for tenants (own bills/receipts);
      // RLS scopes every row to the signed-in user.
      return null;
    },
    routes: [
      GoRoute(path: RouteName.splash, builder: (_, __) => const SplashScreen()),
      GoRoute(path: RouteName.login, builder: (_, __) => const LoginScreen()),
      GoRoute(
          path: RouteName.register, builder: (_, __) => const RegisterScreen()),
      GoRoute(
          path: RouteName.forgotPassword,
          builder: (_, __) => const ForgotPasswordScreen()),
      GoRoute(
          path: RouteName.resetPassword,
          builder: (_, __) => const ResetPasswordScreen()),
      GoRoute(
          path: RouteName.accountStatus,
          builder: (_, __) => const AccountStatusScreen()),
      ShellRoute(
        builder: (context, state, child) =>
            AppShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(
              path: RouteName.demoTenant,
              builder: (_, __) =>
                  const DemoDashboardScreen(role: DemoRole.tenant)),
          GoRoute(
              path: RouteName.demoLandlord,
              builder: (_, __) =>
                  const DemoDashboardScreen(role: DemoRole.landlord)),
          GoRoute(
              path: RouteName.demoAdmin,
              builder: (_, __) =>
                  const DemoDashboardScreen(role: DemoRole.admin)),
          GoRoute(
              path: RouteName.dashboard,
              builder: (_, __) => const TenantDashboardScreen()),
          GoRoute(
              path: RouteName.landlordDashboard,
              builder: (_, __) => const LandlordDashboardScreen()),
          GoRoute(
              path: RouteName.managerDashboard,
              builder: (_, __) => const ManagerDashboardScreen()),
          GoRoute(
              path: RouteName.adminDashboard,
              builder: (_, __) => const AdminDashboardScreen()),
          GoRoute(
              path: RouteName.settings,
              builder: (_, __) => const SettingsScreen()),
          GoRoute(
              path: RouteName.notifications,
              builder: (_, __) => const NotificationsScreen()),
          GoRoute(
              path: RouteName.messages,
              builder: (_, __) => const MessagesScreen()),
          GoRoute(
              path: RouteName.reports,
              builder: (_, __) => const ReportScreen()),
          GoRoute(
              path: RouteName.ecosystem,
              builder: (_, __) => const EcosystemScreen()),
          GoRoute(
              path: RouteName.reminders,
              builder: (_, __) => const RentRemindersScreen()),
          GoRoute(
              path: RouteName.acceptInvite,
              builder: (_, state) => AcceptInviteScreen(
                  initialCode: state.uri.queryParameters['code'])),
          GoRoute(
              path: RouteName.maintenanceManagement,
              builder: (_, __) => const MaintenanceListScreen()),
          GoRoute(
              path: RouteName.managerTenantManagement,
              builder: (_, __) => const ManageTenantsScreen()),
          GoRoute(
              path: RouteName.propertyListing,
              builder: (_, __) => const PropertyListingScreen()),
          GoRoute(
              path: RouteName.propertyDetail,
              builder: (_, state) => PropertyDetailScreen(
                  propertyId: state.pathParameters['id']!)),
          GoRoute(
              path: RouteName.verificationIntro,
              builder: (_, __) => const VerificationIntroScreen()),
          GoRoute(
              path: RouteName.documentTypeSelect,
              builder: (_, __) => const DocumentTypeScreen()),
          GoRoute(
              path: RouteName.documentFrontUpload,
              builder: (_, __) => const DocumentFrontScreen()),
          GoRoute(
              path: RouteName.documentBackUpload,
              builder: (_, __) => const DocumentBackScreen()),
          GoRoute(
              path: RouteName.faceCapture,
              builder: (_, __) => const FaceCaptureScreen()),
          GoRoute(
              path: RouteName.reviewSubmission,
              builder: (_, __) => const ReviewSubmissionScreen()),
          GoRoute(
              path: RouteName.verificationStatus,
              builder: (_, __) => const VerificationStatusScreen()),
          GoRoute(
              path: RouteName.applicationForm,
              builder: (_, __) => const ApplicationFormScreen()),
          GoRoute(
              path: RouteName.myApplications,
              builder: (_, __) => const MyApplicationsScreen()),
          GoRoute(
              path: RouteName.leaseDetails,
              builder: (_, state) =>
                  LeaseDetailsScreen(id: state.pathParameters['id']!)),
          GoRoute(
              path: RouteName.paymentHistory,
              builder: (_, __) => const PaymentHistoryScreen()),
          GoRoute(
              path: RouteName.maintenanceList,
              builder: (_, __) => const MaintenanceListScreen()),
          GoRoute(
              path: RouteName.createMaintenance,
              builder: (_, __) => const CreateMaintenanceScreen()),
          GoRoute(
              path: RouteName.userManagement,
              builder: (_, __) => const UserManagementScreen()),
          GoRoute(
              path: RouteName.verificationQueue,
              builder: (_, __) => const VerificationQueueScreen()),
          GoRoute(
              path: RouteName.propertyApprovalQueue,
              builder: (_, __) => const PropertyApprovalScreen()),
          GoRoute(
              path: RouteName.auditLogViewer,
              builder: (_, __) => const RoleGuard(
                  requiredRole: 'admin', child: AuditLogScreen())),
          GoRoute(
              path: RouteName.suspendedAccounts,
              builder: (_, __) =>
                  const UserManagementScreen(suspendedOnly: true)),
          GoRoute(
              path: RouteName.roleAssignment,
              builder: (_, __) => const UserManagementScreen()),
          GoRoute(
              path: RouteName.verificationReview,
              builder: (_, state) => VerificationReviewScreen(
                  userId: state.pathParameters['id']!)),
          GoRoute(
              path: RouteName.propertyReview,
              builder: (_, state) => PropertyReviewScreen(
                  propertyId: state.pathParameters['id']!)),
          GoRoute(
              path: RouteName.landlordApplications,
              builder: (_, __) => const ApplicationReviewScreen()),
          GoRoute(
              path: RouteName.managerApplicationManagement,
              builder: (_, __) => const ApplicationReviewScreen()),
          GoRoute(
              path: RouteName.assignedProperties,
              builder: (_, __) => const MyPropertiesScreen()),
          GoRoute(
              path: RouteName.managerLeaseManagement,
              builder: (_, __) => const LeaseManagementScreen()),
          GoRoute(
              path: RouteName.managerPaymentTracking,
              builder: (_, __) => const PaymentTrackingScreen()),
          GoRoute(
              path: RouteName.managerMaintenanceManagement,
              builder: (_, __) => const MaintenanceListScreen()),
          GoRoute(
              path: RouteName.managerPropertyInspection,
              builder: (_, __) => const ManagerInspectionsScreen()),
          GoRoute(
              path: RouteName.assignManager,
              builder: (_, state) =>
                  AssignManagerScreen(propertyId: state.pathParameters['id']!)),
          GoRoute(
              path: RouteName.propertyImages,
              builder: (_, state) => PropertyExtrasScreen(
                  propertyId: state.pathParameters['id']!, kind: 'images')),
          GoRoute(
              path: RouteName.propertyDocuments,
              builder: (_, state) => PropertyExtrasScreen(
                  propertyId: state.pathParameters['id']!, kind: 'documents')),
          GoRoute(
              path: RouteName.editProperty,
              builder: (_, state) => Consumer(
                    builder: (context, ref, _) {
                      final property = ref.watch(
                          propertyDetailProvider(state.pathParameters['id']!));
                      return property.when(
                        data: (p) => EditPropertyScreen(property: p),
                        loading: () => const Scaffold(
                            body: Center(child: CircularProgressIndicator())),
                        error: (e, _) => Scaffold(
                            appBar: AppBar(title: const Text('Edit Property')),
                            body: Center(
                                child: Text('Property could not be loaded.'))),
                      );
                    },
                  )),
          GoRoute(
              path: RouteName.profile,
              builder: (_, __) => const ProfileScreen()),
          GoRoute(
              path: RouteName.editProfile,
              builder: (_, __) => const EditProfileScreen()),
          GoRoute(
              path: RouteName.myProperties,
              builder: (_, __) => const MyPropertiesScreen()),
          GoRoute(
              path: RouteName.addProperty,
              builder: (_, __) => const AddPropertyScreen()),
          GoRoute(
              path: RouteName.applicationReview,
              builder: (_, state) => ApplicationDetailScreen(
                  applicationId: state.pathParameters['id']!)),
          GoRoute(
              path: RouteName.tenantList,
              builder: (_, __) => const ManageTenantsScreen()),
          GoRoute(
              path: RouteName.leaseManagement,
              builder: (_, __) => const LeaseManagementScreen()),
          GoRoute(
              path: RouteName.paymentTracking,
              builder: (_, __) => const PaymentTrackingScreen()),
          GoRoute(
              path: '/payments/pay/:leaseId',
              builder: (_, state) =>
                  PayNowScreen(leaseId: state.pathParameters['leaseId']!)),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
