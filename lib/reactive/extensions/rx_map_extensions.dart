// lib/reactive/extensions/rx_map_extensions.dart
// ignore_for_file: deprecated_member_use_from_same_package
import '../core/rx_value.dart';
import '../core/rx_tracking.dart';
import '../core/rx_error_handling.dart';

const _kTryDeprecated =
    'Use primary RxMap methods with standard Dart try/catch instead. '
    'Will be removed in v3.0.0.';

/// Reactive map extensions
extension RxMapExtensions<K, V> on Rx<Map<K, V>> {
  // ============================================================================
  // TRY* METHODS (Deprecated — removed in v3.0.0)
  // ============================================================================

  /// Set key-value with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> trySetKey(K key, V val) {
    return RxResult.tryExecute(() {
      final newMap = Map<K, V>.from(value);
      newMap[key] = val;
      value = newMap;
    }, 'set map key');
  }

  /// Remove key with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<V?> tryRemoveKey(Object? key) {
    return RxResult.tryExecute(() {
      final newMap = Map<K, V>.from(value);
      final hadKey = newMap.containsKey(key);
      final removed = newMap.remove(key);
      if (hadKey) value = newMap;
      return removed;
    }, 'remove map key');
  }

  /// Clear map with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryClear() {
    return RxResult.tryExecute(() {
      if (value.isNotEmpty) {
        value = <K, V>{};
      }
    }, 'clear map');
  }

  /// Add all entries with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryAddAll(Map<K, V> other) {
    return RxResult.tryExecute(() {
      if (other.isEmpty) return;
      final newMap = Map<K, V>.from(value);
      newMap.addAll(other);
      value = newMap;
    }, 'add all entries to map');
  }

  /// Add entries with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryAddEntries(Iterable<MapEntry<K, V>> newEntries) {
    return RxResult.tryExecute(() {
      final newMap = Map<K, V>.from(value);
      newMap.addEntries(newEntries);
      value = newMap;
    }, 'add entries to map');
  }

  /// Put if absent with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<V> tryPutIfAbsent(K key, V Function() ifAbsent) {
    return RxResult.tryExecute(() {
      final newMap = Map<K, V>.from(value);
      final sizeBefore = newMap.length;
      final result = newMap.putIfAbsent(key, ifAbsent);
      if (sizeBefore != newMap.length) value = newMap;
      return result;
    }, 'put if absent in map');
  }

  /// Remove where with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryRemoveWhere(bool Function(K key, V value) predicate) {
    return RxResult.tryExecute(() {
      final newMap = Map<K, V>.from(value);
      final sizeBefore = newMap.length;
      newMap.removeWhere(predicate);
      if (sizeBefore != newMap.length) value = newMap;
    }, 'remove where from map');
  }

  /// Update value with error handling
  @Deprecated('Use updateKey(key, updater, ifAbsent: ...) instead. '
      'Will be removed in v3.0.0.')
  RxResult<V> tryUpdate(K key, V Function(V value) update,
      {V Function()? ifAbsent}) {
    return RxResult.tryExecute(() {
      final newMap = Map<K, V>.from(value);
      final result = newMap.update(key, update, ifAbsent: ifAbsent);
      value = newMap;
      return result;
    }, 'update map value');
  }

  /// Update all values with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryUpdateAll(V Function(K key, V value) update) {
    return RxResult.tryExecute(() {
      final newMap = Map<K, V>.from(value);
      newMap.updateAll(update);
      value = newMap;
    }, 'update all map values');
  }

  /// Safe key access with error handling
  @Deprecated('Use operator [] or keyOr(key, fallback) instead. '
      'Will be removed in v3.0.0.')
  RxResult<V> tryGetKey(K key) {
    return RxResult.tryExecute(() {
      final val = value[key];
      if (val == null && !value.containsKey(key)) {
        throw RxException('Key not found: $key');
      }
      return val as V;
    }, 'get map key');
  }

  // ============================================================================
  // PRIMARY MUTATION METHODS (direct, allocation-free hot paths)
  // ============================================================================

  /// Set key-value
  void operator []=(K key, V val) {
    final newMap = Map<K, V>.from(value);
    newMap[key] = val;
    value = newMap;
  }

  /// Remove key
  V? remove(Object? key) {
    final newMap = Map<K, V>.from(value);
    final hadKey = newMap.containsKey(key);
    final removed = newMap.remove(key);
    if (hadKey) value = newMap;
    return removed;
  }

  /// Clear map
  void clear() {
    if (value.isNotEmpty) {
      value = <K, V>{};
    }
  }

  /// Add all entries
  void addAll(Map<K, V> other) {
    if (other.isEmpty) return;
    final newMap = Map<K, V>.from(value);
    newMap.addAll(other);
    value = newMap;
  }

  /// Add entries
  void addEntries(Iterable<MapEntry<K, V>> newEntries) {
    final newMap = Map<K, V>.from(value);
    newMap.addEntries(newEntries);
    value = newMap;
  }

  /// Put if absent
  V putIfAbsent(K key, V Function() ifAbsent) {
    final newMap = Map<K, V>.from(value);
    final sizeBefore = newMap.length;
    final result = newMap.putIfAbsent(key, ifAbsent);
    if (sizeBefore != newMap.length) value = newMap;
    return result;
  }

  /// Remove where
  void removeWhere(bool Function(K key, V value) predicate) {
    final newMap = Map<K, V>.from(value);
    final sizeBefore = newMap.length;
    newMap.removeWhere(predicate);
    if (sizeBefore != newMap.length) value = newMap;
  }

  /// Update value for [key] (named `updateKey` to avoid shadowing `Rx.update`)
  V updateKey(K key, V Function(V value) updater, {V Function()? ifAbsent}) {
    final newMap = Map<K, V>.from(value);
    final result = newMap.update(key, updater, ifAbsent: ifAbsent);
    value = newMap;
    return result;
  }

  /// Update all values
  void updateAll(V Function(K key, V value) update) {
    final newMap = Map<K, V>.from(value);
    newMap.updateAll(update);
    value = newMap;
  }

  // ============================================================================
  // SAFE ACCESS OPERATIONS
  // ============================================================================

  /// Safe access operations
  V? operator [](Object? key) {
    RxTracking.track(this);
    return value[key];
  }

  /// Safe key access with fallback
  V keyOr(K key, V fallback) {
    RxTracking.track(this);
    return value[key] ?? fallback;
  }

  bool containsKey(Object? key) {
    RxTracking.track(this);
    return value.containsKey(key);
  }

  bool containsValue(Object? val) {
    RxTracking.track(this);
    return value.containsValue(val);
  }

  Iterable<K> get keys {
    RxTracking.track(this);
    return value.keys;
  }

  Iterable<V> get values {
    RxTracking.track(this);
    return value.values;
  }

  Iterable<MapEntry<K, V>> get entries {
    RxTracking.track(this);
    return value.entries;
  }

  int get length {
    RxTracking.track(this);
    return value.length;
  }

  bool get isEmpty {
    RxTracking.track(this);
    return value.isEmpty;
  }

  bool get isNotEmpty {
    RxTracking.track(this);
    return value.isNotEmpty;
  }

  // Safe functional operations
  void forEach(void Function(K key, V value) action) {
    RxTracking.track(this);
    value.forEach(action);
  }

  Map<K2, V2> map<K2, V2>(MapEntry<K2, V2> Function(K key, V value) f) {
    RxTracking.track(this);
    return value.map(f);
  }

  Map<RK, RV> cast<RK, RV>() {
    RxTracking.track(this);
    return value.cast<RK, RV>();
  }
}
