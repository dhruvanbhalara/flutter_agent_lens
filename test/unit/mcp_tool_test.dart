import 'package:flutter_agent_lens/src/enums/exception_pause_mode.dart';
import 'package:flutter_agent_lens/src/enums/flutter_debug_flag.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/enums/network_sort_by.dart';
import 'package:flutter_agent_lens/src/enums/screenshot_types.dart';
import 'package:flutter_agent_lens/src/enums/target_platform.dart';
import 'package:test/test.dart';

void main() {
  group('McpTool Enum Tests', () {
    test('fromName returns correct enum or null', () {
      expect(McpTool.fromName('connection'), equals(McpTool.connection));
      expect(McpTool.fromName('memory'), equals(McpTool.memory));
      expect(McpTool.fromName('resolve_uri'), equals(McpTool.resolveUri));
      expect(McpTool.fromName('non_existent'), isNull);
    });

    test('requiresConnection validation', () {
      expect(McpTool.connection.requiresConnection, isFalse);
      expect(McpTool.discoverApps.requiresConnection, isFalse);
      expect(McpTool.memory.requiresConnection, isTrue);
      expect(McpTool.resolveUri.requiresConnection, isTrue);
    });

    test('McpTool.isolate has expected name and requiresConnection true', () {
      expect(McpTool.isolate.name, equals('isolate'));
      expect(McpTool.isolate.requiresConnection, isTrue);
      expect(McpTool.fromName('isolate'), equals(McpTool.isolate));
    });
  });

  group('FlutterDebugFlag Enum Tests', () {
    test('fromString parsed successfully', () {
      expect(
        FlutterDebugFlag.fromString('debugPaintSizeEnabled'),
        equals(FlutterDebugFlag.debugPaint),
      );
      expect(
        FlutterDebugFlag.fromString('repaintRainbow'),
        equals(FlutterDebugFlag.repaintRainbow),
      );
      expect(
        FlutterDebugFlag.fromString('timeDilation'),
        equals(FlutterDebugFlag.timeDilation),
      );
      expect(FlutterDebugFlag.fromString('unknownFlag'), isNull);

      // Additional lookup coverage
      expect(
        FlutterDebugFlag.fromString('debugpaint'),
        equals(FlutterDebugFlag.debugPaint),
      );
      expect(
        FlutterDebugFlag.fromString('DEBUGPaintSizeENABLED'),
        equals(FlutterDebugFlag.debugPaint),
      );
      expect(
        FlutterDebugFlag.fromString('debugPaintBaselines'),
        equals(FlutterDebugFlag.debugPaintBaselines),
      );
      expect(
        FlutterDebugFlag.fromString('debugrepaintrainbowenabled'),
        equals(FlutterDebugFlag.repaintRainbow),
      );
      expect(
        FlutterDebugFlag.fromString('debuginvertoversizedimages'),
        equals(FlutterDebugFlag.invertOversizedImages),
      );
      expect(
        FlutterDebugFlag.fromString('profilePlatformChannels'),
        equals(FlutterDebugFlag.profilePlatformChannels),
      );
      expect(
        FlutterDebugFlag.fromString('profileWidgetBuilds'),
        equals(FlutterDebugFlag.profileWidgetBuilds),
      );
      expect(
        FlutterDebugFlag.fromString('profileUserWidgetBuilds'),
        equals(FlutterDebugFlag.profileUserWidgetBuilds),
      );
      expect(
        FlutterDebugFlag.fromString('profileRenderObjectPaints'),
        equals(FlutterDebugFlag.profileRenderObjectPaints),
      );
      expect(
        FlutterDebugFlag.fromString('profileRenderObjectLayouts'),
        equals(FlutterDebugFlag.profileRenderObjectLayouts),
      );
    });
  });

  group('TargetPlatform Enum Tests', () {
    test('fromString parsed successfully', () {
      expect(
        TargetPlatform.fromString('android'),
        equals(TargetPlatform.android),
      );
      expect(TargetPlatform.fromString('ios'), equals(TargetPlatform.ios));
      expect(() => TargetPlatform.fromString('windows'), throwsArgumentError);
    });
  });

  group('NetworkSortBy Enum Tests', () {
    test('fromString parsed successfully', () {
      expect(NetworkSortBy.fromString('time'), equals(NetworkSortBy.time));
      expect(
        NetworkSortBy.fromString('duration'),
        equals(NetworkSortBy.duration),
      );
      expect(NetworkSortBy.fromString('size'), equals(NetworkSortBy.size));
      expect(NetworkSortBy.fromString('invalid'), equals(NetworkSortBy.time));
    });
  });

  group('ExceptionPauseMode Enum Tests', () {
    test('fromString parsed successfully', () {
      expect(
        ExceptionPauseMode.fromString('none'),
        equals(ExceptionPauseMode.none),
      );
      expect(
        ExceptionPauseMode.fromString('all'),
        equals(ExceptionPauseMode.all),
      );
      expect(
        ExceptionPauseMode.fromString('unhandled'),
        equals(ExceptionPauseMode.unhandled),
      );
      expect(
        ExceptionPauseMode.fromString('invalid'),
        equals(ExceptionPauseMode.none),
      );
    });
  });

  group('ScreenshotType Enum Tests', () {
    test('ScreenshotAction and ScreenshotType parsed successfully', () {
      expect(
        ScreenshotAction.fromString('capture_baseline'),
        equals(ScreenshotAction.captureBaseline),
      );
      expect(
        ScreenshotAction.fromString('compare'),
        equals(ScreenshotAction.compare),
      );
      expect(() => ScreenshotAction.fromString('invalid'), throwsArgumentError);

      expect(
        ScreenshotType.fromString('device'),
        equals(ScreenshotType.device),
      );
      expect(ScreenshotType.fromString('skia'), equals(ScreenshotType.skia));
      expect(
        ScreenshotType.fromString('invalid'),
        equals(ScreenshotType.device),
      );
    });
  });
}
