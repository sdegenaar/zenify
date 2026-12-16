// lib/core/zen_scope.dart
import 'package:flutter/foundation.dart';
import '../controllers/zen_controller.dart';
import '../controllers/zen_service.dart';
import 'zen_container.dart';
import 'zen_exception.dart';
import 'zen_logger.dart';
import 'zen_override.dart';

/// Internal record pairing a lazy factory function with its permanence tracking key.
class _FactoryEntry {
  final Function factory;
  final dynamic trackingKey;

  const _FactoryEntry(this.factory, this.trackingKey);
}

/// Hierarchical dependency injection scope
///
/// ZenScope is a pure dependency container that manages:
/// - Type-based and tag-based dependency registration
/// - Lazy initialization with factories
/// - Hierarchical lookup (searches parent scopes)
/// - Automatic lifecycle management (init/dispose)
/// - Child scope tracking
///
/// Architecture:
/// - Parent-child relationships managed via object references
/// - Widget tree integration handled by ZenProvider
/// - Automatic disposal when owner widget is disposed
///
/// Example:
/// ```dart
/// final parentScope = ZenScope(name: 'Parent');
/// final childScope = ZenScope(name: 'Child', parent: parentScope);
///
/// childScope.put<MyService>(MyService());
/// final service = childScope.find<MyService>(); // Found in child
/// ```
class ZenScope {
  // Monotonic counter for guaranteed-unique scope IDs even within the same millisecond
  static int _idCounter = 0;

  /// All currently active (non-disposed) scopes on [ZenContainer.global].
  static List<ZenScope> get activeScopes => ZenContainer.global.activeScopes;

  /// Clears tracked active scopes on [ZenContainer.global].
  static void clearActiveScopes() {
    ZenContainer.global.clearActiveScopes();
  }

  /// The [ZenContainer] that owns this scope.
  final ZenContainer container;

  // Parent scope for hierarchical lookup
  final ZenScope? parent;

  // Name for debugging
  final String? name;

  // Unique identifier for the scope
  final String id;

  // Flag to track if scope is disposed
  bool _disposed = false;

  // Dependency maps for this scope
  final Map<Type, dynamic> _typeBindings = {};
  final Map<Type, Map<String, dynamic>> _taggedBindings = {};

  // Store factory functions for lazy initialization
  final Map<String, _FactoryEntry> _factories = {};

  // Track child scopes
  final List<ZenScope> _childScopes = [];

  // Track use count for dependencies (for auto-disposal)
  // Values: -1 = permanent, 0 = temporary, -2 = factory (always new)
  final Map<dynamic, int> _useCount = {};

  // Store custom disposal functions
  final List<Function()> _disposers = [];

  /// Creates a new scope bound to [container] (defaults to `parent?.container ?? ZenContainer.global`).
  ZenScope({
    this.parent,
    this.name,
    String? id,
    ZenContainer? container,
  })  : container = container ?? parent?.container ?? ZenContainer.global,
        id = id ?? '${name ?? 'scope'}-${++_idCounter}' {
    // Add to parent's child scopes
    parent?._childScopes.add(this);

    // Track in owning container's live-scope registry
    this.container.registerScope(this);

    ZenLogger.logDebug('Created scope: $name (id: ${this.id})');
  }

  /// Check if scope is disposed
  bool get isDisposed => _disposed;

  /// Get all child scopes (immutable view)
  List<ZenScope> get childScopes => List.unmodifiable(_childScopes);

  //
  // MAIN REGISTRATION METHODS
  //

  /// Register a dependency in this scope.
  ///
  /// [ZenService] instances default to `isPermanent = true`.
  /// All other types default to `isPermanent = false`.
  ///
  /// If this scope's [container] defines a `ZenOverride` for `(T, tag)`, the
  /// override takes precedence and [instance] is not registered.
  T put<T>(T instance, {String? tag, bool? isPermanent}) {
    if (_disposed) {
      throw ZenDisposedScopeException(
        scopeName: name ?? 'UnnamedScope',
        operation: 'put',
      );
    }

    final override = container.findOverride<T>(tag: tag);
    if (override != null) {
      container.markOverrideConsumed(override.overrideKey);
      return override.resolvePut(this);
    }

    if (container.hasOverrides) {
      container.checkSupertypeOverrideMismatch(T, instance, tag: tag);
    }

    return _putDirect<T>(instance, tag: tag, isPermanent: isPermanent);
  }

  T _putDirect<T>(T instance, {String? tag, bool? isPermanent}) {
    // Auto-initialize ZenController instances (ZenService extends ZenController)
    if (instance is ZenController) {
      instance.attachContainer(container);
      _initializeController(instance);
    }

    // Smart default: ZenService instances default to permanent=true
    final permanent = isPermanent ?? (instance is ZenService);

    if (tag != null) {
      final tagMap = _taggedBindings.putIfAbsent(T, () => <String, dynamic>{});

      // Check if we're replacing a dependency for this exact (T, tag) pair
      final oldInstance = tagMap[tag];
      if (oldInstance != null) {
        ZenLogger.logWarning(
            'Replacing existing dependency of type $T with tag: $tag');
        if (oldInstance is ZenController && !oldInstance.isDisposed) {
          oldInstance.dispose();
        }
      }

      // Store by registered type T and tag
      tagMap[tag] = instance;

      // Set initial use count keyed by registered type T
      final key = _getDependencyKey(T, tag);
      _useCount[key] = permanent ? -1 : 0;
    } else {
      // Check if we're replacing a dependency
      final oldInstance = _typeBindings[T];
      if (oldInstance != null) {
        ZenLogger.logWarning('Replacing existing dependency of type: $T');
        if (oldInstance is ZenController && !oldInstance.isDisposed) {
          oldInstance.dispose();
        }
      }

      // Store by type
      _typeBindings[T] = instance;

      // Set initial use count
      final key = _getDependencyKey(T, null);
      _useCount[key] = permanent ? -1 : 0;
    }

    container.notifyDependencyRegistered(this, T, instance, tag: tag);

    ZenLogger.logDebug(
        'Registered $T${tag != null ? ' with tag $tag' : ''} (${permanent ? 'permanent' : 'temporary'})');

    return instance;
  }

  /// Register a lazy factory
  ///
  /// - Set [isPermanent] to true for permanent singletons (survive scope cleanup)
  /// - Set [isPermanent] to false for temporary singletons (cleaned up with scope)
  /// - Set [alwaysNew] to true to create fresh instance on each find() call
  ///
  /// Note: Cannot set both isPermanent and alwaysNew to true
  void putLazy<T>(
    T Function() factory, {
    String? tag,
    bool isPermanent = false,
    bool alwaysNew = false,
  }) {
    if (_disposed) {
      throw ZenDisposedScopeException(
        scopeName: name ?? 'UnnamedScope',
        operation: 'putLazy',
      );
    }

    if (isPermanent && alwaysNew) {
      throw ArgumentError('Cannot set both isPermanent and alwaysNew to true. '
          'A factory that creates new instances cannot be permanent.');
    }

    final override = container.findOverride<T>(tag: tag);
    if (override != null) {
      container.markOverrideConsumed(override.overrideKey);
      override.resolvePutLazy(this);
      return;
    }

    _putLazyDirect<T>(
      factory,
      tag: tag,
      isPermanent: isPermanent,
      alwaysNew: alwaysNew,
    );
  }

  void _putLazyDirect<T>(
    T Function() factory, {
    String? tag,
    bool isPermanent = false,
    bool alwaysNew = false,
  }) {
    final key = _makeKey<T>(tag);
    final trackingKey = _getDependencyKey(T, tag);

    // Store the factory alongside its exact tracking key
    _factories[key] = _FactoryEntry(factory, trackingKey);

    // Set the use count based on behavior
    // -1 = permanent singleton
    // 0 = temporary singleton
    // -2 = factory (always creates new)
    _useCount[trackingKey] = alwaysNew ? -2 : (isPermanent ? -1 : 0);

    final behavior = alwaysNew
        ? 'factory (always new)'
        : (isPermanent ? 'permanent singleton' : 'temporary singleton');

    ZenLogger.logDebug(
        'Registered lazy $behavior for $T${tag != null ? ' with tag $tag' : ''}');
  }

  //
  // LOOKUP METHODS
  //

  /// Find a dependency by type and optional tag (searches hierarchy).
  ///
  /// Throws [ZenDependencyNotFoundException] with the missing type name, scope
  /// name, optional tag, and registration suggestion if not found (or if this
  /// scope is disposed).
  ///
  /// Symmetric with `Zen.find<T>()`. For nullable lookups, use [findOrNull].
  T find<T>({String? tag}) {
    final result = findOrNull<T>(tag: tag);
    if (result == null) {
      final isGlobal = identical(container, ZenContainer.global);
      throw ZenDependencyNotFoundException(
        typeName: T.toString(),
        scopeName: name ?? 'UnnamedScope',
        tag: tag,
        containerName: isGlobal ? null : container.name,
        customSuggestion: container.buildNotFoundSuggestion<T>(
          scope: this,
          tag: tag,
        ),
      );
    }
    return result;
  }

  /// Find a dependency by type and optional tag (searches hierarchy), returning
  /// `null` if not found or if this scope is disposed.
  ///
  /// Symmetric with `Zen.findOrNull<T>()`.
  T? findOrNull<T>({String? tag}) {
    if (_disposed) {
      return null;
    }

    // First try in this scope
    final result = findInThisScope<T>(tag: tag);
    if (result != null) {
      if (container.hasOverrides) {
        final override = container.findOverride<T>(tag: tag);
        if (override != null) {
          container.markOverrideConsumed(override.overrideKey);
        }
      }
      return result;
    }

    // If not found and we have a parent, look there
    return parent?.findOrNull<T>(tag: tag);
  }

  /// Find a dependency only in this specific scope (not in parents)
  T? findInThisScope<T>({String? tag}) {
    if (_disposed) {
      return null;
    }

    final key = _makeKey<T>(tag);

    if (tag != null) {
      // Exact (T, tag) lookup first
      final exact = _taggedBindings[T]?[tag];
      if (exact != null) {
        return exact as T;
      }

      // Fallback: allow subtype lookup (e.g., put<Impl>(x, tag: 'a'), find<Base>(tag: 'a'))
      for (final tagMap in _taggedBindings.values) {
        final candidate = tagMap[tag];
        if (candidate != null && candidate is T) {
          return candidate;
        }
      }

      // Check for factory
      if (_factories.containsKey(key)) {
        return _createFromFactory<T>(key, tag);
      }

      return null;
    } else {
      // Try to find by type in this scope only
      final instance = _typeBindings[T];
      if (instance != null) {
        return instance as T;
      }

      // Check for factory
      if (_factories.containsKey(key)) {
        return _createFromFactory<T>(key, null);
      }

      return null;
    }
  }

  /// Require a dependency — alias for [find] that throws
  /// [ZenDependencyNotFoundException] if the type is not registered in this
  /// scope hierarchy.
  T require<T>({String? tag}) => find<T>(tag: tag);

  /// Check if a dependency exists (instance or lazy factory) in this scope hierarchy
  /// without instantiating any lazy factories.
  bool exists<T>({String? tag}) {
    if (_disposed) return false;
    if (existsInThisScope<T>(tag: tag)) return true;
    return parent?.exists<T>(tag: tag) ?? false;
  }

  /// Check if a dependency exists (instance or lazy factory) in this scope only,
  /// without triggering lazy factory instantiation.
  bool existsInThisScope<T>({String? tag}) {
    if (_disposed) return false;

    final key = _makeKey<T>(tag);
    if (_factories.containsKey(key)) return true;

    if (tag != null) {
      if (_taggedBindings[T]?.containsKey(tag) ?? false) return true;
      for (final tagMap in _taggedBindings.values) {
        final candidate = tagMap[tag];
        if (candidate != null && candidate is T) {
          return true;
        }
      }
      return false;
    }

    return _typeBindings.containsKey(T);
  }

  /// Find all instances of type [T] registered directly in this scope (non-recursive).
  List<T> findOwnOfType<T>() {
    if (_disposed) {
      return [];
    }

    final result = <T>[];
    final seen = <dynamic>{};

    // Check untagged exact binding first
    final typeInstance = _typeBindings[T];
    if (typeInstance != null &&
        typeInstance is T &&
        !seen.contains(typeInstance)) {
      result.add(typeInstance);
      seen.add(typeInstance);
    }

    // Check all type bindings for inheritance relationships
    for (final instance in _typeBindings.values) {
      if (instance is T && !seen.contains(instance)) {
        result.add(instance);
        seen.add(instance);
      }
    }

    // Check all tagged bindings for instances assignable to T
    for (final tagMap in _taggedBindings.values) {
      for (final instance in tagMap.values) {
        if (instance is T && !seen.contains(instance)) {
          result.add(instance);
          seen.add(instance);
        }
      }
    }

    return result;
  }

  /// Find all instances of a given type in this scope and child scopes
  List<T> findAllOfType<T>() {
    if (_disposed) {
      return [];
    }

    final result = findOwnOfType<T>();
    final seen = Set<dynamic>.from(result);

    // Also check child scopes
    for (final child in _childScopes) {
      final childResults = child.findAllOfType<T>();
      for (final childInstance in childResults) {
        if (!seen.contains(childInstance)) {
          result.add(childInstance);
          seen.add(childInstance);
        }
      }
    }

    return result;
  }

  //
  // DELETION METHODS
  //

  /// Delete a dependency by type and optional tag
  bool delete<T>({String? tag, bool force = false}) {
    if (_disposed) {
      return false;
    }

    final key = _getDependencyKey(T, tag);
    final factoryKey = _makeKey<T>(tag);

    // Check if permanent for exact (T, tag)
    if (_useCount.containsKey(key) && _useCount[key] == -1 && !force) {
      ZenLogger.logWarning(
          'Attempted to delete permanent dependency of type $T${tag != null ? ' with tag $tag' : ''}. Use force=true to override.');
      return false;
    }

    // Check if we have a factory registered
    if (_factories.containsKey(factoryKey)) {
      _factories.remove(factoryKey);
      _useCount.remove(key);
      container.notifyDependencyDeleted(this, T, tag: tag);
      return true;
    }

    dynamic instanceToDelete;
    dynamic trackingKeyToRemove = key;

    if (tag != null) {
      final exactMap = _taggedBindings[T];
      if (exactMap != null && exactMap.containsKey(tag)) {
        instanceToDelete = exactMap.remove(tag);
        if (exactMap.isEmpty) {
          _taggedBindings.remove(T);
        }
      } else {
        // Fallback: match subtype registered under a concrete type with this tag
        Type? matchedType;
        for (final entry in _taggedBindings.entries) {
          final candidate = entry.value[tag];
          if (candidate != null && candidate is T) {
            matchedType = entry.key;
            instanceToDelete = candidate;
            break;
          }
        }
        if (matchedType == null) {
          return false;
        }
        trackingKeyToRemove = _getDependencyKey(matchedType, tag);
        if (_useCount[trackingKeyToRemove] == -1 && !force) {
          ZenLogger.logWarning(
              'Attempted to delete permanent dependency of type $matchedType with tag $tag. Use force=true to override.');
          return false;
        }
        _taggedBindings[matchedType]?.remove(tag);
        if (_taggedBindings[matchedType]?.isEmpty ?? false) {
          _taggedBindings.remove(matchedType);
        }
      }
    } else {
      instanceToDelete = _typeBindings[T];
      if (instanceToDelete == null) {
        return false;
      }

      // Remove from type map
      _typeBindings.remove(T);
    }

    // Remove from use count tracking
    _useCount.remove(trackingKeyToRemove);

    if (instanceToDelete is ZenController && !instanceToDelete.isDisposed) {
      instanceToDelete.dispose();
    }

    container.notifyDependencyDeleted(this, T, tag: tag);

    ZenLogger.logDebug(
        'Deleted dependency $T${tag != null ? ' with tag $tag' : ''}');

    return true;
  }

  /// Delete a dependency by tag only (without knowing the type)
  bool deleteByTag(String tag, {bool force = false}) {
    if (_disposed) {
      return false;
    }

    final registeredTypes = List<Type>.from(_taggedBindings.keys);
    bool deletedAny = false;

    for (final registeredType in registeredTypes) {
      final tagMap = _taggedBindings[registeredType];
      if (tagMap == null || !tagMap.containsKey(tag)) continue;

      final key = _getDependencyKey(registeredType, tag);
      if (_useCount[key] == -1 && !force) {
        ZenLogger.logWarning(
            'Attempted to delete permanent dependency with tag $tag. Use force=true to override.');
        continue;
      }

      final instance = tagMap.remove(tag);
      if (tagMap.isEmpty) {
        _taggedBindings.remove(registeredType);
      }

      _useCount.remove(key);

      if (instance is ZenController && !instance.isDisposed) {
        instance.dispose();
      }

      container.notifyDependencyDeleted(this, registeredType, tag: tag);

      deletedAny = true;
    }

    return deletedAny;
  }

  /// Delete a dependency by runtime type only
  bool deleteByType(Type type, {bool force = false}) {
    if (_disposed) {
      return false;
    }

    final instance = _typeBindings[type];
    if (instance == null) {
      return false;
    }

    final key = _getDependencyKey(type, null);

    // Check if permanent
    if (_useCount.containsKey(key) && _useCount[key] == -1 && !force) {
      ZenLogger.logWarning(
          'Attempted to delete permanent dependency of type $type. Use force=true to override.');
      return false;
    }

    // Remove from type map
    _typeBindings.remove(type);

    // Remove from use count tracking
    _useCount.remove(key);

    if (instance is ZenController && !instance.isDisposed) {
      instance.dispose();
    }

    container.notifyDependencyDeleted(this, type);

    return true;
  }

  //
  // SCOPE MANAGEMENT
  //

  /// Create a child scope from this scope
  ///
  /// Child scopes automatically inherit dependencies from their parent
  /// and are automatically disposed when the parent is disposed.
  ZenScope createChild({String? name}) {
    final childName = name ?? 'Child-${++_idCounter}';

    // Create child scope with proper parent relationship
    // Parent tracking is automatic via constructor
    return ZenScope(name: childName, parent: this);
  }

  /// Register a function that will be called when this scope is disposed
  void registerDisposer(void Function() disposer) {
    if (isDisposed) {
      throw ZenDisposedScopeException(
        scopeName: name ?? 'UnnamedScope',
        operation: 'registerDisposer',
      );
    }

    _disposers.add(disposer);

    ZenLogger.logDebug('Registered disposer in scope: $name');
  }

  /// Dispose this scope and all its dependencies
  @mustCallSuper
  void dispose() {
    if (_disposed) {
      return;
    }

    ZenLogger.logDebug('Disposing scope: $name');

    // Run all registered disposers
    for (final disposer in _disposers) {
      try {
        disposer();
      } catch (e) {
        ZenLogger.logWarning('Error executing disposer in scope $name: $e');
      }
    }

    // Dispose all controllers (ZenService extends ZenController)
    for (final dep in _typeBindings.values) {
      if (dep is ZenController && !dep.isDisposed) {
        dep.dispose();
      }
    }

    for (final tagMap in _taggedBindings.values) {
      for (final dep in tagMap.values) {
        if (dep is ZenController && !dep.isDisposed) {
          dep.dispose();
        }
      }
    }

    // Dispose child scopes
    final childrenToDispose = List<ZenScope>.from(_childScopes);
    for (final child in childrenToDispose) {
      child.dispose();
    }

    // Clear all collections
    _typeBindings.clear();
    _taggedBindings.clear();
    _factories.clear();
    _childScopes.clear();
    _useCount.clear();
    _disposers.clear();

    // Remove this scope from parent's children and live registry
    parent?._childScopes.remove(this);
    _disposed = true;
    container.unregisterScope(this);
  }

  /// Clear all dependencies from this scope
  void clearAll({bool force = false}) {
    if (_disposed) {
      return;
    }

    // Clear type bindings
    final typeInstances = Map<Type, dynamic>.from(_typeBindings);
    for (final entry in typeInstances.entries) {
      final type = entry.key;
      final instance = entry.value;

      // Check permanence
      final key = _getDependencyKey(type, null);
      final isPermanent = _useCount[key] == -1;

      if (!isPermanent || force) {
        _typeBindings.remove(type);
        _useCount.remove(key);

        if (instance is ZenController && !instance.isDisposed) {
          try {
            instance.dispose();
          } catch (e) {
            ZenLogger.logError(
                'Error disposing controller during clearAll: $e');
          }
        }
      }
    }

    // Clear tagged bindings using their registered generic Type
    final registeredTypes = List<Type>.from(_taggedBindings.keys);
    for (final registeredType in registeredTypes) {
      final tagMap = _taggedBindings[registeredType];
      if (tagMap == null) continue;

      final entries = Map<String, dynamic>.from(tagMap);
      for (final entry in entries.entries) {
        final tag = entry.key;
        final instance = entry.value;

        final key = _getDependencyKey(registeredType, tag);
        final isPermanent = _useCount[key] == -1;

        if (!isPermanent || force) {
          tagMap.remove(tag);
          _useCount.remove(key);

          if (instance is ZenController && !instance.isDisposed) {
            try {
              instance.dispose();
            } catch (e) {
              ZenLogger.logError(
                  'Error disposing controller during clearAll: $e');
            }
          }
        }
      }

      if (tagMap.isEmpty) {
        _taggedBindings.remove(registeredType);
      }
    }

    // Clear factories using each factory's exact tracking key
    if (force) {
      for (final entry in _factories.values) {
        _useCount.remove(entry.trackingKey);
      }
      _factories.clear();
    } else {
      final factoriesToRemove = <String>[];
      for (final entry in _factories.entries) {
        final isPermanent = _useCount[entry.value.trackingKey] == -1;
        if (!isPermanent) {
          factoriesToRemove.add(entry.key);
          _useCount.remove(entry.value.trackingKey);
        }
      }

      for (final key in factoriesToRemove) {
        _factories.remove(key);
      }
    }

    ZenLogger.logDebug('Cleared all dependencies from scope: $name');
  }

  //
  // UTILITY METHODS (Kept minimal for core functionality)
  //

  /// Get all dependencies in this scope (for debugging)
  List<dynamic> getAllDependencies() {
    if (_disposed) {
      return [];
    }

    final dependencies = <dynamic>[];
    dependencies.addAll(_typeBindings.values);
    for (final tagMap in _taggedBindings.values) {
      dependencies.addAll(tagMap.values);
    }
    return dependencies;
  }

  /// Force complete reset of scope internal state (for rollback)
  void forceCompleteReset() {
    if (_disposed) {
      return; // Already disposed, nothing to reset
    }

    // Clear all dependency tracking maps
    _typeBindings.clear();
    _taggedBindings.clear();
    _factories.clear();
    _useCount.clear();

    // Don't clear _disposers as they might be needed for cleanup
    // Don't clear _childScopes as they are still valid

    ZenLogger.logDebug('Force reset scope: ${name ?? id}');
  }

  /// Get a tag for a specific instance if it exists
  String? getTagForInstance(dynamic instance) {
    if (_disposed) {
      return null;
    }

    for (final tagMap in _taggedBindings.values) {
      for (final entry in tagMap.entries) {
        if (identical(entry.value, instance)) {
          return entry.key;
        }
      }
    }

    return null;
  }

  /// Check if a dependency is permanent
  bool isPermanent({required Type type, String? tag}) {
    if (_disposed) {
      return false;
    }

    final key = _getDependencyKey(type, tag);
    return _useCount.containsKey(key) && _useCount[key] == -1;
  }

  /// Check if instance exists in this scope hierarchy
  bool containsInstance(dynamic instance) {
    if (_disposed) {
      return false;
    }

    // Check in type bindings
    if (_typeBindings.containsValue(instance)) {
      return true;
    }

    // Check in tagged bindings
    for (final tagMap in _taggedBindings.values) {
      if (tagMap.containsValue(instance)) {
        return true;
      }
    }

    // Check in child scopes
    for (final child in _childScopes) {
      if (child.containsInstance(instance)) {
        return true;
      }
    }

    return false;
  }

  //
  // INTERNAL HELPER METHODS
  //

  /// Auto-initialize ZenController instances
  void _initializeController(ZenController controller) {
    if (!controller.isInitialized) {
      ZenLogger.logDebug(
          'Auto-initializing ZenController: ${controller.runtimeType}');
      try {
        controller.onInit();
      } catch (_) {
        controller.restoreParentOnInitError();
        rethrow;
      }
    }
    if (!controller.isReady) {
      ZenLogger.logDebug(
          'Auto-readying ZenController: ${controller.runtimeType}');
      controller.onReady();
    }
  }

  /// Helper method to create a lookup key for type+tag
  String _makeKey<T>(String? tag) {
    return tag != null ? '${T.toString()}:$tag' : T.toString();
  }

  /// Create a dependency key for internal tracking
  dynamic _getDependencyKey(Type type, String? tag) {
    return tag != null ? '$type:$tag' : type;
  }

  /// Create instance from factory
  T _createFromFactory<T>(String key, String? tag) {
    final entry = _factories[key]!;
    final factory = entry.factory as T Function();
    final instance = factory();

    // Auto-initialize ZenController instances (ZenService extends ZenController)
    if (instance is ZenController) {
      instance.attachContainer(container);
      _initializeController(instance);
    }

    // Check if this is a singleton factory or always-new factory
    final trackingKey = entry.trackingKey;
    final isSingleton =
        _useCount[trackingKey] != -2; // -2 = factory (always new)

    // For singletons, store the instance and remove the factory
    if (isSingleton) {
      if (tag != null) {
        _taggedBindings.putIfAbsent(T, () => <String, dynamic>{})[tag] =
            instance;
      } else {
        _typeBindings[T] = instance;
      }

      // Remove the factory since we've created the instance
      _factories.remove(key);
    }

    container.notifyDependencyRegistered(this, T, instance, tag: tag);

    if (container.hasOverrides && !container.hasOverride<T>(tag: tag)) {
      container.checkSupertypeOverrideMismatch(T, instance, tag: tag);
    }

    ZenLogger.logDebug(
        'Created ${isSingleton ? 'lazy' : 'factory'} instance for $T${tag != null ? ' with tag $tag' : ''}');

    return instance;
  }

  @override
  String toString() {
    final taggedCount =
        _taggedBindings.values.fold<int>(0, (sum, map) => sum + map.length);
    return 'ZenScope{name: $name, id: $id, disposed: $_disposed, '
        'dependencies: ${_typeBindings.length + taggedCount}, '
        'lazy dependencies: ${_factories.length}, '
        'children: ${_childScopes.length}}';
  }
}

/// Internal registration hooks for [ZenScope], used by `ZenOverride`.
/// Hidden from public barrel exports (`zenify.dart` and `core.dart`).
extension ZenScopeInternal on ZenScope {
  /// Register a dependency directly without consulting container overrides.
  T putDirect<T>(T instance, {String? tag, bool? isPermanent}) =>
      _putDirect<T>(instance, tag: tag, isPermanent: isPermanent);

  /// Register a lazy factory directly without consulting container overrides.
  void putLazyDirect<T>(
    T Function() factory, {
    String? tag,
    bool isPermanent = false,
    bool alwaysNew = false,
  }) =>
      _putLazyDirect<T>(
        factory,
        tag: tag,
        isPermanent: isPermanent,
        alwaysNew: alwaysNew,
      );
}
