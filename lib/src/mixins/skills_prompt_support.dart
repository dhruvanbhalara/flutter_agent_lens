import 'package:dart_mcp/server.dart';

import 'package:flutter_agent_lens/src/skills/agent_skills_catalog.dart';

/// Mixin providing native MCP Prompts and Resources registration for agent skills.
base mixin SkillsPromptSupport on MCPServer, PromptsSupport, ResourcesSupport {
  /// Registers all procedural agent skills from [agentSkillsCatalog] as native MCP prompts and resources.
  void registerSkillsPromptsAndResources() {
    for (final skill in agentSkillsCatalog) {
      addPrompt(
        skill.toPrompt(),
        (request) => GetPromptResult(
          description: skill.description,
          messages: [
            PromptMessage(
              role: Role.user,
              content: TextContent(text: skill.render(request.arguments)),
            ),
          ],
        ),
      );

      addResource(
        skill.toResource(),
        (request) => ReadResourceResult(
          contents: [
            TextResourceContents(
              uri: request.uri,
              mimeType: 'text/markdown',
              text: skill.markdownBody,
            ),
          ],
        ),
      );
    }
  }
}
