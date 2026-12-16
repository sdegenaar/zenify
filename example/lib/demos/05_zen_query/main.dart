import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zenify/zenify.dart';

import 'modules/zen_query_module.dart';
import 'pages/query_basics_page.dart';
import 'pages/mutation_page.dart';
import 'pages/infinite_query_page.dart';
import 'pages/stream_query_page.dart';
import 'pages/advanced_features_page.dart';
import 'controllers/query_basics_controller.dart';
import 'controllers/mutation_controller.dart';
import 'controllers/infinite_query_controller.dart';
import 'controllers/stream_query_controller.dart';
import 'controllers/advanced_features_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Configure for development with detailed logging
  ZenConfig.applyEnvironment(ZenEnvironment.development);

  ZenLogger.init(
    logHandler: (message, level) {
      if (kDebugMode) {
        developer.log(
          'ZEN [${level.toString().split('.').last.toUpperCase()}]: $message',
          name: 'ZenifyQuery',
        );
      }
    },
  );

  // To use the visual DevTools extension, add zenify_devtools_extension as a dev dependency
  runApp(
    ZenRootScope(
      name: 'ZenQueryDemo',
      registerDevTools: true,
      modules: [
        ZenQueryModule(),
      ],
      child: const ZenQueryApp(),
    ),
  );
}

class ZenQueryApp extends StatelessWidget {
  const ZenQueryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ZenQuery Complete Example',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
        cardTheme: CardThemeData(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      home: const ZenQueryHomePage(),
    );
  }
}

/// Home page with tab navigation using clean DefaultTabController
/// Individual tab controllers are dynamically created and managed by ZenProvider
class ZenQueryHomePage extends StatelessWidget {
  const ZenQueryHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('ZenQuery Complete Example'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Query Basics', icon: Icon(Icons.query_stats)),
              Tab(text: 'Mutations', icon: Icon(Icons.edit)),
              Tab(text: 'Infinite Query', icon: Icon(Icons.view_list)),
              Tab(text: 'Stream Query', icon: Icon(Icons.stream)),
              Tab(text: 'Advanced', icon: Icon(Icons.code)),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ZenProvider.create(
                create: () => QueryBasicsController(),
                child: const QueryBasicsPage()),
            ZenProvider.create(
                create: () => MutationController(),
                child: const MutationPage()),
            ZenProvider.create(
                create: () => InfiniteQueryController(),
                child: const InfiniteQueryPage()),
            ZenProvider.create(
                create: () => StreamQueryController(),
                child: const StreamQueryPage()),
            ZenProvider.create(
                create: () => AdvancedFeaturesController(),
                child: const AdvancedFeaturesPage()),
          ],
        ),
      ),
    );
  }
}
