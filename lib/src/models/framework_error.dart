/// Structured representation of a Flutter framework error ('Flutter.Error' extension event).
final class FlutterFrameworkError {
  /// Creates a new [FlutterFrameworkError] container.
  const FlutterFrameworkError({
    required this.errorDescription,
    required this.timestamp,
    this.library,
    this.exceptionClass,
    this.stackTrace,
  });

  /// Parses a [FlutterFrameworkError] from extension event payload data.
  factory FlutterFrameworkError.fromExtensionData(
    Map<String, dynamic> data, {
    int? eventTimestamp,
  }) {
    final rawDesc =
        data['renderedErrorText'] ??
        data['description'] ??
        data['summary'] ??
        data['error'];
    final description = (rawDesc is String && rawDesc.trim().isNotEmpty)
        ? rawDesc.trim()
        : 'Unknown Flutter framework error';

    final library = data['library'] as String?;
    final exceptionClass = (data['className'] ?? data['exception']) as String?;
    final stack =
        (data['stack'] ?? data['stackTrace'] ?? data['stackFilter']) as String?;

    final timestamp = eventTimestamp != null
        ? DateTime.fromMillisecondsSinceEpoch(eventTimestamp)
        : DateTime.now();

    return FlutterFrameworkError(
      errorDescription: description,
      timestamp: timestamp,
      library: (library != null && library.isNotEmpty) ? library : null,
      exceptionClass: (exceptionClass != null && exceptionClass.isNotEmpty)
          ? exceptionClass
          : null,
      stackTrace: (stack != null && stack.isNotEmpty) ? stack : null,
    );
  }

  /// The formatted or rendered error description.
  final String errorDescription;

  /// The Flutter framework library where the error originated (e.g. 'rendering library').
  final String? library;

  /// The Dart exception class name (e.g. 'FlutterError').
  final String? exceptionClass;

  /// The formatted stack trace of the failure.
  final String? stackTrace;

  /// The timestamp when the error occurred.
  final DateTime timestamp;

  /// Converts the framework error into a JSON-compatible map.
  Map<String, dynamic> toMap() {
    return {
      'error_description': errorDescription,
      'timestamp': timestamp.toIso8601String(),
      if (library != null) 'library': library,
      if (exceptionClass != null) 'exception_class': exceptionClass,
      if (stackTrace != null) 'stack_trace': stackTrace,
    };
  }

  @override
  String toString() =>
      'FlutterFrameworkError(library: $library, class: $exceptionClass, desc: $errorDescription)';
}
