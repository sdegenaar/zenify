// lib/reactive/extensions/rx_set_extensions.dart
import '../core/rx_value.dart';
import '../core/rx_tracking.dart';

/// Reactive set extensions
extension RxSetExtensions<T> on Rx<Set<T>> {
  // ============================================================================
  // PRIMARY MUTATION METHODS (direct, allocation-free hot paths)
  // ============================================================================

  /// Add item
  bool add(T item) {
    final newSet = Set<T>.from(value);
    final added = newSet.add(item);
    if (added) value = newSet;
    return added;
  }

  /// Remove item
  bool remove(Object? item) {
    final newSet = Set<T>.from(value);
    final removed = newSet.remove(item);
    if (removed) value = newSet;
    return removed;
  }

  /// Clear set
  void clear() {
    if (value.isNotEmpty) {
      value = <T>{};
    }
  }

  /// Add all items
  void addAll(Iterable<T> elements) {
    final newSet = Set<T>.from(value);
    final sizeBefore = newSet.length;
    newSet.addAll(elements);
    if (sizeBefore != newSet.length) value = newSet;
  }

  /// Remove all items
  void removeAll(Iterable<Object?> elements) {
    final newSet = Set<T>.from(value);
    final sizeBefore = newSet.length;
    newSet.removeAll(elements);
    if (sizeBefore != newSet.length) value = newSet;
  }

  /// Remove where
  void removeWhere(bool Function(T) test) {
    final newSet = Set<T>.from(value);
    final sizeBefore = newSet.length;
    newSet.removeWhere(test);
    if (sizeBefore != newSet.length) value = newSet;
  }

  /// Retain where
  void retainWhere(bool Function(T) test) {
    final newSet = Set<T>.from(value);
    final sizeBefore = newSet.length;
    newSet.retainWhere(test);
    if (sizeBefore != newSet.length) value = newSet;
  }

  // ============================================================================
  // SAFE QUERY OPERATIONS
  // ============================================================================

  bool contains(Object? element) {
    RxTracking.track(this);
    return value.contains(element);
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

  // Safe set operations
  Set<T> intersection(Set<Object?> other) {
    RxTracking.track(this);
    return value.intersection(other);
  }

  Set<T> union(Set<T> other) {
    RxTracking.track(this);
    return value.union(other);
  }

  Set<T> difference(Set<Object?> other) {
    RxTracking.track(this);
    return value.difference(other);
  }

  // Safe functional operations
  void forEach(void Function(T) action) {
    RxTracking.track(this);
    value.forEach(action);
  }

  Iterable<R> map<R>(R Function(T) f) {
    RxTracking.track(this);
    return value.map(f);
  }

  Iterable<T> where(bool Function(T) test) {
    RxTracking.track(this);
    return value.where(test);
  }

  bool any(bool Function(T) test) {
    RxTracking.track(this);
    return value.any(test);
  }

  bool every(bool Function(T) test) {
    RxTracking.track(this);
    return value.every(test);
  }

  // Safe nullable access
  T? get firstOrNull => value.isEmpty ? null : value.first;
  T? get lastOrNull => value.isEmpty ? null : value.last;
  T? get singleOrNull => value.length == 1 ? value.single : null;

  // Safe conversions
  List<T> toList({bool growable = true}) {
    RxTracking.track(this);
    return value.toList(growable: growable);
  }

  Set<T> toSet() {
    RxTracking.track(this);
    return value.toSet();
  }

  String join([String separator = '']) {
    RxTracking.track(this);
    return value.join(separator);
  }
}
