#!/usr/bin/env bash
set -euo pipefail
dart run tool/generate_skills_catalog.dart
git diff --exit-code lib/src/skills/agent_skills_catalog.dart || {
  echo "Catalog out of date: run 'dart run tool/generate_skills_catalog.dart' and commit." >&2
  exit 1
}
dart run skills_lint --skills-directory skills/
