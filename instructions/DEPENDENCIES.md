
## DEPENDENCIES

- Avoid unnecessary dependencies.
- Do not introduce a new external dependency when existing project functionality or built-in PowerShell/.NET capabilities reasonably satisfy the requirement.
- Do not automatically install PowerShell modules, packages, executables, runtimes, or other software unless explicitly authorized.
- Before adding a dependency, consider:
  - Necessity
  - Windows PowerShell 5.1 compatibility
  - PowerShell 7 compatibility
  - Supported versions
  - Maintenance status
  - Licensing
  - Security
  - Deployment impact
- Existing project dependencies should be reused where appropriate.
- Do not duplicate functionality already provided by an existing project dependency without a clear reason.