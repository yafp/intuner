
## DEPENDENCIES

- Avoid unnecessary dependencies.
- Do not introduce a new external dependency when existing project functionality or built-in PowerShell/.NET capabilities reasonably satisfy the requirement.
- Do not automatically install PowerShell modules, packages, executables, runtimes, or other software unless explicitly authorized.
- Before adding a dependency, consider:
  - Necessity
  - PowerShell 7.6 and newer compatibility
  - Supported versions
  - Maintenance status
  - Licensing
  - Security
  - Deployment impact
- Existing project dependencies should be reused where appropriate.
- Do not duplicate functionality already provided by an existing project dependency without a clear reason.
- Interactive views use Terminal.Gui 2.6.0 and its pinned .NET 10 runtime dependencies
  listed in `src\TerminalGui.Dependencies.psd1`.
  Restore these pinned local packages with `tests\Restore-IntunerTerminalGui.ps1`.
  Startup validates the restored package set and the current host's required
  managed and native assets in an isolated assembly load context; it must not
  download or install packages automatically.
- Terminal.Gui 2.6.0 requires .NET 10 and PowerShell 7.6 or newer. Preserve the
  pinned Windows architecture-specific native Onigwrap assets.