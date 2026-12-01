// lib/reactive/extensions/rx_type_extensions.dart
// ignore_for_file: deprecated_member_use_from_same_package
import '../../core/zen_logger.dart';
import '../core/rx_value.dart';
import '../core/rx_tracking.dart';
import '../core/rx_error_handling.dart';

const _kTryDeprecated =
    'Use primary Rx methods with standard Dart try/catch instead. '
    'Will be removed in v3.0.0.';

// ============================================================================
// NUMERIC EXTENSIONS
// ============================================================================

/// Extensions for reactive integers
extension RxIntExtensions on Rx<int> {
  // ============================================================================
  // TRY* METHODS (Deprecated — removed in v3.0.0)
  // ============================================================================

  /// Increment with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryIncrement([int step = 1]) {
    return RxResult.tryExecute(() {
      value = value + step;
    }, 'increment by $step');
  }

  /// Decrement with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryDecrement([int step = 1]) {
    return RxResult.tryExecute(() {
      value = value - step;
    }, 'decrement by $step');
  }

  /// Multiply with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryMultiply(num factor) {
    return RxResult.tryExecute(() {
      value = (value * factor).round();
    }, 'multiply by $factor');
  }

  /// Divide with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryDivide(num divisor) {
    return RxResult.tryExecute(() {
      if (divisor == 0) {
        throw const RxException('Division by zero');
      }
      value = (value / divisor).round();
    }, 'divide by $divisor');
  }

  /// Modulo with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryModulo(int divisor) {
    return RxResult.tryExecute(() {
      if (divisor == 0) {
        throw const RxException('Modulo by zero');
      }
      value = value % divisor;
    }, 'modulo by $divisor');
  }

  /// Power with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryPower(int exponent) {
    return RxResult.tryExecute(() {
      if (exponent < 0) {
        throw const RxException('Negative exponent not supported for integers');
      }
      var result = 1;
      for (var i = 0; i < exponent; i++) {
        result *= value;
      }
      value = result;
    }, 'raise to power $exponent');
  }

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
  // TRY* METHODS (Deprecated — removed in v3.0.0)
  // ============================================================================

  /// Increment with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryIncrement([double step = 1.0]) {
    return RxResult.tryExecute(() {
      value = value + step;
    }, 'increment by $step');
  }

  /// Decrement with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryDecrement([double step = 1.0]) {
    return RxResult.tryExecute(() {
      value = value - step;
    }, 'decrement by $step');
  }

  /// Multiply with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryMultiply(num factor) {
    return RxResult.tryExecute(() {
      value = value * factor;
    }, 'multiply by $factor');
  }

  /// Divide with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryDivide(num divisor) {
    return RxResult.tryExecute(() {
      if (divisor == 0) {
        throw const RxException('Division by zero');
      }
      value = value / divisor;
    }, 'divide by $divisor');
  }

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
  // TRY* METHODS (Deprecated — removed in v3.0.0)
  // ============================================================================

  /// Toggle with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryToggle() {
    return RxResult.tryExecute(() {
      value = !value;
    }, 'toggle boolean');
  }

  /// Set to true with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> trySetTrue() {
    return RxResult.tryExecute(() {
      value = true;
    }, 'set to true');
  }

  /// Set to false with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> trySetFalse() {
    return RxResult.tryExecute(() {
      value = false;
    }, 'set to false');
  }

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
  // TRY* METHODS (Deprecated — removed in v3.0.0)
  // ============================================================================

  /// Append text with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryAppend(String text) {
    return RxResult.tryExecute(() {
      value = value + text;
    }, 'append text');
  }

  /// Prepend text with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryPrepend(String text) {
    return RxResult.tryExecute(() {
      value = text + value;
    }, 'prepend text');
  }

  /// Clear with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryClear() {
    return RxResult.tryExecute(() {
      value = '';
    }, 'clear string');
  }

  /// Convert to uppercase with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryToUpperCase() {
    return RxResult.tryExecute(() {
      value = value.toUpperCase();
    }, 'convert to uppercase');
  }

  /// Convert to lowercase with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryToLowerCase() {
    return RxResult.tryExecute(() {
      value = value.toLowerCase();
    }, 'convert to lowercase');
  }

  /// Trim with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryTrim() {
    return RxResult.tryExecute(() {
      value = value.trim();
    }, 'trim string');
  }

  /// Replace with error handling
  @Deprecated(_kTryDeprecated)
  RxResult<void> tryReplace(Pattern from, String replace) {
    return RxResult.tryExecute(() {
      value = value.replaceAll(from, replace);
    }, 'replace in string');
  }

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
