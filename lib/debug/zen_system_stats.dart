// lib/debug/zen_system_stats.dart
import '../core/core.dart';
import '../utils/zen_scope_inspector.dart';
import 'zen_hierarchy_debug.dart';

/// System-wide statistics and analysis utilities
class ZenSystemStats {
  /// Get detailed statistics about a single [container] (defaults to [ZenContainer.global]).
  static Map<String, dynamic> getSystemStats({ZenContainer? container}) {
    final target = container ?? ZenContainer.global;
    return getStatsForContainers([target]);
  }

  /// Aggregate detailed statistics across one or more [containers].
  static Map<String, dynamic> getStatsForContainers(
    List<ZenContainer> containers,
  ) {
    final allScopes = <ZenScope>[];
    var totalQueries = 0;

    for (final container in containers) {
      if (container.isDisposed) continue;
      for (final scope in container.allScopes) {
        if (!allScopes.contains(scope)) {
          allScopes.add(scope);
        }
      }
      totalQueries += container.queryCache.queries.length;
    }

    var totalDependencies = 0;
    var totalControllers = 0;
    var totalServices = 0;

    for (final scope in allScopes) {
      if (scope.isDisposed) continue; // Skip disposed scopes

      final breakdown = ZenScopeInspector.getDependencyBreakdown(scope);
      final summary = breakdown['summary'] as Map<String, dynamic>? ?? {};

      totalDependencies += (summary['grandTotal'] as int?) ?? 0;
      totalControllers += (summary['totalControllers'] as int?) ?? 0;
      totalServices += (summary['totalServices'] as int?) ?? 0;
    }

    final activeScopes = allScopes.where((s) => !s.isDisposed).length;
    final disposedScopes = allScopes.where((s) => s.isDisposed).length;

    // Try to get navigation info (if NavigationService is registered)
    Map<String, dynamic>? navigationInfo;
    try {
      for (final scope in allScopes) {
        if (scope.isDisposed) continue;

        final instances = ZenScopeInspector.getAllInstances(scope);
        for (final entry in instances.entries) {
          final instance = entry.value;
          if (instance.runtimeType.toString().contains('NavigationService')) {
            try {
              final stats = (instance as dynamic).getStats()
                  as Map<String, dynamic>?; // coverage:ignore-line
              if (stats != null) {
                navigationInfo = {
                  // coverage:ignore-line
                  'currentRoute': stats['currentPath']?.toString() ??
                      '/', // coverage:ignore-line
                  'navigationCount': stats['totalNavigations']?.toString() ??
                      '0', // coverage:ignore-line
                  'breadcrumbCount': stats['breadcrumbCount']?.toString() ??
                      '0', // coverage:ignore-line
                };
                break;
              }
            } catch (e) {
              // NavigationService doesn't have getStats or different type
            }
          }
        }
        if (navigationInfo != null) break;
      }
    } catch (e) {
      // Navigation tracking not available
    }

    // Return flat structure for inspector views
    return {
      // Flat keys for inspector views
      'totalScopes': activeScopes,
      'totalDependencies': totalDependencies,
      'totalControllers': totalControllers,
      'totalServices': totalServices,
      'totalQueries': totalQueries,

      // Navigation info (if available)
      if (navigationInfo != null)
        'navigation': navigationInfo, // coverage:ignore-line

      // Nested structure for detailed reporting
      'scopes': {
        'total': allScopes.length,
        'active': activeScopes,
        'disposed': disposedScopes,
      },
      'dependencies': {
        'total': totalDependencies,
        'controllers': totalControllers,
        'services': totalServices,
        'others': totalDependencies - totalControllers - totalServices,
      },
      'performance': {
        'averageDependenciesPerScope': activeScopes > 0
            ? (totalDependencies / activeScopes).toStringAsFixed(2)
            : '0',
      }
    };
  }

  /// Find all instances of a specific type across all scopes in [container].
  static List<T> findAllInstancesOfType<T>({ZenContainer? container}) {
    final target = container ?? ZenContainer.global;
    final results = <T>[];
    final seen = <dynamic>{};

    for (final scope in target.allScopes) {
      if (scope.isDisposed) continue;

      final instances = ZenScopeInspector.getAllInstances(scope);

      for (final entry in instances.entries) {
        final instance = entry.value;
        if (instance is T && !seen.contains(instance)) {
          results.add(instance);
          seen.add(instance);
        }
      }
    }

    return results;
  }

  /// Find which scope contains a specific instance in [container].
  static ZenScope? findScopeContaining(
    dynamic instance, {
    ZenContainer? container,
  }) {
    final target = container ?? ZenContainer.global;
    for (final scope in target.allScopes) {
      if (scope.isDisposed) continue;

      final instances = ZenScopeInspector.getAllInstances(scope);
      if (instances.values.contains(instance)) {
        return scope;
      }
    }
    return null;
  }

  /// Generate a comprehensive system report for [container].
  static String generateSystemReport({ZenContainer? container}) {
    final target = container ?? ZenContainer.global;
    final buffer = StringBuffer();
    final stats = getSystemStats(container: target);

    buffer.writeln('=== ZEN SYSTEM REPORT ===');
    buffer.writeln('Generated: ${DateTime.now()}');
    buffer.writeln();

    buffer.writeln('SCOPES:');
    buffer.writeln('  Total: ${stats['scopes']['total']}');
    buffer.writeln('  Active: ${stats['scopes']['active']}');
    buffer.writeln('  Disposed: ${stats['scopes']['disposed']}');
    buffer.writeln();

    buffer.writeln('DEPENDENCIES:');
    buffer.writeln('  Total: ${stats['dependencies']['total']}');
    buffer.writeln('  Controllers: ${stats['dependencies']['controllers']}');
    buffer.writeln('  Services: ${stats['dependencies']['services']}');
    buffer.writeln('  Others: ${stats['dependencies']['others']}');
    buffer.writeln();

    buffer.writeln('PERFORMANCE:');
    buffer.writeln(
        '  Avg Dependencies/Scope: ${stats['performance']['averageDependenciesPerScope']}');
    buffer.writeln();

    buffer.writeln('=== HIERARCHY ===');
    buffer.writeln(ZenHierarchyDebug.dumpCompleteHierarchy(container: target));

    return buffer.toString();
  }
}
