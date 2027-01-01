## ARCHITECTURE

Intuner must maintain a modular architecture to prevent the project from growing into a single monolithic script.

- Group related functionality into appropriate modules.
- Keep the main script focused on initialization and orchestration.
- Reuse existing modules where appropriate.
- Create new modules only where there is a clear separation of responsibility.
- Keep application state, Microsoft Graph/data operations, navigation, layout calculation, and terminal rendering logically separated.
- UI rendering must be centralized wherever practical.
- Individual feature modules must not independently recreate global UI components or screen-layout logic.
- Avoid circular dependencies between modules.
- Prefer clear module ownership of functionality instead of allowing multiple modules to implement the same responsibility.

The Terminal.Gui adapter projects shared view buffers and structured rows through
`Intuner.TerminalGui.ps1` and its C# bridge for all interactive views. The UI
thread never runs PowerShell or Graph calls. Release terminal ownership around
interactive Graph authentication and restore the session afterwards. Preserve
existing Graph and feature workflows when extending the native adapter. Shared
table interactions, including selected-record details and record browsing, belong
in the adapter rather than individual feature modules.
The C# bridge is compiled from the source files in `src\TerminalGui`; session
layout, input, projection, and lifecycle are separate partial-class units. The
bridge identity includes every source file and the pinned dependency assets.
Feature scripts are dot-sourced in dependency order by the root module so
errors retain their original file and line information.

### SEPARATION OF RESPONSIBILITIES

Where practical, maintain the following responsibilities:

#### GRAPH / DATA LAYER

- Performs Microsoft Graph/API operations.
- Returns structured PowerShell objects.
- Handles API-specific request and response behavior.
- Must not render terminal UI.
- Must not own navigation behavior.

#### APPLICATION / FEATURE LAYER

- Implements feature-specific behavior.
- Transforms and interprets structured data.
- Coordinates reusable Graph/data functionality where necessary.
- Must not calculate global terminal coordinates.
- Must not recreate global UI components.

#### NAVIGATION / STATE LAYER

- Maintains navigation state.
- Maintains selections.
- Maintains paging state.
- Maintains loaded objects and data required by active views.
- Maintains breadcrumb/navigation hierarchy.
- Must remain independent from rendered terminal output.

#### UI / LAYOUT LAYER

- Calculates terminal layout.
- Renders the global frame.
- Renders Content and Sidebar regions.
- Renders breadcrumbs.
- Renders pagination/navigation information.
- Applies project-wide color and presentation standards.
- Must not contain Microsoft Graph business logic.

Prefer dependencies flowing from UI/feature logic toward reusable application/data services rather than the reverse.

### DATA OBJECTS

- Pass structured PowerShell objects between data, feature, state, reporting, export, and UI layers.
- Do not use preformatted terminal strings as the primary representation of application data.
- Formatting and colorization belong in the UI layer.
- Preserve raw values required for:
  - Sorting
  - Filtering
  - Pagination
  - CSV export
  - Calculations
  - Later detail views
  - Reload/navigation state
- Do not derive exported CSV data by parsing rendered terminal output.
- Do not unnecessarily discard properties required by downstream functionality.

### VIEW STATE

Where applicable, view state should preserve:

- Loaded data
- Current search/filter
- Selected object
- Sort order
- Logical pagination position
- Breadcrumb path
- Relevant feature-specific parameters

The reload action may refresh remote data but should preserve the user's logical location where practical.

Returning from a detail/result view should restore the previous view rather than reconstructing or re-querying it unnecessarily.

Application state must remain independent from rendered terminal output.