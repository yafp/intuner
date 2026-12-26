# INTUNER - AGENTS.md

## ABOUT

This file defines the development instructions for AI agents working on the PowerShell / Microsoft Graph project called "Intuner".

Check `README.md` for a general description of Intuner and its user-facing functionality.

## PROJECT FOLDER

- Parent folder
  - `.github` - Contains Github specific files, including action workflows etc
  - `docs` - Will contain automated generated documentation at some point
  - `instructions` - Contains additional information used by AGENTS.md
  - `src` - Contains the actual code.
  - `tests` - Contains the test functions.
  - `AGENTS.md` - This file. Manually maintained; AI may adjust it only when asked.
  - `CHANGELOG.md` - The project's changelog. Manually maintained.
  - `DEVELOPER.md` - AI-generated documentation for developers.
  - `README.md` - The official README for the Git repository. Manually maintained.


## SOURCE OF TRUTH
For details on SOURCE OF TRUTH please check `instructions\SOURCE_OF_TRUTH.md`

## VERSIONING
For details on VERSIONING please check `instructions\VERSIONING.md`

## DEVELOPER ENVIRONMENT
For details on DEVELOPER ENVIRONMENT please check `instructions\DEVELOPER_ENVIRONMENT.md`

## AI BEHAVIOR
For details on AI BEHAVIOUR please check `instructions\AI_BEHAVIOR.md`

## ARCHITECTURE
For details on ARCHITECTURE please check `instructions\ARCHITECTURE.md`

- All interactive views use the shared Terminal.Gui adapter and bridge. Keep Graph operations and feature workflows separate from rendering.
- In menus, Up from the first action wraps to the last and Down from the last wraps to the first; skip non-actionable headings and spacers when wrapping.

## POWERSHELL COMPATIBILITY
For details on POWERSHELL COMPATIBILITY please check `instructions\POWERSHELL_COMPATIBILITY.md`

## MICROSOFT GRAPH
For details on MICROSOFT GRAPH please check `instructions\MICROSOFT_GRAPH.md`

## SECURITY
For details on SECURITY please check `instructions\SECURITY.md`

## DEPENDENCIES
For details on DEPENDENCIES please check `instructions\DEPENDENCIES.md`

## UI-STANDARDS
For details on UI STANDARDS please check `instructions\UI_STANDARDS.md`
- Leave one blank line between the menu bar and breadcrumbs in every view.
- Main Menu includes `[3] Settings Catalog` as a dedicated entry separate from Search.
- Intune result tabs use a meaningful unique name followed by the relevant count, in the form `Name (COUNT)`; include the platform in the name for per-platform results, and never duplicate tab names within a view.

## THEMES
Use semantic visual roles in UI guidance and implementation. See [THEMES.md](instructions/THEMES.md) for supported themes and their color mappings.
- List themes alphabetically by theme name in Settings.
- Intune data tables provide an always-visible local filtering field; function menus and application settings do not require one.

## SIDEBAR SHORTCUTS
- Every view except Main Menu shows `[ESC] Return`, then a blank line, shared Graph-view actions, another blank line, and view-specific actions.
- Keep shared actions on consistent character shortcuts: `[R]` Reload, `[C]` CSV export, `[S]` Search. Native tables and details use arrows and `[PgUp]`/`[PgDn]` for navigation.
- In native data tables, `[SPACE]` opens or closes details for the selected record; `[PgUp]` and `[PgDn]` browse adjacent records while details are open. Action menus are not record-detail tables.
- Highlight both choices in Graph confirmation prompts (including lowercase default variants) in bold using the theme's action/key emphasis style.
- Use numeric shortcuts for view-specific actions. Main Menu has no sidebar actions.
- Maintain the same grouping and key behavior in the global UI and `instructions\UI_STANDARDS.md`.

## CODING-STANDARDS
For details on CODING STANDARDS please check `instructions\CODING_STANDARDS.md`
- Protect interactive feature boundaries with meaningful error handling; report failure without exposing tokens or personal data, and preserve cleanup and navigation.

## TESTING & VALIDATION
For details on TESTING VALIDATION please check `instructions\TESTING_VALIDATION.md`

## AI MODES
For details on AI MODES please check `instructions\AI_MODES.md`
