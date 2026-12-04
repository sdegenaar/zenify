// lib/reactive/extensions/rx_map_extensions.dart
import '../core/rx_value.dart';
import '../core/rx_tracking.dart';

/// Reactive map extensions
extension RxMapExtensions<K, V> on Rx<Map<K, V>> {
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
