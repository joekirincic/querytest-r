# querytest-r

## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical triage roles, each label string equal to its name. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `CONTEXT.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Linting

R code is linted with [Jarl](https://jarl.etiennebacher.com), configured in `jarl.toml`. Run `jarl check .` from the repo root before committing (`uvx --from jarl-linter jarl check .` if Jarl is not installed); CI fails on any violation. To silence a finding that is intended, put `# jarl-ignore <rule>: <reason>` on the line above it.
