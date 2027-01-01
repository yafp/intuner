## CODING-STANDARDS

### SCRIPT HEADER

- Maintain a concise bullet-point header at the top of the main script.
- Summarize purpose, key functionality, requirements/dependencies, and version.
- Keep it readable in approximately 30 seconds; no lengthy descriptions.

### VARIABLES

- Use `camelCase`.
- Prefix application-level Intuner state and Intuner-specific shared variables with `ir`, for example `$irSelectedDevice`.
- Short-lived local implementation variables may use descriptive non-prefixed names where their scope and meaning are obvious.
- Use descriptive names and avoid unnecessary abbreviations.
- Avoid script/global scope unless application state genuinely requires it.
- Prefer passing values through parameters or structured state objects over introducing additional global variables.
- Avoid hard-coded environment-specific values, paths, URLs, credentials, tokens, or secrets.

### FUNCTIONS

- Follow PowerShell `Verb-Noun` naming conventions.
- Keep functions focused and reusable.
- Avoid duplicate implementations.
- For new or refactored Terminal.Gui bridge code, limit files to 500 lines and methods or constructors to 100 lines. Document any necessary exceptions.
- Add comment-based help to every user-facing or non-trivial function.
- Use the following sections where applicable:
  - `.SYNOPSIS`
  - `.DESCRIPTION`
  - `.PARAMETER`
  - `.EXAMPLE`
  - `.NOTES`
  - `.LINK`
- Document all exposed parameters and provide at least one useful example.
- Preserve existing public function names unless a rename is explicitly required.

#### PLATYPS DOCUMENTATION READINESS

- When adding or changing PowerShell functions, update their comment-based help to match the current behavior, parameters, and examples.
- Write descriptive `.SYNOPSIS` and `.DESCRIPTION` sections, document each parameter, and include practical `.EXAMPLE` sections with explanations. Document inputs, outputs, prerequisites, and relevant links where applicable.
- Keep help in a location PowerShell associates with the function so `Get-Help` can read it. For changed exported commands, verify the help from the imported module without executing the command.
- Prepare exported commands for PlatyPS to generate documentation in GitHub Actions. Do not export internal functions solely for documentation; private functions are not automatically included in module-level exported-command documentation.
- If PlatyPS is available, validate generation for affected exported commands; otherwise report that generation was not verified. Do not install dependencies without authorization.

#### FUNCTION BEHAVIOR

- Prefer functions with clear inputs and outputs.
- Return structured objects instead of relying on side effects where practical.
- Avoid modifying script/global state from utility or data functions.
- Functions that intentionally modify application state should make that responsibility clear.
- Graph retrieval functions should return data and should not directly render it.
- Rendering functions should not initiate Microsoft Graph requests.
- Do not mix unrelated responsibilities into a function solely to avoid creating a well-defined reusable helper.

### COMMENTS

- Add comments where they improve understanding of non-obvious logic, decisions, assumptions, workarounds, or edge cases.
- Prefer comments explaining **why**, not comments repeating **what** the code does.
- Keep comments concise and accurate.
- Remove outdated comments when changing the related code.
- Do not add excessive commentary to obvious code.

### ERROR HANDLING

- Use try/catch at interactive action boundaries so unexpected feature failures are reported and return users to the menu; retain finally blocks for cleanup.
- Diagnostics must not log raw exceptions, tokens, personal data, or sensitive Graph request details.
- Do not silently suppress exceptions.
- Catch errors only where they can be handled meaningfully, enriched with relevant context, or converted into an appropriate user-facing result.
- Preserve original error information where useful for diagnostics.
- Where practical, distinguish between authentication errors, authorization/scope errors, Graph/API errors, network/transient errors, input-validation errors, and internal application errors.
- Do not use empty `catch {}` blocks.
- Do not return or display success when a required operation failed.
- Avoid using `$ErrorActionPreference = 'SilentlyContinue'` as a broad workaround.
- Do not suppress errors solely to produce clean terminal output.
- User-facing error output must follow `UI-STANDARDS -> ERROR OUTPUT`.

### GENERAL

- Follow the existing project structure and coding style unless there is a clear reason to improve it.
- Prefer readable and maintainable code over clever or overly compact implementations.
- Reuse existing functions before introducing new ones.
- Avoid unnecessary dependencies.
- Do not introduce unrelated refactoring while implementing a requested change.
- Preserve existing functionality not directly affected by the requested change.