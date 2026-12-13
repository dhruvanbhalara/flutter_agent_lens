import 'package:flutter_agent_lens/src/models/framework_error.dart';
import 'package:test/test.dart';

void main() {
  group('FlutterFrameworkError Model Tests', () {
    test('parses full extension data correctly', () {
      final data = {
        'renderedErrorText':
            'A RenderFlex overflowed by 42 pixels on the bottom.',
        'description': 'RenderFlex overflowed',
        'library': 'rendering library',
        'className': 'FlutterError',
        'stack':
            '#0 RenderFlex.performLayout (package:flutter/src/rendering/flex.dart:100:5)',
      };
      final error = FlutterFrameworkError.fromExtensionData(
        data,
        eventTimestamp: 1700000000000,
      );

      expect(
        error.errorDescription,
        equals('A RenderFlex overflowed by 42 pixels on the bottom.'),
      );
      expect(error.library, equals('rendering library'));
      expect(error.exceptionClass, equals('FlutterError'));
      expect(error.stackTrace, contains('RenderFlex.performLayout'));
      expect(error.timestamp.millisecondsSinceEpoch, equals(1700000000000));

      final map = error.toMap();
      expect(
        map['error_description'],
        equals('A RenderFlex overflowed by 42 pixels on the bottom.'),
      );
      expect(map['library'], equals('rendering library'));
      expect(map['exception_class'], equals('FlutterError'));
      expect(map['stack_trace'], contains('RenderFlex.performLayout'));
      expect(map['timestamp'], isNotNull);
    });

    test('handles missing or null fields defensively', () {
      final error = FlutterFrameworkError.fromExtensionData(const {});
      expect(error.errorDescription, equals('Unknown Flutter framework error'));
      expect(error.library, isNull);
      expect(error.exceptionClass, isNull);
      expect(error.stackTrace, isNull);
      expect(error.timestamp, isNotNull);
    });
  });
}
