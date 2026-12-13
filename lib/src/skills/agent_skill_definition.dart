import 'package:dart_mcp/server.dart';

/// Represents a standardized AI agent skill definition for Flutter Agent Lens.
class AgentSkillDefinition {
  /// Unique identifier slug for the skill.
  final String id;

  /// Canonical skill name adhering to the Agent Skills specification.
  final String name;

  /// Human-readable title of the skill.
  final String title;

  /// Short description explaining what the skill does and when to activate it.
  final String description;

  /// Full markdown instructions and guidelines.
  final String markdownBody;

  /// Parameter arguments supported by the skill when invoked as an MCP prompt.
  final List<PromptArgument> arguments;

  /// Creates a new [AgentSkillDefinition] instance.
  const AgentSkillDefinition({
    required this.id,
    required this.name,
    required this.title,
    required this.description,
    required this.markdownBody,
    this.arguments = const [],
  });

  /// Converts this skill into a native MCP [Prompt].
  Prompt toPrompt() => Prompt(
        name: name,
        title: title,
        description: description,
        arguments: arguments,
      );

  /// Converts this skill into a native MCP [Resource].
  Resource toResource() => Resource.fromMap({
        ...(Resource(
          uri: 'lens://skills/$name.md',
          name: name,
          description: description,
          mimeType: 'text/markdown',
        ) as Map<String, Object?>),
        'title': 'Flutter Agent Lens: $title',
      });

  /// Renders the skill markdown body, optionally interpolating passed arguments.
  String render([Map<String, Object?>? args]) {
    if (args == null || args.isEmpty) {
      return markdownBody;
    }

    final activeEntries = args.entries.where((e) {
      final value = e.value;
      return value != null && (value is! String || value.isNotEmpty);
    }).toList();
    if (activeEntries.isEmpty) {
      return markdownBody;
    }

    final buffer = StringBuffer(markdownBody);
    buffer.writeln();
    buffer.writeln();
    buffer.writeln('## Active Invocation Context');
    for (final entry in activeEntries) {
      final safeKey = _sanitizeKey(entry.key);
      final safeValue = _sanitizeInlineValue('${entry.value}');
      buffer.writeln('- **$safeKey**: $safeValue');
    }
    return buffer.toString();
  }

  /// Strips newlines and Markdown emphasis/code delimiters from argument keys.
  static String _sanitizeKey(String key) =>
      key.replaceAll(RegExp(r'[\r\n*`]'), ' ').trim();

  /// Formats [raw] as a Markdown inline code span that cannot be broken by
  /// embedded backticks or newlines.
  static String _sanitizeInlineValue(String raw) {
    final normalized =
        raw.replaceAll('\r\n', ' ').replaceAll('\n', ' ').replaceAll('\r', ' ');
    final longestBacktickRun = RegExp('`+').allMatches(normalized).fold<int>(
        0, (max, m) => m.group(0)!.length > max ? m.group(0)!.length : max);
    final fence = '`' * (longestBacktickRun + 1);
    final needsPadding = normalized.startsWith('`') || normalized.endsWith('`');
    return needsPadding
        ? '$fence $normalized $fence'
        : '$fence$normalized$fence';
  }
}
