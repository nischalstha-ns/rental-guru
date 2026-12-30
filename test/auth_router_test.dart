import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:rental_management_system/app/router/route_names.dart';
import 'package:rental_management_system/core/errors/failure.dart';
import 'package:rental_management_system/core/utils/error_mapper.dart';
import 'package:rental_management_system/core/widgets/stitch.dart';
import 'package:rental_management_system/features/auth/domain/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

User _user() => User.fromJson({
      'id': '00000000-0000-0000-0000-000000000001',
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'test@example.com',
      'created_at': '2026-01-01T00:00:00Z',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
    })!;

void main() {
  test('role landing routes', () {
    expect(RouteName.homeForRole('admin'), RouteName.adminDashboard);
    expect(RouteName.homeForRole('landlord'), RouteName.landlordDashboard);
    expect(
        RouteName.homeForRole('property_manager'), RouteName.managerDashboard);
    expect(RouteName.homeForRole('tenant'), RouteName.dashboard);
    expect(RouteName.homeForRole(null), RouteName.dashboard);
  });

  test('auth state home route: signed out, recovery, suspended, role', () {
    expect(const AuthState().homeRoute, RouteName.login);
    expect(AuthState(user: _user(), role: 'landlord').homeRoute,
        RouteName.landlordDashboard);
    expect(AuthState(user: _user(), isPasswordRecovery: true).homeRoute,
        RouteName.resetPassword);
    expect(AuthState(user: _user(), accountStatus: 'suspended').homeRoute,
        RouteName.accountStatus);
  });

  test('missing table gives plain setup message, never raw error', () {
    const e = PostgrestException(
        message: "Could not find the table 'public.profiles'",
        code: 'PGRST205');
    expect(ErrorMapper.isMissingTable(e), isTrue);
    expect(ErrorMapper.friendly(e), ErrorMapper.databaseSetupMessage);
    expect(
        ErrorMapper.friendly(Exception('boom')), isNot(contains('Exception')));
  });

  test('failure message is plain text', () {
    expect(const Failure.auth('Invalid email or password.').message,
        'Invalid email or password.');
  });

  for (final width in [360.0, 768.0, 1024.0, 1440.0]) {
    testWidgets('app shell no overflow at ${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(initialLocation: '/dashboard', routes: [
        ShellRoute(
          builder: (context, state, child) =>
              AppShell(location: state.matchedLocation, child: child),
          routes: [
            GoRoute(
                path: '/dashboard',
                builder: (_, __) =>
                    const Scaffold(body: Center(child: Text('Welcome')))),
            GoRoute(
                path: '/properties',
                builder: (_, __) => const Scaffold(body: Text('Properties'))),
            GoRoute(
                path: '/notifications',
                builder: (_, __) =>
                    const Scaffold(body: Text('Notifications'))),
            GoRoute(
                path: '/profile',
                builder: (_, __) => const Scaffold(body: Text('Profile'))),
            GoRoute(
                path: '/login',
                builder: (_, __) => const Scaffold(body: Text('Login'))),
          ],
        ),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider
              .overrideWith((ref) => Stream.value(const AuthState())),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Welcome'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
