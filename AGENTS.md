# Agent Guidelines for flutter_agent_lens

Instructions and operational rules for AI agents contributing to `flutter_agent_lens`.

---

## 1. Documentation & README Maintenance

- **Mandatory README Updates:** Whenever adding, updating, or modifying any MCP tools, actions, options, or flags:
  - Update `README.md` to document the new/updated tools in the **Tool Catalog**.
  - Document all new or modified parameters, options, and limits in the **Configurable Parameters & Options** section.
  - Keep the **Features** summary list aligned with shipped capabilities.
- Update `CHANGELOG.md` under the appropriate release version section with Conventional Commits categories (`Added`, `Changed`, `Fixed`).

---

## 2. Testing Requirements

- **Zero Untested Code:** Every newly added tool, action, enum value, or bug fix must have corresponding unit tests in `test/unit/`.
- Ensure tests verify both successful paths and error/defensive handling (e.g. disconnected VM Service, malformed payloads, unresolvable targets).
- All tests must pass cleanly: `dart test`.

---

## 3. Code Quality & Formatting

- Follow Effective Dart conventions.
- Format all code prior to committing: `dart format .`.
- Zero analysis issues: `dart analyze --fatal-infos --fatal-warnings .` must report 0 errors, 0 warnings, and 0 hints.
- Zero trailing whitespace across all files.
- Strictly avoid `// ignore:` suppressions; address root causes directly through proper type and interface design.

---

## 4. Semantic Versioning & Commits

- Adhere strictly to SemVer:
  - **Patch (`x.y.Z`):** Backwards-compatible bug fixes (`fix`), error resilience, and performance improvements (`perf`) within existing tools. Zero new public tools.
  - **Minor (`x.Y.0`):** New backwards-compatible tools (`feat`) and capabilities.
  - **Major (`X.0.0`):** Breaking protocol or tool schema changes.
- Commit messages must follow the Conventional Commits specification with atomic changes.
