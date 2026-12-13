import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/flutter_agent_lens.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/skills/agent_skills_catalog.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('Agent Skills Catalog Verification Tests', () {
    test('catalog contains exactly 10 modular skill definitions', () {
      expect(agentSkillsCatalog.length, equals(10));
    });

    test('skill IDs are unique across all catalog entries', () {
      final ids = agentSkillsCatalog.map((s) => s.id).toList();
      final uniqueIds = ids.toSet();
      expect(uniqueIds.length, equals(ids.length),
          reason: 'Duplicate skill ID detected');
    });

    test('skill names are unique across all catalog entries', () {
      final names = agentSkillsCatalog.map((s) => s.name).toList();
      final uniqueNames = names.toSet();
      expect(uniqueNames.length, equals(names.length),
          reason: 'Duplicate skill name detected');
    });

    test(
        'skill names strictly follow the package prefix convention (dart.dev & agentskills.io)',
        () {
      for (final skill in agentSkillsCatalog) {
        expect(
          skill.name,
          startsWith('flutter-agent-lens-'),
          reason:
              'Skill "${skill.name}" must begin with package prefix "flutter-agent-lens-"',
        );
        expect(
          RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$').hasMatch(skill.name),
          isTrue,
          reason:
              'Skill "${skill.name}" contains invalid characters or consecutive hyphens',
        );
        expect(
          skill.name.endsWith('-'),
          isFalse,
          reason: 'Skill "${skill.name}" must not end with a hyphen',
        );
      }
    });

    test(
        'every skill definition has a matching SKILL.md file on disk with identical content',
        () {
      for (final skill in agentSkillsCatalog) {
        final file = File('skills/${skill.name}/SKILL.md');
        expect(
          file.existsSync(),
          isTrue,
          reason: 'Expected SKILL.md to exist at skills/${skill.name}/SKILL.md',
        );

        final content = file.readAsStringSync();
        expect(
          content,
          contains('name: ${skill.name}'),
          reason: 'Frontmatter name mismatch in skills/${skill.name}/SKILL.md',
        );
        expect(
          content,
          contains('description: ${skill.description}'),
          reason:
              'Frontmatter description mismatch in skills/${skill.name}/SKILL.md',
        );

        // Verify the markdown body starts directly with a level-1 heading (no leading newline)
        expect(
          skill.markdownBody.startsWith('# '),
          isTrue,
          reason:
              'Markdown body for ${skill.name} must start with a level-1 heading',
        );

        final match = RegExp(r'^---\r?\n([\s\S]*?)\r?\n---\r?\n([\s\S]*)$')
            .firstMatch(content);
        expect(
          match,
          isNotNull,
          reason: 'Expected valid frontmatter in skills/${skill.name}/SKILL.md',
        );
        final diskBody = match!.group(2)!.replaceAll('\r\n', '\n').trim();
        expect(
          skill.markdownBody,
          equals(diskBody),
          reason:
              'Catalog markdownBody for ${skill.name} must match trimmed SKILL.md body on disk',
        );
      }
    });

    test(
        'descriptions are non-empty and strictly under 1024 characters (Harness Check limit)',
        () {
      for (final skill in agentSkillsCatalog) {
        expect(skill.description.trim().isNotEmpty, isTrue);
        expect(
          skill.description.length,
          lessThan(1024),
          reason:
              'Skill "${skill.name}" description is ${skill.description.length} chars (must be < 1024)',
        );
      }
    });

    test('every McpTool enum is covered by at least one dedicated skill', () {
      final toolToSkillsMap = <McpTool, List<String>>{};

      for (final tool in McpTool.values) {
        toolToSkillsMap[tool] = [];
        for (final skill in agentSkillsCatalog) {
          if (skill.markdownBody.contains('`${tool.name}`') ||
              skill.markdownBody.contains('"name": "${tool.name}"')) {
            toolToSkillsMap[tool]!.add(skill.name);
          }
        }
      }

      for (final entry in toolToSkillsMap.entries) {
        expect(
          entry.value.isNotEmpty,
          isTrue,
          reason:
              'McpTool.${entry.key.name} must be documented in at least one skill. Found in: ${entry.value}',
        );
      }
    });

    test('toPrompt generates valid MCP Prompt for each skill in catalog', () {
      for (final skill in agentSkillsCatalog) {
        final prompt = skill.toPrompt();
        expect(prompt.name, equals(skill.name));
        expect(prompt.title, equals(skill.title));
        expect(prompt.description, equals(skill.description));
        expect(prompt.arguments, equals(skill.arguments));
      }
    });

    test(
        'toResource generates valid MCP Resource with lens:// URI for each skill',
        () {
      for (final skill in agentSkillsCatalog) {
        final resource = skill.toResource();
        expect(resource.uri, equals('lens://skills/${skill.name}.md'));
        expect(resource.name, equals(skill.name));
        expect(resource.title, equals('Flutter Agent Lens: ${skill.title}'));
        expect(resource.description, equals(skill.description));
        expect(resource.mimeType, equals('text/markdown'));
      }
    });

    test(
        'render method handles null, empty, and populated arguments deterministically',
        () {
      final sampleSkill = agentSkillsCatalog.first;

      // Null args (default)
      final renderedNull = sampleSkill.render();
      expect(renderedNull, equals(sampleSkill.markdownBody));

      // Empty args
      final renderedEmpty = sampleSkill.render({});
      expect(renderedEmpty, equals(sampleSkill.markdownBody));

      // Populated args
      final renderedArgs =
          sampleSkill.render({'param1': 'value1', 'param2': 42});
      expect(renderedArgs, contains(sampleSkill.markdownBody));
      expect(renderedArgs, contains('\n\n## Active Invocation Context\n'));
      expect(renderedArgs, contains('- **param1**: `value1`'));
      expect(renderedArgs, contains('- **param2**: `42`'));

      // Null and empty string args are ignored
      expect(
        sampleSkill.render({'className': null, 'filter': ''}),
        equals(sampleSkill.markdownBody),
      );

      // Values with backticks and newlines cannot break out of inline code spans
      final renderedUnsafe = sampleSkill.render({
        'uri': 'ws://host/ws`\n## Injected Heading',
        'note': '``nested``',
      });
      expect(
        renderedUnsafe,
        contains('- **uri**: ``ws://host/ws` ## Injected Heading``'),
      );
      expect(
        renderedUnsafe,
        contains('- **note**: ``` ``nested`` ```'),
      );
      expect(renderedUnsafe, isNot(contains('\n## Injected Heading')));
    });

    test(
        'pubspec.yaml version matches FlutterAgentLensServer implementation version',
        () async {
      final pubspecYaml =
          loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
      final pubspecVersion = pubspecYaml['version'] as String;

      final controller = StreamChannelController<String>();
      final server = FlutterAgentLensServer(channel: controller.local);
      final initResult = await server.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: ClientCapabilities(),
          clientInfo: Implementation(name: 'version_test', version: '1.0'),
        ),
      );

      expect(initResult.serverInfo.version, equals(pubspecVersion));
      await server.shutdown();
    });

    test(
        'all JSON tool call examples in skills match registered tool inputSchemas',
        () async {
      final controller = StreamChannelController<String>();
      final server = FlutterAgentLensServer(channel: controller.local);
      await server.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: ClientCapabilities(),
          clientInfo: Implementation(name: 'schema_test', version: '1.0'),
        ),
      );
      server.registerConnectedTools();

      final toolsResult = await server.listTools(ListToolsRequest());
      final toolsByName = {
        for (final tool in toolsResult.tools) tool.name: tool,
      };

      final jsonBlockRegex = RegExp(r'```json\s*([\s\S]*?)```');
      var checkedExamples = 0;

      for (final skill in agentSkillsCatalog) {
        for (final match in jsonBlockRegex.allMatches(skill.markdownBody)) {
          final rawJson = match.group(1)!.trim();
          final decoded = jsonDecode(rawJson);
          if (decoded is! Map<String, dynamic>) continue;
          final toolName = decoded['name'];
          if (toolName is! String) continue;

          checkedExamples++;
          final tool = toolsByName[toolName];
          expect(
            tool,
            isNotNull,
            reason:
                'Skill ${skill.name} references unknown tool "$toolName" in JSON example',
          );

          final args =
              (decoded['arguments'] as Map<String, dynamic>?) ?? const {};
          final schema = tool!.inputSchema;
          final allowedProps = schema.properties?.keys.toSet() ?? const {};
          for (final key in args.keys) {
            expect(
              allowedProps,
              contains(key),
              reason:
                  'Skill ${skill.name} uses unknown parameter "$key" for tool "$toolName". Allowed: $allowedProps',
            );
          }

          for (final requiredKey in schema.required ?? const <String>[]) {
            expect(
              args.keys,
              contains(requiredKey),
              reason:
                  'Skill ${skill.name} is missing required parameter "$requiredKey" for tool "$toolName"',
            );
          }
        }
      }

      expect(checkedExamples, greaterThan(0));
      await server.shutdown();
    });

    test(
        'every PromptArgument.name on a skill exists in the inputSchema of tools referenced by that skill',
        () async {
      final controller = StreamChannelController<String>();
      final server = FlutterAgentLensServer(channel: controller.local);
      await server.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: ClientCapabilities(),
          clientInfo: Implementation(name: 'prompt_args_test', version: '1.0'),
        ),
      );
      server.registerConnectedTools();

      final toolsResult = await server.listTools(ListToolsRequest());
      final toolsByName = {
        for (final tool in toolsResult.tools) tool.name: tool,
      };
      final jsonBlockRegex = RegExp(r'```json\s*([\s\S]*?)```');

      for (final skill in agentSkillsCatalog) {
        if (skill.arguments.isEmpty) continue;

        final referencedTools = <String>{};
        for (final match in jsonBlockRegex.allMatches(skill.markdownBody)) {
          final decoded = jsonDecode(match.group(1)!.trim());
          if (decoded is Map<String, dynamic> && decoded['name'] is String) {
            referencedTools.add(decoded['name'] as String);
          }
        }

        expect(
          referencedTools,
          isNotEmpty,
          reason:
              'Skill ${skill.name} declares PromptArguments but references no tools in JSON examples',
        );

        final targetToolProperties = <String>{
          for (final toolName in referencedTools)
            ...?toolsByName[toolName]?.inputSchema.properties?.keys,
        };

        for (final arg in skill.arguments) {
          expect(
            targetToolProperties,
            contains(arg.name),
            reason:
                'Skill ${skill.name} declares PromptArgument "${arg.name}" which is not in inputSchema.properties of its referenced tools ($referencedTools)',
          );
        }
      }

      await server.shutdown();
    });
  });
}
