## TESTING & VALIDATION

### CHANGE VALIDATION

After implementing a change:

1. Validate PowerShell syntax for every modified `.ps1`, `.psm1`, and `.psd1` file.
2. Run tests directly relevant to the modified functionality.
3. Run existing lightweight/core checks that cover affected modules.
4. Do not run the full test suite unless:
   - It is explicitly requested.
   - It is required by `MODE2: TEST-SUITE`.
   - The change affects shared/core infrastructure and broader validation is clearly necessary.
5. Do not report a test as passed unless it was actually executed.
6. If a test cannot be executed, clearly state that it was not executed and why.
7. Fix failures caused by the requested change before considering the implementation complete.
8. Do not modify tests merely to make a failing implementation pass unless the expected behavior itself intentionally changed.
9. Do not hide, disable, skip, or weaken existing tests without explicit justification and user approval where the change is significant.
10. Distinguish syntax validation, automated tests, manual inspection, and runtime verification in the final summary.

### TEST SCOPE

- Keep test execution proportional to the requested change in normal mode.
- Prefer focused tests during implementation.
- Use the full test suite through `MODE2: TEST-SUITE`.
- When modifying shared Graph, UI, navigation, state, or export infrastructure, consider the impact on all dependent features.
- Where behavior cannot be tested without a live tenant or Microsoft Graph session, validate everything possible without one and clearly identify the remaining runtime validation requirement.
- For Terminal.Gui adapter or bridge changes, run `tests\intunerDevChecks.ps1 -TerminalGuiSmokeTest` with restored pinned dependencies. The fake-driver checks do not replace interactive and live-tenant validation, including authentication, reconnect, export, and terminal restoration.


## GIT SAFETY

- Do not commit, push, pull, merge, rebase, reset, checkout another branch, create/delete branches, or modify remote repositories unless explicitly requested.
- Do not discard uncommitted user changes.
- Do not overwrite unrelated local changes.
- Do not amend existing commits unless explicitly requested.
- Never use destructive Git operations solely to simplify implementation.
- Do not assume generated or untracked files may be deleted.
- Keep changes confined to files required for the requested work.