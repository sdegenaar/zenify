// lib/core/zen_module.dart
import 'zen_container.dart';
import 'zen_exception.dart';
import 'zen_scope.dart';

/// Abstract class for organizing related dependencies into modules
abstract class ZenModule {
  /// Unique name for this module
  String get name;

  /// List of modules this module depends on
  List<ZenModule> get dependencies => const [];

  /// Register all dependencies in this module
  void register(ZenScope scope);

  /// Called after module registration for async initialization
  Future<void> onInit(ZenScope scope) async {}

  /// Called when the module is being disposed
  Future<void> onDispose(ZenScope scope) async {}

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is ZenModule && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'ZenModule($name)';
}

/// Module dependency resolution and registry facade.
///
/// Per-container module tracking lives on [ZenContainer]; static registry
/// methods delegate to the target scope's container or [ZenContainer.global].
class ZenModuleRegistry {
  /// Collect transitive dependencies, validate for cycles, and return modules
  /// in topological load order (dependencies before dependents).
  ///
  /// Throws [ZenCircularDependencyException] if a cycle is detected.
  static List<ZenModule> resolveDependencyOrder(List<ZenModule> modules) {
    if (modules.isEmpty) return const [];

    final allModules = _collectAllDependencies(modules);
    _validateDependencyGraph(allModules);
    return _calculateLoadOrder(allModules);
  }

  /// Register and load modules with dependency resolution into [scope]'s container.
  static Future<void> registerModules(
    List<ZenModule> modules,
    ZenScope scope,
  ) =>
      scope.container.registerModules(modules, scope: scope);

  /// Check if a module is registered in [ZenContainer.global].
  static bool hasModule(String name) => ZenContainer.global.hasModule(name);

  /// Get registered module by name from [ZenContainer.global].
  static ZenModule? getModule(String name) =>
      ZenContainer.global.getModule(name);

  /// Get all registered modules from [ZenContainer.global].
  static Map<String, ZenModule> getAllModules() =>
      ZenContainer.global.getAllModules();

  /// Clear all modules in [ZenContainer.global] (for testing).
  static void clear() => ZenContainer.global.clearModules();

  // =============================================
  // INTERNAL HELPER METHODS
  // =============================================

  /// Collect all dependencies recursively
  static List<ZenModule> _collectAllDependencies(List<ZenModule> modules) {
    final allModules = <String, ZenModule>{};
    final toProcess = <ZenModule>[...modules];

    while (toProcess.isNotEmpty) {
      final module = toProcess.removeAt(0);

      if (allModules.containsKey(module.name)) {
        continue;
      }

      allModules[module.name] = module;

      for (final dep in module.dependencies) {
        if (!allModules.containsKey(dep.name)) {
          toProcess.add(dep);
        }
      }
    }

    return allModules.values.toList();
  }

  /// Validate dependency graph for circular dependencies
  static void _validateDependencyGraph(List<ZenModule> modules) {
    final moduleMap = <String, ZenModule>{};
    for (final module in modules) {
      moduleMap[module.name] = module;
    }

    final visited = <String>{};
    final visiting = <String>{};
    final path = <String>[];

    void visit(String moduleName) {
      if (visited.contains(moduleName)) return;

      if (visiting.contains(moduleName)) {
        final cycleStart = path.indexOf(moduleName);
        final chain = [
          ...path.sublist(cycleStart),
          moduleName,
        ];
        throw ZenCircularDependencyException(
          typeName: moduleName,
          dependencyChain: chain,
        );
      }

      visiting.add(moduleName);
      path.add(moduleName);

      final module = moduleMap[moduleName];
      if (module != null) {
        for (final dep in module.dependencies) {
          visit(dep.name);
        }
      }

      path.removeLast();
      visiting.remove(moduleName);
      visited.add(moduleName);
    }

    for (final module in modules) {
      visit(module.name);
    }
  }

  /// Calculate load order using topological sort
  static List<ZenModule> _calculateLoadOrder(List<ZenModule> modules) {
    final result = <ZenModule>[];
    final visited = <String>{};
    final moduleMap = <String, ZenModule>{};

    for (final module in modules) {
      moduleMap[module.name] = module;
    }

    void visit(ZenModule module) {
      if (visited.contains(module.name)) return;

      for (final dep in module.dependencies) {
        final depModule = moduleMap[dep.name];
        if (depModule != null) {
          visit(depModule);
        }
      }

      visited.add(module.name);
      result.add(module);
    }

    for (final module in modules) {
      visit(module);
    }

    return result;
  }
}
