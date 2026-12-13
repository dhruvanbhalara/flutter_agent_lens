#!/usr/bin/env bash
set -euo pipefail
dart run tool/generate_skills_catalog.dart
git diff --exit-code lib/src/skills/agent_skills_catalog.dart
dart run skills_lint --skills-directory skills/
