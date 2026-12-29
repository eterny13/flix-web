## Summary

<!-- Briefly describe what changed and why. -->

## Checklist

- [ ] `packages/flix-web-core/src/Web/` stays `plain` (no Java imports, `IO`, `unsafe`, or `unchecked_cast` outside `///` lines)
- [ ] `packages/flix-web-jdk/` uses only Core `0.7.0`-compatible `core::` symbols (unless intentionally changing the minimum dependency after a Core release)
- [ ] No monorepo-only agent/tooling files added inside `packages/flix-web-*`
- [ ] `bash scripts/dev-check.sh guards` passed (including `check-release-sync.py`)
- [ ] Relevant Flix targets passed (`bash scripts/dev-check.sh all` for release PRs)
- [ ] If versions changed: `packages/flix-web-core/README.md` and `packages/flix-web-jdk/README.md` Quickstart pins match `flix.toml`
