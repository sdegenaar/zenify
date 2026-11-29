// lib/reactive/rx_transformations.dart
import '../core/rx_value.dart';
import '../computed/rx_computed.dart';

/// Transformation extensions for reactive values
extension RxTransformations<T> on Rx<T> {
  /// Transform this reactive value to another type
  RxComputed<R> transform<R>(R Function(T) mapper) {
    return computed(() => mapper(value));
  }

  /// Filter values based on a predicate
  RxComputed<T?> filter(bool Function(T) predicate) {
    return computed(() => predicate(value) ? value : null);
  }

  /// Create a reactive value that only updates when the mapped value changes
  RxComputed<R> distinctMap<R>(R Function(T) mapper) {
    R? lastMapped;
    return computed(() {
      final newMapped = mapper(value);
      if (lastMapped != newMapped) {
        lastMapped = newMapped;
      }
      return lastMapped as R;
    });
  }

  /// Combine with another reactive value
  RxComputed<R> combineLatest<U, R>(Rx<U> other, R Function(T, U) combiner) {
    return computed(() => combiner(value, other.value));
  }

  /// Switch to a new reactive value based on current value
  RxComputed<R> switchMap<R>(RxComputed<R> Function(T) mapper) {
    RxComputed<R>? currentMapped;
    final result = computed(() {
      final newMapped = mapper(value);
      if (currentMapped != newMapped) {
        currentMapped?.dispose();
        currentMapped = newMapped;
      }
      return currentMapped!.value;
    });
    result.addDisposer(() {
      currentMapped?.dispose();
      currentMapped = null;
    });
    return result;
  }

  /// Take the first n values, returns null once exhausted.
  /// Always accesses [value] so dependency tracking is maintained,
  /// ensuring re-evaluation when the source changes.
  RxComputed<T?> take(int count) {
    int taken = 0;
    return computed(() {
      final current = value; // Always access to maintain dependency tracking
      if (taken < count) {
        taken++;
        return current;
      }
      return null;
    });
  }

  /// Skip the first n values, returns null until exhausted.
  /// Always accesses [value] so dependency tracking is maintained,
  /// fixing a bug where the computed became permanently dead during the skip
  /// phase (since it never accessed [value] and thus tracked no dependencies).
  RxComputed<T?> skip(int count) {
    int skipped = 0;
    return computed(() {
      final current = value; // Always access to maintain dependency tracking
      if (skipped < count) {
        skipped++;
        return null;
      }
      return current;
    });
  }

  /// Convert to nullable type
  RxComputed<T?> asNullable() {
    return computed(() => value as T?);
  }
}

/// Extensions for nullable reactive values
extension RxNullableTransformations<T> on Rx<T?> {
  /// Provide a default value for null
  RxComputed<T> withDefault(T defaultValue) {
    return computed(() => value ?? defaultValue);
  }

  /// Filter out null values, retaining the last non-null value when source becomes null.
  RxComputed<T?> whereNotNull() {
    T? lastNonNull;
    return computed(() {
      final current = value;
      if (current != null) {
        lastNonNull = current;
      }
      return lastNonNull;
    });
  }

  /// Map only non-null values
  RxComputed<R?> mapNotNull<R>(R Function(T) mapper) {
    return computed(() {
      final val = value;
      return val != null ? mapper(val) : null;
    });
  }
}

/// Collection transformation extensions
extension RxListTransformations<T> on Rx<List<T>> {
  /// Get list length as reactive value
  RxComputed<int> get rxLength => computed(() => value.length);

  /// Check if list is empty
  RxComputed<bool> get rxIsEmpty => computed(() => value.isEmpty);

  /// Get first element (or null)
  RxComputed<T?> get rxFirst => // coverage:ignore-line
      computed(
          () => value.isNotEmpty ? value.first : null); // coverage:ignore-line

  /// Get last element (or null)
  RxComputed<T?> get rxLast => // coverage:ignore-line
      computed(
          () => value.isNotEmpty ? value.last : null); // coverage:ignore-line

  /// Filter list reactively
  RxComputed<List<T>> whereList(bool Function(T) predicate) {
    return computed(() => value.where(predicate).toList());
  }

  /// Map list reactively
  RxComputed<List<R>> mapList<R>(R Function(T) mapper) {
    return computed(() => value.map(mapper).toList());
  }

  /// Sort list reactively
  RxComputed<List<T>> sortedBy<R extends Comparable>(
      R Function(T) keySelector) {
    return computed(() {
      final list = List<T>.from(value);
      list.sort((a, b) => keySelector(a).compareTo(keySelector(b)));
      return list;
    });
  }
}
