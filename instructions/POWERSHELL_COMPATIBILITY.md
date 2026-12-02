## POWERSHELL COMPATIBILITY

- Intuner must remain compatible with Windows PowerShell 5.1 unless explicitly stated otherwise.
- Do not introduce PowerShell 7-only syntax, parameters, cmdlets, or .NET APIs without explicit approval.
- Code should also remain functional on supported PowerShell 7 versions where practical.
- When Windows PowerShell 5.1 and PowerShell 7 require different behavior, use version-aware handling rather than breaking either environment.
- Do not assume optional PowerShell modules are installed unless they are documented project dependencies.
- Prefer built-in PowerShell/.NET functionality where practical.
- Do not sacrifice readability or maintainability merely to support unnecessary legacy techniques.