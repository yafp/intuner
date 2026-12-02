## SOURCE OF TRUTH

When project information conflicts, use the following principles:

- `AGENTS.md` defines AI behavior, project rules, architecture constraints, and development standards.
- The current implementation defines what the application actually does.
- Tests define expected verified behavior where they agree with current project requirements.
- `README.md` documents supported user-facing functionality.
- `DEVELOPER.md` is generated documentation and must not override the implementation or `AGENTS.md`.
- `CHANGELOG.md` records historical changes and must not be treated as the definition of current behavior.
- Do not resolve conflicts by silently changing multiple sources.
- If a conflict materially affects the requested change, identify it and follow the applicable AI mode and documentation rules.

### MANUALLY MAINTAINED FILES

Files marked as manually maintained must not be modified unless:

- The user explicitly requests the change, or
- The active AI mode explicitly requires modifying the file.

Do not automatically update:

- `AGENTS.md`
- `CHANGELOG.md`
- `README.md`

`DEVELOPER.md` may be regenerated only when documentation work explicitly requires it.