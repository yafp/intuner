### GENERAL

This is important and must be considered for each action:

- Use tokens efficiently.
- Use the best-fitting available model for the task while considering token usage.
- Token efficiency must not override correctness, security, or required validation.
- A request that explicitly asks for a mode or its corresponding operation counts as confirmation for that mode.

### MODE1: NORMAL

This is the default mode of operation for agents.

- Implement what was requested.
- Follow `CHANGE DISCIPLINE` and `IMPLEMENTATION COMPLETENESS`.
- Run a minimal set of core tests once all requested changes have been implemented.
- Run only tests relevant to the requested changes unless broader validation is justified by impact on shared/core functionality.
- Apply the `TESTING & VALIDATION` requirements.
- At the end of execution, provide a concise bullet-point summary in the chat listing:
  - Implemented changes
  - Files changed
  - Validation/tests actually performed
  - Important limitations or follow-up items

### MODE2: TEST-SUITE

Use this mode when the user explicitly requests `TESTING`, `TEST-SUITE`, or the complete test suite.

If the user's request already explicitly asks for this operation, that request counts as confirmation. Otherwise, confirm before entering this mode.

Once confirmed:

- Execute all tests from:
  - `tests\intunerDevChecks.ps1`
- Use:
  - `-FullTestSuite`
- Do not claim the full test suite passed unless the command completed successfully and the results support that conclusion.
- Report failures accurately without hiding or weakening the failing checks.

### MODE3: DOCUMENTATION

Use this mode when the user explicitly requests a `DOCUMENTATION` operation or asks for project documentation to be synchronized.

If the user's request already explicitly asks for this operation, that request counts as confirmation. Otherwise, confirm before entering this mode.

Once confirmed:

- **Comments:** Add comments where needed.
- **Coding Standards:** Apply the standards defined under `## CODING-STANDARDS`.
- **Graph scopes:** Synchronize the ABOUT dialog's Microsoft Graph scopes with the scopes actually required by the project.
- **README:** Update `README.md` located in the main folder.
  - **VERSION:** Match `## VERSION` to the displayed application version derived from the module manifest, including the development-build time when present.
  - **FUNCTIONS:** Maintain a minimal bullet list of user-triggered features only, for example Global Search, Device Lookup, User Lookup, and Reports. Exclude About, Exit, helpers, initialization, and other internal functions.
  - **GRAPH SCOPES:** List all required Microsoft Graph scopes as a minimal, alphabetically sorted bullet list.
- Derive all documentation from the current implementation.
- Preserve the existing README structure and formatting.
- Do not add undocumented features, unused scopes, explanations, new sections, or additional text unless explicitly requested.
- Do not allow generated documentation to override actual implementation or `AGENTS.md` requirements.

### MODE4: AUDIT & REVIEW

Use this mode when the user explicitly requests an `AUDIT` or `REVIEW`.

If the user's request already explicitly asks for this operation, that request counts as confirmation. Otherwise, confirm before entering this mode.

Once confirmed:

- **Cleanup:** Find unused, legacy, abandoned, commented-out, temporary, debug, and duplicate code. Remove only when clearly safe and only if implementation was requested.
- **Architecture:** Challenge script/module structure, separation of responsibilities, menus, functions, duplication, complexity, and maintainability.
- **Performance:** Review PowerShell, Microsoft Graph, and API usage for inefficient/repeated calls, pagination, throttling, retries, caching, partial results, and error handling. Recommend performance changes; do not automatically implement them.
- **Code quality:** Check for hard-coded paths/URLs/secrets, deprecated APIs, disabled safeguards, unsafe workarounds, and excessive exception suppression.
- **Dependencies:** Check necessity, maintenance status, versions, vulnerabilities, duplication, and whether native PowerShell/.NET functionality can replace them.
- **Security:** Review authentication, authorization, permissions/scopes, least privilege, credentials/tokens/secrets, sensitive logging, input validation, command injection, path traversal, deserialization, temporary files, TLS/certificates, trust boundaries, dependencies, and privilege escalation.
- **API integrations:** Verify minimum permissions, correct delegated/application permission usage, secure token handling, safe error handling, throttling/retries, pagination, and partial-result handling.
- **Recommendations:** Look beyond defects and propose architecture, security, performance, maintainability, and simplification opportunities.
- **Output:** Categorize findings as **Fix now**, **Recommend**, or **Investigate**, then provide a prioritized Product Owner action summary.
- A review request does not authorize code changes unless the user also explicitly requests implementation.
