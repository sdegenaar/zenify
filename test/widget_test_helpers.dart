// test/widget_test_helpers.dart
import 'package:flutter/widgets.dart';

/// Material-free app wrapper for widget tests (avoids deprecated `package:flutter/material.dart`).
class TestApp extends StatelessWidget {
  final Widget? home;
  final Map<String, WidgetBuilder> routes;
  final RouteFactory? onGenerateRoute;
  final String? initialRoute;
  final TransitionBuilder? builder;

  const TestApp({
    super.key,
    this.home,
    this.routes = const <String, WidgetBuilder>{},
    this.onGenerateRoute,
    this.initialRoute,
    this.builder,
  });

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: const Color(0xFFFFFFFF),
      home: home,
      routes: routes,
      onGenerateRoute: onGenerateRoute,
      initialRoute: initialRoute,
      builder: builder,
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder pageBuilder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, __) => pageBuilder(context),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        );
      },
    );
  }
}

/// Material-free scaffold layout for widget tests.
class TestScaffold extends StatelessWidget {
  final Widget? appBar;
  final Widget? body;

  const TestScaffold({
    super.key,
    this.appBar,
    this.body,
  });

  @override
  Widget build(BuildContext context) {
    if (appBar == null) {
      return body ?? const SizedBox.shrink();
    }
    return Column(
      children: [
        appBar!,
        if (body != null) Expanded(child: body!),
      ],
    );
  }
}

/// Material-free app bar placeholder for widget tests.
class TestAppBar extends StatelessWidget {
  final Widget? title;

  const TestAppBar({super.key, this.title});

  @override
  Widget build(BuildContext context) {
    return title ?? const SizedBox.shrink();
  }
}

/// Material-free tappable button for widget tests.
class TestButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;

  const TestButton({
    super.key,
    required this.onPressed,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      behavior: HitTestBehavior.opaque,
      child: child,
    );
  }
}

/// Material-free page route replacing `MaterialPageRoute` in navigation tests.
class TestPageRoute<T> extends PageRouteBuilder<T> {
  TestPageRoute({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          pageBuilder: (context, _, __) => builder(context),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        );
}

/// Material-free [Page] replacing `MaterialPage` in declarative [Navigator.pages] tests.
class TestPage<T> extends Page<T> {
  final Widget child;

  const TestPage({required this.child, super.key, super.name});

  @override
  Route<T> createRoute(BuildContext context) {
    return TestPageRoute<T>(
      settings: this,
      builder: (_) => child,
    );
  }
}
