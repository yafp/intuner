## UI-STANDARDS

### GENERAL

- All interactive Intuner views must use the same global UI design.
- This applies to:
  - Main menus
  - Submenus
  - Search interfaces
  - Search results
  - Reports
  - Device views
  - User views
  - Application views
  - Policy views
  - Configuration views
  - Result/error views
  - Future interactive views
- New views must integrate into the existing UI framework instead of introducing their own layout pattern.
- The global UI layer owns the terminal layout.
- Individual views provide their content, breadcrumb values, contextual actions, current selection, and navigation requests.
- Use the shared Terminal.Gui session for interactive views. Feature modules retain their existing data and navigation responsibilities.

### GLOBAL VIEW LAYOUT

All interactive views must follow this structure:

```text
+------------------------------------------------------------------------------+
|                                      INTUNER | Version / Tenant              |
| Menu bar                                                                     |
|                                                                              |
| VIEW: Breadcrumbs                                                            |
|                                                        Notices               |
| Content tabs (details and structured tables)                  | Actions      |
|                                                               |              |
| Prompt and input                                                             |
| Activity / timing                                                            |
| Navigation information                                                       |
+------------------------------------------------------------------------------+
```

The following elements are global and must always be controlled by the UI layer:

1. Frame and header
2. Menu bar, breadcrumbs and notices
3. Content tabs and actions sidebar
4. Prompt, input, activity and navigation information

- Do not use fixed separator widths such as 80 characters.
- Borders and separators must always use the currently available terminal width.
- Individual views must not manually redraw global UI elements.

### HEADER

- The Header must always be visible when the terminal meets the minimum supported dimensions.
- Display the script name:
  - Use the theme's emphasized application-identity style.
  - Give the final character the theme's distinct accent style.
- Global status information may be displayed in the Header where appropriate.
- The Header is owned by the global UI layer.
- Individual views must not independently modify or recreate the Header.

### BREADCRUMBS

- Display breadcrumbs below the menu bar, separated by one blank line.
- Breadcrumbs must represent the complete navigation path from the Main Menu entry to the current view.
- Keep the complete path in view state and prevent it from overwriting the frame.
- Format:
  - Render `VIEW:` in the theme's neutral label style.
  - Render the breadcrumb path in the theme's navigation/structure style.
  - Separate navigation levels with a neutral ` > `.
- Keep breadcrumb labels concise and consistent with their corresponding menu or feature names.
- Breadcrumbs must represent the actual navigation hierarchy and current view.
- Individual views provide breadcrumb values but must not independently render the breadcrumb UI.

Examples:

- `VIEW: Reports > Devices > Hardware Models > App Platforms`
- `VIEW: Reports > Devices > Hardware Models > Windows`
- `VIEW: Devices`
- `VIEW: Reports > Hygiene Scanner > Unassigned Applications`

Report category breadcrumbs use the category labels shown in the Reports menu: `Applications`, `Devices`, `Policies`, `Scripts`, and `Hygiene Scanner`.

### CONTENT AREA

- The Content area contains the primary information or interaction of the current view.
- Target approximately 80% of the available horizontal space for Content when the terminal size permits.
- The 80% value is a target and not a mandatory fixed value.
- The layout engine may adjust the ratio to preserve readability and minimum widths.
- Individual views must render only inside the Content area.
- Individual views must not assume a fixed terminal width or height.
- Content must never overwrite borders, breadcrumbs, Sidebar, navigation information, or other global UI areas.
- Present structured tables in native tabs and retain all loaded rows and configured columns.
- Pad tab names with one space on each side. Use the standard tab style for inactive tabs and the theme's active/focus style for the active tab.
- Give tabs meaningful names such as Results or Profile; when a view contains a structured profile, show warnings and errors in a separate Diagnostics tab. Do not create an empty Diagnostics tab. Show a notice when warnings or errors are present.
- Intune result tabs use a meaningful, unique name followed by the relevant count, in the form `Name (COUNT)`. When a view creates one table per platform, include the platform and its relevant result count in each tab name. Never use duplicate tab names within a view.
- Give editable input fields a high-contrast background and a clearly visible focus border using the theme's input style. Do not show an empty input border for single-key or busy views.
- Use native scrolling and table selection rather than the old record pagination.

### MAIN MENU

- Keep the Main Menu and its shortcuts. The native menu bar offers Main Menu, Search, Reports, Settings Catalog, and Audit Log from every interactive view. Search opens the Global Search category view directly; Reports contains its report categories and reports. Separate visible entries with ` | ` and use the theme's navigation style for their labels. Distinguish an inactive Main Menu with the theme's action accent background. Highlight the current destination with the theme's table-row selection style, and show its page when opening a view or resizing.
- Open the menu bar with F9 or the mouse. Page through top-level entries with the visible `<` and `>` items when they do not fit. Display report-category submenus beside their parent menu when space permits; group Hygiene Scanner checks by their existing sections. Navigate directly when an item is selected; do not allow menu navigation while an operation is busy.
- Separate Audit Log from About with a blank row.
- Separate the final menu action from the `[E] Exit` option with a blank row.
- Main Menu order is `[1] Search`, `[2] Reports`, `[3] Settings Catalog`, `[4] Audit Log`; Search contains category searches followed by `[9] Users`, a blank line, `[0] All categories`, and `[M] Multiple categories`. Selecting only `Devices` opens the existing Device Lookup UI.
- Group the production and development news links under `[N] Intune News`, with `[P]` and `[D]` in its submenu.
- Highlight the entire selected menu row using the theme's high-contrast selection style.
- Wrap Up from the first menu action to the last and Down from the last to the first, skipping non-actionable headings and spacers at the boundaries.
- Pressing F1 on a selected menu action opens local contextual help with its purpose, authentication and tenant requirements, relevant Graph scopes, and shortcut. Hide scope details for actions that do not access Graph; F1 or ESC closes help without activating the action.
- Hide the actions sidebar entirely on Main Menu and use the available width for content. Settings selects Dracula, Gray-ish, Monokai, Old-School, Redmondish or Transylvania for the current session. See [THEMES.md](THEMES.md) for theme names and their semantic color mappings.
- Main Menu has Key and Option columns only. Show the current tenant name in red for confirmed Intune service issues; otherwise use the theme's default text color. When enabled, tray notifications report detected issues, changes to active issues, and health-state transitions. The idle Main Menu refreshes health approximately every five minutes.
- In Settings, present themes, preferences, and notification options as indented, outlined native checkboxes. Only one theme is active; unavailable options are disabled. Apply deliberate selections immediately and preserve the existing save-error feedback.

### SIDEBAR

- Target approximately 20% of the available horizontal space for the Sidebar when sufficient space is available.
- The 80/20 Content/Sidebar ratio is a target rather than a strict requirement.
- The Sidebar must have a centrally defined minimum usable width.
- The Sidebar contains contextual actions and navigation options for the current view.
- Sidebar actions may change depending on the active view.

Example:

```text
[ESC] Return

[R] Reload
[C] CSV
[S] Search
[1] View-specific action
```

- Highlight actionable keys in bold using the theme's action/key emphasis style.
- Group sidebar actions in this order: universal actions, a blank line, shared Graph-view actions, a blank line, and view-specific actions.
- Except on Main Menu, show `[ESC] Return` as the universal action.
- Keep shared character shortcuts consistent across Graph views: `[R]` Reload, `[C]` CSV export, and `[S]` Search when available. Native tables and text support `[PgUp]` and `[PgDn]` scrolling.
- Use numeric shortcuts for view-specific actions. Preserve explicit numeric keys and assign unused digits to other view-specific actions.
- Main Menu has no sidebar.
- Keep surrounding descriptions non-bold.
- The Sidebar must not contain information required to understand the primary Content area.
- Essential information belongs in the Content area.
- Sidebar shortcuts remain operational regardless of focus. In editable search fields, use a modified shortcut such as `Ctrl+R` for Reload so ordinary typing is not intercepted.
- Left-clicking an action's key or label invokes the same action as its shortcut.

### RESPONSIVE LAYOUT

The complete UI must dynamically adapt when the terminal window is resized.

Do not base the UI on permanently stored terminal coordinates or dimensions.

When terminal dimensions change:

1. Detect the new width and height.
2. Recalculate the global layout.
3. Recalculate Content and Sidebar widths.
4. Recalculate available Content height.
5. Recalculate the visible table and text viewport.
6. Preserve the current application state and logical selection where possible.
7. Completely redraw the current view using the new dimensions.

- Resize operations must not cause currently loaded data, search results, navigation state, or selected objects to be lost.
- Application state must remain independent from the rendered terminal output.
- Prefer a complete clean redraw after resizing instead of attempting to repair individual previously rendered UI elements.

### RESPONSIVE LAYOUT MODES

- At supported sizes, keep the native actions sidebar and the content tabs visible, except on Main Menu where the sidebar is hidden.
- Navigate horizontally to reach columns outside the viewport.
- Define minimum dimensions centrally rather than duplicating them in feature modules.

### MINIMUM TERMINAL SIZE

- Define a centrally managed minimum supported terminal width and height.
- The minimum dimensions are 56 columns and 12 rows.
- Do not duplicate minimum-size values in individual feature modules.
- If the terminal is smaller than the supported minimum:
  - Do not attempt to render the normal UI.
  - Display a simple terminal-size warning.
  - Show the current width and height.
  - Show the required minimum width and height.
  - Ask the user to resize the terminal.
- Automatically resume normal rendering once the terminal satisfies the minimum requirements.

### CONTENT NAVIGATION

- Highlight the entire selected row using the theme's high-contrast selection style in report categories and report-selection menus, Audit Log, and Hygiene Scanner. Keep section headings non-actionable.
- Use arrows and `PAGE UP` / `PAGE DOWN` to navigate native tables and text.
- In native data tables, `SPACE` opens or closes a centered overlay showing every configured field for the selected record. Subtly dim the background in the active theme while the overlay is open, and restore it on close. Allow text selection and right-click copying in the overlay, and report clipboard failures there. While open, `PAGE UP` and `PAGE DOWN` move to the previous or next record without closing the overlay; `SPACE` or `ESC` closes it. Show the `SPACE` hint in the footer tips for these tables. Action-menu tables do not open record details.
- Preserve the filter, selected table row, and tab when returning from details or another view where possible.
- Open links by left-clicking their text or selecting their cell and pressing `ENTER`; other clicks must not open a link, and right-click must not activate or close a view.
- In About's Overview table, keep selection in the URL column while retaining the other columns for display.
- Keep the Users profile in Default View and each action in its own stable tab, replacing only that action's previous results.
- Resizing must not discard loaded rows, the current selection, or editable input.
- At minimum height, the timing row and footer hints may be hidden while an editable input is visible so the content viewport remains usable.
- At minimum height, Settings may also hide its prompt, timing row, and footer hints to keep its controls usable.

### RESPONSIVE TABLES & COLUMNS

- Search results and reports should use column/table-based layouts where appropriate.
- Tables must adapt to the available Content width.
- Keep all configured columns in the native table; horizontal navigation exposes columns outside the viewport.
- Pad table headers and cell values horizontally so text does not touch the vertical rules.
- Draw a neutral horizontal rule immediately after the final row, or at the viewport edge when more rows are below it.
- Do not allow table content to overwrite the Sidebar or other UI areas.
- Use the available Content width efficiently.


### TABs
- Tabs showing records fetched from Intune have a clear name followed by the number of shown records in parentheses (for example, "iOS (10)"). Function menus and application settings do not need counts.
- A view should have in general only 1 TAB out of the box (exceptions are reports for multiple platform - then each platform gets on TAB)
- Actions being selected on the right sidebar - can open additional TABs - which should appear to the right of the original TAB.

### TABLES
- Tables should use Terminal.GUI where possible.
- Native data tables provide selected-record details through the shared overlay; include all configured column values, and retain optional row-specific documentation links. Keep the interaction consistent across feature views rather than implementing feature-specific popups.
- In views showing Intune records, display a full-width footer field for live-filtering loaded rows locally, above optional operation timings. The field uses the theme's high-contrast input style and focus border. Function menus and application settings do not need a filter.
- Label it `Filter loaded rows`, show filtered and total record counts, and make clearing the filter (`Ctrl+U`) visible. Distinguish no matching rows from an empty or unavailable data source.


### SEARCH INTERFACES

- Search interfaces must use the global UI layout.
- Search input belongs inside the Content area.
- Multi-character search input must be confirmed with `ENTER`.
- Search progress must follow the `PROGRESS & ACTIVITY` rules.
- Search results must remain navigable when the result set exceeds the available Content height.

### SEARCH RESULTS

- Search results must use the global UI layout.
- Display results in a column/table-based format where appropriate.
- Preserve exact-match highlights in styled text where available; native table cells do not currently support partial-match highlighting.
- Use the available Content width efficiently.
- Retain all columns and use native scrolling when results exceed the viewport.

### REPORT CSV EXPORT

These are global requirements applying to report CSV exports.

Intuner comes with reporting functionality which should be used wherever possible to allow the user to export data.

- On a report screen with structured rows, use `[C]` to export tables and count summaries as UTF-8 CSV files.
- Files are saved directly in the user's configured **Downloads** folder, including redirected Downloads folders.
- Multiple tables are written as separate files.
- Existing files are not overwritten.
- The export result screen shows the saved paths or an error.
- Press **ENTER** or **ESC** to return to the report.
- Exports use the already-loaded structured rows and configured table columns, not just the visible viewport.
- Exports do not issue new Graph requests.
- Report-list subviews export their own records.
- Plain-text output and warnings are not exported.
- CSV availability does not imply every metric on a screen is included.
- Filenames include the report breadcrumb and timestamp.
- Multiple tables receive numbered files, with count summaries stored separately.
- Treat downloaded reports as tenant data and handle them according to the organization's data policies.

### REPORTS

Reports are specialized views and must follow all general `UI-STANDARDS`.

#### REPORT LAYOUT

- Use column-based layouts where appropriate to ensure alignment and readability.
- Display column headers in bold using the theme's table-heading style.
- Use the native table's neutral rules and themed column-heading style.
- Display report data primarily in the theme's standard readable text style.
- Use semantic styles only to emphasize relevant numeric, percentage, health, warning, or status values.
- Highlight the selected table row so keyboard selection remains visible.
- Keep column widths and alignment consistent within the available Content width.
- Keep all configured columns accessible and use native scrolling for long tables.
- Name report tabs after their report followed by the number of displayed rows in parentheses. Place report notices below the table.
- Devices without primary user and Duplicated devices (based on serial) order device records by most recent Intune sync; sync is not a sign-in timestamp.

#### REPORT DATA & SORTING

- Where applicable, use the first data row as the overall total/reference representing `100%`.
- Display the total/reference row in bold.
- Calculate percentages relative to the applicable total.
- Child values should account for the corresponding total unless the report intentionally contains overlapping categories.
- Unless specified otherwise, sort by the most relevant metric, typically highest count or percentage first.

#### REPORT PLATFORMS

- When meaningful, allow reports to run for:
  - A single selected platform.
  - All supported platforms.
- If a report applies to only one platform:
  - Do not offer platform selection.
  - Append ` - <Platform> only` to the report name.
- For each selected platform:
  - Show the overall device count as the `100%` reference.
  - Show report-specific values below it as counts and percentages relative to that platform total.

#### REPORT COMPLETION

- Stop the activity indicator before displaying the completed report.
- Render the completed report into the Content area.
- Expose available report actions through the standard navigation/sidebar system.
- Unless otherwise specified, provide:
  - `[R]` - Reload/refresh the current report.
  - `ESC` - Return to the previous view.
- Follow `NAVIGATION & INPUT` standards for immediate single-key handling.

#### CSV EXPORT

The following requirements define report-view-specific export behavior in addition to the global `REPORT CSV EXPORT` requirements.

- Offer `[C]` when structured report data is available; export already-loaded rows without new Graph requests.
- Save CSV files directly in the current user's configured Downloads folder, respecting redirection.
- Do not introduce a project-specific subfolder.
- Preserve full captured rows and configured columns independent of terminal width.
- Keep separate tables and count summaries in separate UTF-8 files, using descriptive names and avoiding overwrites.
- Show saved paths or errors in a dedicated standard result view.
- Wait for **ENTER** or **ESC**, then restore the previous report content and selection.
- Do not append essential export feedback after a long report where it may be off-screen.
- Preserve PowerShell 5.1 compatibility without passing obsolete CSV parameters on newer PowerShell versions.
- Document that plain-text output and warnings are outside structured CSV capture.
- Do not claim every report metric is exported.

#### REPORT CATEGORIES

Present report categories in the following order:

1. `Applications`
2. `Devices`
3. `Policies`
4. `Scripts`
5. `Hygiene Scanner`
6. Navigation options

Do not change the category order unless explicitly requested.

### VISUAL SEMANTICS

Use visual styles consistently to communicate meaning. Apply the semantic role through the active theme; do not prescribe literal colors in view or feature guidance. See [THEMES.md](THEMES.md) for supported themes and their color mappings.

- Default text: readable, neutral content and labels.
- Warning: caution, incomplete coverage, or conditions needing attention.
- Error/alert: failed operations or urgent conditions.
- Success/healthy/exact match: positive states and exact search matches.
- Application identity/structure: application branding, breadcrumbs, and table/report headings.
- Action/input: actionable keys, editable input, and focused controls.
- Activity: ongoing operations.
- Selection/focus: clearly distinguish the current row, tab, or control from surrounding content with sufficient contrast.

- Avoid excessive emphasis.
- Use visual styling primarily to communicate structure, state, or interactive options.

### NAVIGATION & INPUT

- Every interactive view must clearly expose its available actions.
- Prefer the Sidebar for contextual actions when the Sidebar is visible.
- Use the navigation footer for native focus and scrolling guidance.
- Highlight each available key in footer prompts and navigation guidance in bold using the theme's action/key emphasis style, including all keys in a sentence.
- Keep surrounding instruction text non-bold.
- Keep key assignments consistent throughout the application.

Preferred global conventions:

- Shared character shortcuts - Reload (`R`), CSV export (`C`), and new search (`S`) when available in Graph views.
- Numbered contextual actions - View-specific actions; use the numbers displayed in the current view.
- `ESC` - Cancel or return to the previous view where appropriate.
- `PAGE UP` / `PAGE DOWN` - Navigate within the focused table or text.
- `ENTER` - Confirm text input or selected actions where confirmation is required.
- For Y/N confirmations, highlight both response keys in bold using the theme's action/key emphasis style, including lowercase variants used to indicate defaults.
- Show Graph connect and disconnect confirmations in centered overlays with the standard dimmed background; retain their existing defaults and keyboard choices.

#### SINGLE-KEY INPUT

- If the expected input is a single key, process the selection immediately.
- Do not require `ENTER` after a recognized single-key action.
- This applies to:
  - `ESC`
  - Single-character menu options where still used
  - Other immediate navigation commands

#### TEXT INPUT

- If the expected input is a multi-character value, require confirmation with `ENTER`.
- This applies to values such as:
  - Hostnames
  - Usernames
  - Search phrases
  - Other free-text input

### PROGRESS & ACTIVITY

- Provide visual feedback whenever the application is fetching or processing data.
- Use an indeterminate native progress animation when actual progress cannot be determined; do not display a percentage.
- Use the following project-wide format:
  - `... fetching data ... <INDICATOR-ANIMATION>`
- Display the activity message using the theme's activity style.
- Keep activity output contained within the appropriate UI region.
- Remove or replace the activity indicator immediately when the operation completes or fails.
- Activity rendering must not corrupt borders, Sidebar content, Breadcrumbs, or navigation information.
- For paginated Graph reads, show `ESC: cancel`. Cancellation takes effect between requests and during retry waits; an in-flight request may finish first. Do not present cancelled partial results as complete.
- When the user enables data freshness and progress in Settings, show processed page and record counts during supported reads without implying a known total. Show the oldest cached-data load time when cached data is reused; this preference is off by default.

### ERROR OUTPUT

- Keep user-facing error messages concise and limited to information relevant for understanding the problem.
- Display errors within the standard UI layout whenever possible.
- Do not repeatedly display identical errors.
- Aggregate repeated errors and show the occurrence count instead.

Example:

```text
Error X occurred 15 times.
```

- Preserve enough information to identify the cause and affected operation.
- Avoid exposing unnecessary stack traces, internal implementation details, tokens, credentials, secrets, or sensitive information.
