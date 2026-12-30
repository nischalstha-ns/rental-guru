import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'router/app_router.dart';
import 'theme/app_theme.dart';
import 'theme/theme_mode_provider.dart';
import '../core/widgets/app_image.dart';
import '../core/widgets/app_toast.dart';
import '../core/widgets/text_scale.dart';

/// Root widget of the Rental Management System.
///
/// The router comes from [appRouterProvider], so it is created once and
/// survives rebuilds. Orientation locking happens once in `main()`, not in
/// [build], and there is no root SafeArea — individual screens apply their
/// own where needed (a root one caused double top padding on web).
class RentalApp extends ConsumerWidget {
  const RentalApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    configureImageCache();
    return MaterialApp.router(
      title: 'Rent Guru',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(appRouterProvider),
      // Global popup/toast layer above every screen, inside the user's
      // chosen text-size scope (Settings > Text size).
      builder: (context, child) => AppTextScaleScope(
        child: ToastHost(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
