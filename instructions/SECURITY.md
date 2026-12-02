## SECURITY

These requirements apply during all AI modes.

- Never hard-code or expose credentials, access tokens, refresh tokens, client secrets, certificate private keys, tenant secrets, or other authentication material.
- Never write access tokens or sensitive authentication data to terminal output, logs, CSV exports, temporary files, or documentation.
- Apply least privilege to Microsoft Graph permissions.
- Validate externally supplied values before using them in file paths, commands, Microsoft Graph URIs, filters, or queries.
- Do not dynamically execute user-controlled strings as PowerShell code.
- Do not weaken certificate validation.
- Do not weaken TLS validation.
- Do not bypass authentication checks.
- Do not bypass permission/scope checks.
- Do not weaken existing security safeguards merely to make a feature work.
- Do not silently elevate privileges.
- Treat information retrieved from Microsoft Graph as tenant data.
- Do not expose sensitive tenant data unnecessarily.
- Avoid writing sensitive information to temporary files.
- When temporary files are required, minimize their lifetime and scope.