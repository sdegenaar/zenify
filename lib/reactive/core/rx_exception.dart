// lib/reactive/core/rx_exception.dart

/// Exception thrown when reactive value operations fail.
class RxException implements Exception {
  final String message;
  final Object? originalError;
  final StackTrace? stackTrace;
  final DateTime? timestamp;

  const RxException(
    this.message, {
    this.originalError,
    this.stackTrace,
    this.timestamp,
  });

  factory RxException.withTimestamp(
    String message, {
    Object? originalError,
    StackTrace? stackTrace,
  }) {
    return RxException(
      message,
      originalError: originalError,
      stackTrace: stackTrace,
      timestamp: DateTime.now(),
    );
  }

  @override
  String toString() {
    final buffer = StringBuffer('RxException: $message');
    if (originalError != null) {
      buffer.write('\nCaused by: $originalError');
    }
    if (timestamp != null) {
      buffer.write('\nAt: ${timestamp!.toIso8601String()}');
    }
    return buffer.toString();
  }
}
