import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/irrigation/irrigation_screen.dart';
import '../features/layout/layout_screen.dart';
import '../features/logging/logging_screen.dart';
import '../features/sunlight/sunlight_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/layout',
    routes: [
      GoRoute(
        path: '/layout',
        name: 'layout',
        builder: (context, state) => const LayoutScreen(),
      ),
      GoRoute(
        path: '/logging',
        name: 'logging',
        builder: (context, state) => const LoggingScreen(),
      ),
      GoRoute(
        path: '/irrigation',
        name: 'irrigation',
        builder: (context, state) => const IrrigationScreen(),
      ),
      GoRoute(
        path: '/sunlight',
        name: 'sunlight',
        builder: (context, state) => const SunlightScreen(),
      ),
    ],
  );
});

class AppNav extends StatelessWidget {
  const AppNav({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex(context),
        onDestinationSelected: (index) {
          switch (index) {
            case 0:
              context.go('/layout');
            case 1:
              context.go('/logging');
            case 2:
              context.go('/irrigation');
            case 3:
              context.go('/sunlight');
          }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.map), label: 'Layout'),
          NavigationDestination(icon: Icon(Icons.edit_note), label: 'Log'),
          NavigationDestination(icon: Icon(Icons.water), label: 'Irrigation'),
          NavigationDestination(icon: Icon(Icons.wb_sunny), label: 'Sunlight'),
        ],
      ),
    );
  }

  int _selectedIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/logging')) return 1;
    if (location.startsWith('/irrigation')) return 2;
    if (location.startsWith('/sunlight')) return 3;
    return 0;
  }
}
