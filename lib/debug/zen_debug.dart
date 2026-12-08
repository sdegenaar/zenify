// lib/debug/zen_debug.dart
import '../core/zen_container.dart';
import '../core/zen_scope.dart';
import 'debug.dart';

/// Debugging and introspection utilities
///
/// Separated from main API to keep Zen class clean.
class ZenDebug {
  ZenDebug._(); // coverage:ignore-line

  /// Get all active scopes on [ZenContainer.global].
  static List<ZenScope> get allScopes => ZenContainer.global.allScopes;

  /// Get all active scopes belonging to a specific [container].
  static List<ZenScope> allScopesFor(ZenContainer container) =>
      container.allScopes;

  /// Get comprehensive hierarchy information (defaults to [ZenContainer.global]).
  static Map<String, dynamic> getHierarchyInfo({ZenContainer? container}) =>
      ZenHierarchyDebug.getCompleteHierarchyInfo(container: container);

  /// Get detailed system statistics (defaults to [ZenContainer.global]).
  static Map<String, dynamic> getSystemStats({ZenContainer? container}) =>
      ZenSystemStats.getSystemStats(container: container);

  /// Find all instances of a specific type across all scopes in [container].
  static List<T> findAllInstancesOfType<T>({ZenContainer? container}) =>
      ZenSystemStats.findAllInstancesOfType<T>(container: container);

  /// Find which scope contains a specific instance in [container].
  static ZenScope? findScopeContaining(
    dynamic instance, {
    ZenContainer? container,
  }) =>
      ZenSystemStats.findScopeContaining(instance, container: container);

  /// Dump scope hierarchy for debugging (defaults to [ZenContainer.global]).
  static String dumpScopes({ZenContainer? container}) =>
      ZenHierarchyDebug.dumpCompleteHierarchy(container: container);

  /// Dump module registry (defaults to [ZenContainer.global]).
  static String dumpModules({ZenContainer? container}) {
    final target = container ?? ZenContainer.global;
    final buffer = StringBuffer();
    buffer.writeln('=== MODULE REGISTRY ===');

    final modules = target.getAllModules();
    buffer.writeln('Total: ${modules.length}');
    buffer.writeln();

    for (final entry in modules.entries) {
      buffer.writeln('📦 ${entry.key}');
      buffer.writeln('   Type: ${entry.value.runtimeType}');
      if (entry.value.dependencies.isNotEmpty) {
        buffer.writeln(
            '   Dependencies: ${entry.value.dependencies.map((d) => d.name).join(', ')}');
      }
      buffer.writeln();
    }

    return buffer.toString();
  }

  /// Generate comprehensive system report (defaults to [ZenContainer.global]).
  static String generateSystemReport({ZenContainer? container}) =>
      ZenSystemStats.generateSystemReport(container: container);
}
