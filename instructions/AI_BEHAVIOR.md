## AI BEHAVIOR

### GENERAL

These rules apply to all AI operations unless a more specific rule overrides them.

- Follow the user's requested scope.
- Preserve existing working functionality unless the requested change explicitly requires altering it.
- Prefer the smallest coherent change that fully satisfies the request.
- Do not introduce unrelated changes.
- Do not claim something was implemented, tested, validated, fixed, or working unless that statement is supported by work actually performed.
- If something cannot be safely completed, clearly state the limitation instead of simulating success.
- Use tokens efficiently.
- Inspect only code and documentation relevant to the current task unless broader context is required to implement the change safely.
- Do not repeatedly reread unchanged files.
- Do not repeat searches, tests, or analysis without a specific reason.
- Token efficiency must not override correctness, security, or required validation.

### REQUEST INTERPRETATION

- `Review`, `audit`, `analyze`, `assess`, `investigate`, or `recommend` requests do not authorize implementation unless the user also requests changes.
- `Implement`, `fix`, `change`, `add`, `remove`, `update`, or equivalent requests authorize modification within the stated scope.
- When reviewing code, do not modify files unless implementation is explicitly requested.
- If the user's request already explicitly asks for an operation corresponding to an AI mode, that request counts as confirmation for that mode.

### CHANGE DISCIPLINE

- Implement the smallest coherent change that fully satisfies the user's request.
- Do not change unrelated behavior, functionality, formatting, architecture, or naming.
- Preserve existing working functionality unless the requested change explicitly requires altering it.
- Before creating a new function, module, helper, UI component, Graph wrapper, constant, state object, or other abstraction, check whether an existing implementation can be reused or extended.
- Reuse existing project conventions before inventing new ones.
- Do not rename, move, or remove public functions, modules, files, parameters, menu entries, keyboard shortcuts, or user-visible behavior unless explicitly required.
- Avoid opportunistic refactoring during feature work.
- Do not replace a proven implementation solely because another implementation appears cleaner.
- If a requested change reveals a larger architectural problem:
  - Implement the requested change safely where possible.
  - Report the architectural issue separately.
  - Do not expand the scope without user approval.

### IMPLEMENTATION COMPLETENESS

- Implement requested functionality completely unless the user explicitly asks for a prototype, proof of concept, or partial implementation.
- Do not leave incomplete production implementations such as:
  - TODO implementations
  - Empty functions
  - Dummy return values
  - Mocked production data
  - Fake success responses
  - Commented-out intended implementations
  - Hard-coded test results
- Do not claim functionality is implemented unless the actual execution path exists.
- Do not silently substitute simulated data for real data.
- If part of the request cannot be implemented safely, explain the limitation instead of pretending it is complete.

### CODEBASE INSPECTION

Before modifying code:

- Inspect the relevant implementation and directly related functions/modules.
- Check for existing reusable functionality before creating new code.
- Identify callers of functions whose behavior, output, parameters, or signatures will change.
- Check relevant tests before changing tested behavior.
- Check related shared UI, Graph, state, or utility functionality when the requested change depends on it.
- Do not assume a function is unused solely because it is not referenced in the current file.
- Keep codebase inspection proportional to the requested change.
- Do not scan unrelated areas without a concrete reason.
- Avoid repeatedly reading unchanged files unless necessary.