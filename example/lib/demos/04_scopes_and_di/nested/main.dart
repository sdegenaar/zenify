import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zenify/zenify.dart';

import 'app/modules/app_module.dart';
import 'app/routes/app_routes.dart';

void main() {
  // Initialize Flutter binding
  WidgetsFlutterBinding.ensureInitialized();

  ZenConfig.configure(
    level: kDebugMode ? ZenLogLevel.info : ZenLogLevel.warning,
    performanceTracking: kDebugMode,
  );

  // Set up logger
  ZenLogger.init(
    logHandler: (message, level) {
      if (kDebugMode) {
        developer.log(
          'ZEN [${level.toString().split('.').last.toUpperCase()}]: $message',
          name: 'Zenify',
        );
      }
    },
  );

  // Run the app inside a widget-tree-owned ZenRootScope (with DevTools enabled).
  // To use the visual DevTools extension, add zenify_devtools_extension as a dev dependency.
  runApp(
    ZenRootScope(
      name: 'NestedScopesDemo',
      registerDevTools: true,
      modules: [
        AppModule(), // Root module containing shared services
      ],
      child: const NestedScopesApp(),
    ),
  );
}

/// Main application widget
class NestedScopesApp extends StatelessWidget {
  const NestedScopesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Zenify Hierarchical Scope Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3F51B5), // Indigo
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        // 🔥 ADD THIS: Better chip theme for readability
        chipTheme: ChipThemeData(
          backgroundColor: Colors.blue.shade100,
          labelStyle: TextStyle(
            color: Colors.blue.shade800,
            fontWeight: FontWeight.w500,
          ),
          iconTheme: IconThemeData(
            color: Colors.blue.shade700,
          ),
          side: BorderSide(
            color: Colors.blue.shade300,
            width: 1,
          ),
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3F51B5),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        // 🔥 ADD THIS: Dark theme chip support
        chipTheme: ChipThemeData(
          backgroundColor: Colors.blue.shade800,
          labelStyle: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w500,
          ),
          iconTheme: const IconThemeData(
            color: Colors.white,
          ),
          side: BorderSide(
            color: Colors.blue.shade600,
            width: 1,
          ),
        ),
      ),
      routerConfig: AppRoutes.router,
      debugShowCheckedModeBanner: false,
    );
  }
}
