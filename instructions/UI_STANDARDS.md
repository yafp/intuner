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

### GLOBAL VIEW LAYOUT

All interactive views must follow this structure:

```text
+------------------------------------------------------------------------------+
| Header                                                                       |
+------------------------------------------------------------------------------+
| Breadcrumbs                                                                  |
+---------------------------------------------------------------+--------------+
|                                                               |              |
| Content                                                       | Sidebar      |
|                                                               |              |
|                                                               |              |
|                                                               |              |
+---------------------------------------------------------------+--------------+
| Pagination / Navigation Information                                          |
+------------------------------------------------------------------------------+
```

The following elements are global and must always be controlled by the UI layer:

1. Upper border
2. Header
3. Horizontal separator
4. Breadcrumbs
5. Horizontal separator
6. Content area and Sidebar
7. Horizontal separator
8. Pagination / Navigation Information
9. Lower border

- Do not use fixed separator widths such as 80 characters.
- Borders and separators must always use the currently available terminal width.
- Individual views must not manually redraw global UI elements.

### HEADER

- The Header must always be visible when the terminal meets the minimum supported dimensions.
- Display the script name:
  - Script name in bold cyan.
  - Final character in bold magenta.
- Global status information may be displayed in the Header where appropriate.
- The Header is owned by the global UI layer.
- Individual views must not independently modify or recreate the Header.

### BREADCRUMBS

- Breadcrumbs must always be displayed directly below the Header.
- Breadcrumbs must represent the complete navigation path from the Main Menu entry to the current view.
- When the path does not fit, show its end with an ellipsis without overwriting the frame; retain the complete path in view state.
- Format:
  - `VIEW:` in white.
  - Breadcrumb path in cyan.
  - Separate navigation levels with ` -> ` in white.
- Keep breadcrumb labels concise and consistent with their corresponding menu or feature names.
- Breadcrumbs must represent the actual navigation hierarchy and current view.
- Individual views provide breadcrumb values but must not independently render the breadcrumb UI.

Examples:

- `VIEW: Reports -> Device Reports -> Hardware Models -> App Platforms`
- `VIEW: Reports -> Device Reports -> Hardware Models -> Windows`
- `VIEW: Device Lookup`
- `VIEW: Hygiene Scanner -> Unassigned Applications`

### CONTENT AREA

- The Content area contains the primary information or interaction of the current view.
- Target approximately 80% of the available horizontal space for Content when the terminal size permits.
- The 80% value is a target and not a mandatory fixed value.
- The layout engine may adjust the ratio to preserve readability and minimum widths.
- Individual views must render only inside the Content area.
- Individual views must not assume a fixed terminal width or height.
- Content must never overwrite borders, breadcrumbs, Sidebar, Pagination/Navigation Information, or other global UI areas.
- Avoid unnecessary vertical scrolling.
- When collections exceed the available vertical Content area, use pagination.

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
[PgUp] Previous page
[PgDn] Next page

[1] View-specific action
```

- Highlight actionable keys in bold magenta.
- Group sidebar actions in this order: universal actions, a blank line, shared Graph-view actions, a blank line, and view-specific actions.
- Except on Main Menu, show `[ESC] Return` as the universal action.
- Keep shared character shortcuts consistent across Graph views: `[R]` Reload, `[C]` CSV export, and `[S]` Search when available. Show `[PgUp]` and `[PgDn]` when the current view has multiple pages.
- Use numeric shortcuts for view-specific actions. Preserve explicit numeric keys and assign unused digits to other view-specific actions.
- Main Menu has no sidebar actions.
- Keep surrounding descriptions non-bold.
- The Sidebar must not contain information required to understand the primary Content area.
- Essential information belongs in the Content area.
- In layouts where the Sidebar cannot be displayed, its keyboard shortcuts must continue to work.

### RESPONSIVE LAYOUT

The complete UI must dynamically adapt when the terminal window is resized.

Do not base the UI on permanently stored terminal coordinates or dimensions.

When terminal dimensions change:

1. Detect the new width and height.
2. Recalculate the global layout.
3. Recalculate Content and Sidebar widths.
4. Recalculate available Content height.
5. Recalculate pagination/page size where applicable.
6. Preserve the current application state and logical selection where possible.
7. Completely redraw the current view using the new dimensions.

- Resize operations must not cause currently loaded data, search results, navigation state, or selected objects to be lost.
- Application state must remain independent from the rendered terminal output.
- Prefer a complete clean redraw after resizing instead of attempting to repair individual previously rendered UI elements.

### RESPONSIVE MODES

Support the following logical layout modes.

#### FULL

Used when sufficient terminal width is available.

- Display both Content and Sidebar.
- Target approximately 80% Content / 20% Sidebar.
- Display all appropriate information and table columns.

#### COMPACT

Used when horizontal space becomes limited.

- Keep Content and Sidebar visible while both remain usable.
- Give the Sidebar its defined minimum usable width.
- Give the Content area the remaining available width.
- Hide lower-priority table columns or information where necessary.

#### MINIMAL

Used when the terminal is too narrow to display Content and Sidebar simultaneously.

- Hide the Sidebar.
- Give the Content area the available width.
- Sidebar shortcuts must remain operational and visible in the content area.
- Remove or truncate lower-priority information as required.

- Responsive thresholds and minimum widths must be defined centrally rather than duplicated across individual views.

### MINIMUM TERMINAL SIZE

- Define a centrally managed minimum supported terminal width and height.
- The minimum dimensions must provide enough space for Header, Breadcrumbs, Content, Pagination/Navigation Information, borders, and separators.
- Do not duplicate minimum-size values in individual feature modules.
- If the terminal is smaller than the supported minimum:
  - Do not attempt to render the normal UI.
  - Display a simple terminal-size warning.
  - Show the current width and height.
  - Show the required minimum width and height.
  - Ask the user to resize the terminal.
- Automatically resume normal rendering once the terminal satisfies the minimum requirements.

### PAGINATION

- Use pagination for Content containing collections which exceed the available vertical space.
- Avoid requiring users to scroll through primary Content areas.
- The number of items displayed per page must be dynamically calculated from the currently available Content height.
- Pagination must automatically recalculate after terminal resizing.
- 1 item is 1 record, not necessarily 1 horizontal row.
- When more than 1 horizontal row is required to display a single data record, it still counts as 1 object for pagination purposes.

Use:

- `PAGE UP` - Previous page.
- `PAGE DOWN` - Next page.

The Pagination Information line should display relevant information where applicable.

Example:

```text
Page 2 of 6 | Items 21-40 of 113 | PgUp Previous | PgDn Next
```

- For views without multiple pages, use the same area for relevant navigation information.
- When page size changes because of resizing, preserve the user's logical position or selected item where possible instead of blindly preserving the previous page number.
- Do not unnecessarily paginate detail views.
- For complex objects, prefer dedicated subviews or sections instead of artificially splitting one object into multiple pages.

### RESPONSIVE TABLES & COLUMNS

- Search results and reports should use column/table-based layouts where appropriate.
- Tables must adapt to the available Content width.
- Table columns should have priorities.

Recommended concept:

- Priority 1:
  - Essential information.
  - Always show when possible.
- Priority 2:
  - Useful secondary information.
  - Hide when horizontal space becomes limited.
- Priority 3:
  - Additional/detail information.
  - Show only when sufficient width is available.

- Remove lower-priority columns before making essential columns unreadable.
- Truncate long values where necessary.
- Do not allow table content to overwrite the Sidebar or other UI areas.
- Use the available Content width efficiently.

### SEARCH INTERFACES

- Search interfaces must use the global UI layout.
- Search input belongs inside the Content area.
- Multi-character search input must be confirmed with `ENTER`.
- Search progress must follow the `PROGRESS & ACTIVITY` rules.
- Search results must use the global pagination mechanism when the result set exceeds the available Content height.

### SEARCH RESULTS

- Search results must use the global UI layout.
- Display results in a column/table-based format where appropriate.
- Highlight only the exact matching search string in green.
- Do not colorize the complete word unless the entire word matches the search string.
- Use the available Content width efficiently.
- Apply responsive column priorities when horizontal space is limited.
- Use pagination when results exceed the available vertical Content area.

### REPORT CSV EXPORT

These are global requirements applying to report CSV exports.

Intuner comes with reporting functionality which should be used wherever possible to allow the user to export data.

- On a report screen with structured rows, use its numbered export action to export tables and count summaries as UTF-8 CSV files.
- Files are saved directly in the user's configured **Downloads** folder, including redirected Downloads folders.
- Multiple tables are written as separate files.
- Existing files are not overwritten.
- The export result screen shows the saved paths or an error.
- Press **ENTER** or **ESC** to return to the same report page.
- Exports use the already-loaded structured rows, including all pages and configured table columns, not just the visible terminal page.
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
- Display column headers in bold cyan.
- Add a cyan `-` separator directly below column headers when appropriate.
- The separator width must respect the available Content width.
- Display report data primarily in white.
- Use color only to emphasize relevant numeric, percentage, health, warning, or status values.
- Do not highlight entire rows unnecessarily.
- Keep column widths and alignment consistent within the available Content width.
- Apply responsive column priorities when space is limited.
- Use the global pagination mechanism when report data exceeds the available vertical Content area.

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
  - A numbered action - Reload/refresh the current report.
  - `ESC` - Return to the previous view.
- Follow `NAVIGATION & INPUT` standards for immediate single-key handling.

#### CSV EXPORT

The following requirements define report-view-specific export behavior in addition to the global `REPORT CSV EXPORT` requirements.

- Offer a numbered export action when structured report data is available; export already-loaded rows without new Graph requests.
- Save CSV files directly in the current user's configured Downloads folder, respecting redirection.
- Do not introduce a project-specific subfolder.
- Preserve full captured rows and configured columns across all pages, independent of terminal width.
- Keep separate tables and count summaries in separate UTF-8 files, using descriptive names and avoiding overwrites.
- Show saved paths or errors in a dedicated standard result view.
- Wait for **ENTER** or **ESC**, then restore the previous report content and pagination.
- Do not append essential export feedback after a long, paginated report where it may be off-screen.
- Preserve PowerShell 5.1 compatibility without passing obsolete CSV parameters on newer PowerShell versions.
- Document that plain-text output and warnings are outside structured CSV capture.
- Do not claim every report metric is exported.

#### REPORT CATEGORIES

Present report categories in the following order:

1. `Application Reports`
2. `Device Reports`
3. `Policy Reports`
4. `Script Reports`
5. Navigation options

Do not change the category order unless explicitly requested.

### COLOR-USAGE

Use colors consistently throughout the application:

- White - Default text.
- Yellow - Warnings.
- Red - Errors and alerts.
- Green - Success, healthy/good states, and exact search matches.
- Cyan - Script/header elements, breadcrumbs, and table/report headers.
- Magenta - Navigation/input keys and activity indicators.

- Avoid excessive color usage.
- Use color primarily to communicate structure, state, or interactive options.

### NAVIGATION & INPUT

- Every interactive view must clearly expose its available actions.
- Prefer the Sidebar for contextual actions when the Sidebar is visible.
- Use the Pagination/Navigation Information line for global navigation and pagination information.
- Highlight each available key in bold magenta.
- Keep surrounding instruction text non-bold.
- Keep key assignments consistent throughout the application.

Preferred global conventions:

- Shared character shortcuts - Reload (`R`), CSV export (`C`), and new search (`S`) when available in Graph views.
- Numbered contextual actions - View-specific actions; use the numbers displayed in the current view.
- `ESC` - Cancel or return to the previous view where appropriate.
- `PAGE UP` - Previous page.
- `PAGE DOWN` - Next page.
- `ENTER` - Confirm text input or selected actions where confirmation is required.

#### SINGLE-KEY INPUT

- If the expected input is a single key, process the selection immediately.
- Do not require `ENTER` after a recognized single-key action.
- This applies to:
  - Function Keys
  - `ESC`
  - `PAGE UP`
  - `PAGE DOWN`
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
- Use a simple activity animation.
- Do not display a percentage or progress bar unless actual progress can be determined.
- Use the following project-wide format:
  - `... fetching data ... <INDICATOR-ANIMATION>`
- Display the activity message in magenta.
- Keep activity output contained within the appropriate UI region.
- Remove or replace the activity indicator immediately when the operation completes or fails.
- Activity rendering must not corrupt borders, Sidebar content, Breadcrumbs, or Pagination/Navigation Information.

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
