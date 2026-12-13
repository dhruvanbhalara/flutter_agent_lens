import 'package:dart_mcp/client.dart';
import 'package:flutter_agent_lens/flutter_agent_lens.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/skills/agent_skills_catalog.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

void main() {
  group('SkillsPromptSupport MCP Server Integration Tests', () {
    late FlutterAgentLensServer server;
    late StreamChannelController<String> controller;

    setUp(() async {
      controller = StreamChannelController<String>();
      server = FlutterAgentLensServer(channel: controller.local);

      await server.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: ClientCapabilities(),
          clientInfo: Implementation(name: 'test_client', version: '1.0'),
        ),
      );
    });

    tearDown(() => server.shutdown());

    test(
        'listPrompts advertises all 10 registered skills as native MCP prompts',
        () async {
      final result = await server.listPrompts(ListPromptsRequest());
      expect(result.prompts.length, equals(10));

      final promptNames = result.prompts.map((p) => p.name).toSet();
      final catalogNames = agentSkillsCatalog.map((s) => s.name).toSet();
      expect(promptNames, equals(catalogNames));

      for (final prompt in result.prompts) {
        expect(prompt.name.startsWith('flutter-agent-lens-'), isTrue);
        expect(prompt.description?.isNotEmpty, isTrue);
      }

      final connectionPrompt = result.prompts
          .firstWhere((p) => p.name == 'flutter-agent-lens-connection');
      expect(
        connectionPrompt.arguments?.map((a) => a.name),
        containsAll(['workspace_root', 'uri']),
      );

      final memoryPrompt = result.prompts
          .firstWhere((p) => p.name == 'flutter-agent-lens-memory-leak-audit');
      expect(
        memoryPrompt.arguments?.map((a) => a.name),
        contains('class_name'),
      );
    });

    test(
        'getPrompt retrieves and validates message content for each of the 10 prompts',
        () async {
      for (final skill in agentSkillsCatalog) {
        final result = await server.getPrompt(
          GetPromptRequest(name: skill.name),
        );

        expect(
          result.messages,
          isNotEmpty,
          reason: 'Expected prompt ${skill.name} to have at least one message',
        );

        final firstMessage = result.messages.first;
        expect(firstMessage.role, equals(Role.user));

        final content = firstMessage.content as TextContent;
        expect(
          content.text,
          isNotEmpty,
          reason: 'Prompt ${skill.name} text content should not be empty',
        );
        expect(
          content.text,
          contains('# '),
          reason: 'Prompt ${skill.name} should contain markdown header',
        );
      }
    });

    test('getPrompt supports argument interpolation across different types',
        () async {
      final result = await server.getPrompt(
        GetPromptRequest(
          name: 'flutter-agent-lens-interactive-debugging',
          arguments: {
            'targetScriptUri': 'package:my_app/main.dart',
            'line': 42,
            'enabled': true,
          },
        ),
      );

      final content = result.messages.first.content as TextContent;
      expect(content.text, contains('## Active Invocation Context'));
      expect(content.text,
          contains('- **targetScriptUri**: `package:my_app/main.dart`'));
      expect(content.text, contains('- **line**: `42`'));
      expect(content.text, contains('- **enabled**: `true`'));
    });

    test(
        'getPrompt safely escapes argument values containing backticks and newlines',
        () async {
      final result = await server.getPrompt(
        GetPromptRequest(
          name: 'flutter-agent-lens-connection',
          arguments: {
            'workspace_root': '/tmp/app`\n## Injected Section',
            'uri': 'ws://127.0.0.1:8181/``token``/ws',
          },
        ),
      );

      final content = result.messages.first.content as TextContent;
      expect(
        content.text,
        contains('- **workspace_root**: ``/tmp/app` ## Injected Section``'),
      );
      expect(
        content.text,
        contains('- **uri**: ```ws://127.0.0.1:8181/``token``/ws```'),
      );
      expect(content.text, isNot(contains('\n## Injected Section')));
    });

    test('getPrompt throws ArgumentError when requesting unregistered prompt',
        () {
      expect(
        () => server.getPrompt(GetPromptRequest(name: 'unknown-skill-name')),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
        'listResources advertises all 10 skill markdown resources with lens:// URI',
        () async {
      final result = await server.listResources(ListResourcesRequest());
      expect(result.resources.length, equals(10));

      final resourceUris = result.resources.map((r) => r.uri).toSet();
      final expectedUris =
          agentSkillsCatalog.map((s) => s.toResource().uri).toSet();
      expect(resourceUris, equals(expectedUris));

      for (final resource in result.resources) {
        expect(resource.mimeType, equals('text/markdown'));
        expect(resource.uri, startsWith('lens://skills/flutter-agent-lens-'));
        expect(resource.uri, endsWith('.md'));
      }
    });

    test(
        'readResource reads full markdown instructions for each skill resource',
        () async {
      for (final skill in agentSkillsCatalog) {
        final uri = 'lens://skills/${skill.name}.md';
        final result = await server.readResource(
          ReadResourceRequest(uri: uri),
        );

        expect(
          result.contents,
          isNotEmpty,
          reason: 'Resource $uri should return content',
        );

        final textContent = result.contents.first as TextResourceContents;
        expect(textContent.mimeType, equals('text/markdown'));
        expect(textContent.uri, equals(uri));
        expect(
          textContent.text,
          equals(skill.markdownBody),
          reason: 'Resource content for $uri must match skill markdownBody',
        );
      }
    });

    test(
        'readResource throws ArgumentError for invalid or unmapped lens:// URI',
        () async {
      expect(
        () => server.readResource(
          ReadResourceRequest(uri: 'lens://skills/non_existent.md'),
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => server.readResource(
          ReadResourceRequest(uri: 'file:///path/to/some/file.md'),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
        'every McpTool has its workflow documented in resources accessible by client',
        () async {
      final allResourceTexts = <String>[];
      for (final skill in agentSkillsCatalog) {
        final result = await server.readResource(
          ReadResourceRequest(uri: 'lens://skills/${skill.name}.md'),
        );
        allResourceTexts
            .add((result.contents.first as TextResourceContents).text);
      }

      final combinedDocumentation = allResourceTexts.join('\n');
      for (final tool in McpTool.values) {
        expect(
          combinedDocumentation.contains(tool.name),
          isTrue,
          reason:
              'McpTool.${tool.name} must be documented in client-readable resources',
        );
      }
    });

    test(
        'server capabilities report listChanged for prompts and resources during initialize',
        () async {
      final freshController = StreamChannelController<String>();
      final freshServer =
          FlutterAgentLensServer(channel: freshController.local);

      final initResult = await freshServer.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: ClientCapabilities(),
          clientInfo: Implementation(name: 'test_client', version: '1.0'),
        ),
      );

      expect(initResult.capabilities.prompts?.listChanged, isTrue);
      expect(initResult.capabilities.resources?.listChanged, isTrue);
      expect(initResult.capabilities.resources?.subscribe, isTrue);
    });

    test('end-to-end JSON-RPC client lists and reads prompts and resources',
        () async {
      final rpcController = StreamChannelController<String>();
      final rpcServer = FlutterAgentLensServer(channel: rpcController.local);
      final client = MCPClient(
        Implementation(name: 'e2e_test_client', version: '1.0.0'),
      );
      final connection = client.connectServer(rpcController.foreign);

      final initResult = await connection.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: ClientCapabilities(),
          clientInfo: client.implementation,
        ),
      );
      expect(initResult.capabilities.prompts?.listChanged, isTrue);
      expect(initResult.capabilities.resources?.listChanged, isTrue);

      connection.notifyInitialized();

      final prompts = await connection.listPrompts(ListPromptsRequest());
      expect(prompts.prompts.length, equals(10));

      final promptResult = await connection.getPrompt(
        GetPromptRequest(name: 'flutter-agent-lens-connection'),
      );
      expect(promptResult.messages, isNotEmpty);

      final resources = await connection.listResources(ListResourcesRequest());
      expect(resources.resources.length, equals(10));

      final resourceResult = await connection.readResource(
        ReadResourceRequest(
          uri: 'lens://skills/flutter-agent-lens-connection.md',
        ),
      );
      expect(
        (resourceResult.contents.first as TextResourceContents).text,
        contains('# Connection & App Discovery'),
      );

      await connection.shutdown();
      await rpcServer.shutdown();
    });

    test(
        'end-to-end JSON-RPC client receives error for unknown prompt and unknown resource URI',
        () async {
      final rpcController = StreamChannelController<String>();
      final rpcServer = FlutterAgentLensServer(channel: rpcController.local);
      final client = MCPClient(
        Implementation(name: 'e2e_error_test_client', version: '1.0.0'),
      );
      final connection = client.connectServer(rpcController.foreign);

      await connection.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: ClientCapabilities(),
          clientInfo: client.implementation,
        ),
      );
      connection.notifyInitialized();

      await expectLater(
        () => connection.getPrompt(
          GetPromptRequest(name: 'flutter-agent-lens-nonexistent'),
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'toString',
            allOf(
              contains('JSON-RPC error -32000'),
              contains('Prompt not found'),
            ),
          ),
        ),
      );

      await expectLater(
        () => connection.readResource(
          ReadResourceRequest(
            uri: 'lens://skills/flutter-agent-lens-nonexistent.md',
          ),
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'toString',
            allOf(
              contains('JSON-RPC error -32000'),
              contains('Resource not found'),
            ),
          ),
        ),
      );

      await connection.shutdown();
      await rpcServer.shutdown();
    });
  });
}
