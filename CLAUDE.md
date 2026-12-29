# CLAUDE.md

All repository architecture notes, invariants, Flix 0.81.0 gotchas, and verification commands live in [AGENTS.md](./AGENTS.md). Follow it as the single source of truth.

Task-specific runbooks are stored under `.agents/skills/`:
- `.agents/skills/flix-web-dev/SKILL.md` (development & testing; Core `0.7.0` API reference in `references/core-0.7.0-api.md`)
- `.agents/skills/flix-web-release/SKILL.md` (PR, `release.yml`, cold verification, post-release `README.md`)
- `.agents/skills/flix-web-audit/SKILL.md` (HTTP RFC & JDK transport audit checklist)

Quick checks:
```sh
bash scripts/dev-check.sh guards
bash scripts/dev-check.sh all
```
