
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
- Interactive views require Terminal.Gui 1.19.0, NStack.Core 1.1.1,
  System.ValueTuple 4.5.0, System.Management 9.0.4, and System.CodeDom 9.0.4.
  Restore these pinned local packages with `tests\Restore-IntunerTerminalGui.ps1`.
  Startup validates the restored package set and the current host's required
  assemblies; it must not download or install packages automatically.
- Windows PowerShell 5.1 uses the .NET Framework assets. PowerShell 7 uses the
  pinned .NET 8 System.Management and System.CodeDom assemblies.