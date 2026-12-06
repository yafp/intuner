# INTUNER - AGENTS.md

## ABOUT

This file defines the development instructions for AI agents working on the PowerShell / Microsoft Graph project called "Intuner".

Check `README.md` for a general description of Intuner and its user-facing functionality.

## PROJECT FOLDER

- Parent folder
  - `instructions` - Contains additional information used by AGENTS.md
  - `src` - Contains the actual code.
  - `tests` - Contains the test functions.
  - `AGENTS.md` - This file. Manually maintained; AI may adjust it only when asked.
  - `CHANGELOG.md` - The project's changelog. Manually maintained.
  - `DEVELOPER.md` - AI-generated documentation for developers.
  - `IDEAS.md` - Deprecated. Ignore this file. It will be replaced by GitHub Issues.
  - `README.md` - The official README for the Git repository. Manually maintained.


## SOURCE OF TRUTH
For details on SOURCE OF TRUTH please check `instructions\SOURCE_OF_TRUTH.md`

## VERSIONING
- Released milestones use `0.5.0`, `0.6.0`, and subsequent milestone versions.
- Development builds between milestones use the previous milestone's major/minor prefix and local build time: `0.4.YYYYMMDD-hhmmss`.
- Store a development version as numeric `ModuleVersion = '0.4.YYYYMMDD.hhmmss'` in `src\Intuner.psd1`; the application displays the fourth component as a six-digit hyphenated time. Milestones use their three-component version.
- Set the timestamp when producing a build, not when starting the application. Keep the launcher header and README version synchronized with the displayed version.

## DEVELOPER ENVIRONMENT
For details on DEVELOPER ENVIRONMENT please check `instructions\DEVELOPER_ENVIRONMENT.md`

## AI BEHAVIOR
For details on ARCHITECTURE please check `instructions\AI_BEHAVIOR.md`

## ARCHITECTURE
For details on ARCHITECTURE please check `instructions\ARCHITECTURE.md`

- All interactive views use the shared Terminal.Gui adapter and bridge. Keep Graph operations and feature workflows separate from rendering.

## POWERSHELL COMPATIBILITY
For details on MICROSOFT GRAPH please check `instructions\POWERSHELL_COMPATIBILITY.md`

## MICROSOFT GRAPH
For details on MICROSOFT GRAPH please check `instructions\MICROSOFT_GRAPH.md`

## SECURITY
For details on SECURITY please check `instructions\SECURITY.md`

## DEPENDENCIES
For details on DEPENDENCIES please check `instructions\DEPENDENCIES.md`

## UI-STANDARDS
For details on UI STANDARDS please check `instructions\UI_STANDARDS.md`

## SIDEBAR SHORTCUTS
- Every view except Main Menu shows `[ESC] Return`, then a blank line, shared Graph-view actions, another blank line, and view-specific actions.
- Keep shared actions on consistent character shortcuts: `[R]` Reload, `[C]` CSV export, `[S]` Search. Native tables and details use arrows and `[PgUp]`/`[PgDn]` for navigation.
- Highlight both choices in Graph confirmation prompts (including lowercase default variants) in bold magenta.
- Use numeric shortcuts for view-specific actions. Main Menu has no sidebar actions.
- Maintain the same grouping and key behavior in the global UI and `instructions\UI_STANDARDS.md`.

## CODING-STANDARDS
For details on CODING STANDARDS please check `instructions\CODING_STANDARDS.md`

## TESTING & VALIDATION
For details on TESTING VALIDATION please check `instructions\TESTING_VALIDATION.md`

## AI MODES
For details on AI MODES please check `instructions\AI_MODES.md`
