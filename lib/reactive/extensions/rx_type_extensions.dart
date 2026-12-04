// lib/reactive/extensions/rx_type_extensions.dart
import '../../core/zen_logger.dart';
import '../core/rx_value.dart';
import '../core/rx_tracking.dart';

// ============================================================================
// NUMERIC EXTENSIONS
// ============================================================================

/// Extensions for reactive integers
extension RxIntExtensions on Rx<int> {
  // ============================================================================
  // PRIMARY MUTATION METHODS (direct, allocation-free hot paths)
  // ============================================================================

  /// Increment
  void increment([int step = 1]) {
    value = value + step;
  }

  /// Decrement
  void decrement([int step = 1]) {
    value = value - step;
  }

  /// Multiply
  void multiply(num factor) {
    value = (value * factor).round();
  }

  /// Divide
  void divide(num divisor) {
    if (divisor == 0) {
      ZenLogger.logError('RxInt: Division by zero');
      return;
    }
    value = (value / divisor).round();
  }

  /// Modulo
  void modulo(int divisor) {
    if (divisor == 0) {
      ZenLogger.logError('RxInt: Modulo by zero');
      return;
    }
    value = value % divisor;
  }

  /// Power
  void power(int exponent) {
    if (exponent < 0) {
      ZenLogger.logError('RxInt: Negative exponent not supported for integers');
      return;
    }
    var result = 1;
    for (var i = 0; i < exponent; i++) {
      result *= value;
    }
    value = result;
  }

  // ============================================================================
  // SAFE GETTERS (with tracking)
  // ============================================================================

  /// Check if number is even
  bool get isEven {
    RxTracking.track(this);
    return value.isEven;
  }

  /// Check if number is odd
  bool get isOdd {
    RxTracking.track(this);
    return value.isOdd;
  }

  /// Check if number is negative
  bool get isNegative {
    RxTracking.track(this);
    return value.isNegative;
  }

  /// Get absolute value
  int get abs {
    RxTracking.track(this);
    return value.abs();
  }

  /// Get sign (-1, 0, or 1)
  int get sign {
    RxTracking.track(this);
    return value.sign;
  }
}

/// Extensions for reactive doubles
extension RxDoubleExtensions on Rx<double> {
  // ============================================================================
  // PRIMARY MUTATION METHODS (direct, allocation-free hot paths)
  // ============================================================================

  /// Increment
  void increment([double step = 1.0]) {
    value = value + step;
  }

  /// Decrement
  void decrement([double step = 1.0]) {
    value = value - step;
  }

  /// Multiply
  void multiply(num factor) {
    value = value * factor;
  }

  /// Divide
  void divide(num divisor) {
    if (divisor == 0) {
      ZenLogger.logError('RxDouble: Division by zero');
      return;
    }
    value = value / divisor;
  }

  // ============================================================================
  // SAFE GETTERS (with tracking)
  // ============================================================================

  /// Check if number is negative
  bool get isNegative {
    RxTracking.track(this);
    return value.isNegative;
  }

  /// Get absolute value
  double get abs {
    RxTracking.track(this);
    return value.abs();
  }

  /// Get sign (-1.0, 0.0, or 1.0) - NOTE: double.sign returns double!
  double get sign {
    RxTracking.track(this);
    return value.sign;
  }

  /// Check if number is finite
  bool get isFinite {
    RxTracking.track(this);
    return value.isFinite;
  }

  /// Check if number is infinite
  bool get isInfinite {
    RxTracking.track(this);
    return value.isInfinite;
  }

  /// Check if number is NaN
  bool get isNaN {
    RxTracking.track(this);
    return value.isNaN;
  }

  /// Round to nearest integer
  void round() {
    value = value.roundToDouble();
  }

  /// Floor to integer
  void floor() {
    value = value.floorToDouble();
  }

  /// Ceiling to integer
  void ceil() {
    value = value.ceilToDouble();
  }

  /// Truncate to integer
  void truncate() {
    value = value.truncateToDouble();
  }
}

// ============================================================================
// BOOLEAN EXTENSIONS
// ============================================================================

/// Extensions for reactive booleans
extension RxBoolExtensions on Rx<bool> {
  // ============================================================================
  // PRIMARY MUTATION METHODS (direct, allocation-free hot paths)
  // ============================================================================

  /// Toggle
  void toggle() {
    value = !value;
  }

  /// Set to true
  void setTrue() {
    value = true;
  }

  /// Set to false
  void setFalse() {
    value = false;
  }

  /// Check if boolean is true (with reactive tracking)
  bool get isTrue {
    RxTracking.track(this);
    return value;
  }

  /// Check if boolean is false (with reactive tracking)
  bool get isFalse {
    RxTracking.track(this);
    return !value;
  }
}

// ============================================================================
// STRING EXTENSIONS
// ============================================================================

/// Extensions for reactive strings
extension RxStringExtensions on Rx<String> {
  // ============================================================================
  // PRIMARY MUTATION METHODS (direct, allocation-free hot paths)
  // ============================================================================

  /// Append text
  void append(String text) {
    value = value + text;
  }

  /// Prepend text
  void prepend(String text) {
    value = text + value;
  }

  /// Clear
  void clear() {
    value = '';
  }

  /// Convert to uppercase
  void toUpperCase() {
    value = value.toUpperCase();
  }

  /// Convert to lowercase
  void toLowerCase() {
    value = value.toLowerCase();
  }

  /// Trim
  void trim() {
    value = value.trim();
  }

  /// Replace
  void replace(Pattern from, String replacement) {
    value = value.replaceAll(from, replacement);
  }

  // ============================================================================
  // SAFE GETTERS (with tracking)
  // ============================================================================

  /// Get string length
  int get length {
    RxTracking.track(this);
    return value.length;
  }

  /// Check if string is empty
  bool get isEmpty {
    RxTracking.track(this);
    return value.isEmpty;
  }

  /// Check if string is not empty
  bool get isNotEmpty {
    RxTracking.track(this);
    return value.isNotEmpty;
  }

  /// Check if string contains substring
  bool contains(Pattern other) {
    RxTracking.track(this);
    return value.contains(other);
  }

  /// Check if string starts with prefix
  bool startsWith(Pattern pattern) {
    RxTracking.track(this);
    return value.startsWith(pattern);
  }

  /// Check if string ends with suffix
  bool endsWith(String other) {
    RxTracking.track(this);
    return value.endsWith(other);
  }

  /// Get index of substring
  int indexOf(Pattern pattern, [int start = 0]) {
    RxTracking.track(this);
    return value.indexOf(pattern, start);
  }

  /// Get last index of substring
  int lastIndexOf(Pattern pattern, [int? start]) {
    RxTracking.track(this);
    return value.lastIndexOf(pattern, start);
  }

  /// Get substring
  String substring(int startIndex, [int? endIndex]) {
    RxTracking.track(this);
    return value.substring(startIndex, endIndex);
  }

  /// Split string
  List<String> split(Pattern pattern) {
    RxTracking.track(this);
    return value.split(pattern);
  }
}
