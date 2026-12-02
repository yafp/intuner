## MICROSOFT GRAPH

### CONNECTION & PERMISSIONS

- Users can establish a Microsoft Graph connection before launching Intuner, but do not have to.
- With no active connection, startup offers an explicit Y/N sign-in prompt; it does not sign in without user approval.
- Startup refreshes delegated sessions using already-consented `.default` permissions and retains existing app-only sessions.
- About Intuner shows scopes present in the current session. Its **M** action opens a separate missing-scope request, and **R** reconnects after approval.
- Individual feature operations must not silently request additional permissions.
- Before every Microsoft Graph operation:
  - Verify that an active connection exists.
  - Verify that all scopes required by the operation are available.
- If validation fails, abort the operation without executing the Graph request.
- Clearly inform the user:
  - When no connection exists, or
  - Which required scope(s) are missing.
- Apply the principle of least privilege when defining Microsoft Graph permissions.
- Do not silently switch between delegated and application permission models.

### GRAPH REQUESTS

- Use existing centralized Graph request functions/helpers wherever available.
- Do not implement feature-specific Graph request logic when an existing common Graph layer can perform the operation.
- Avoid unnecessary repeated Microsoft Graph requests.
- Reuse already-loaded data when it is still valid for the requested operation.
- Follow `@odata.nextLink` whenever the operation requires the complete result set.
- Never silently treat only the first Microsoft Graph response page as the complete dataset.
- Handle Microsoft Graph throttling (`HTTP 429`) using returned `Retry-After` guidance where available.
- Handle transient API/service failures appropriately.
- Treat authentication, authorization, throttling, transient service problems, invalid requests, and application errors as distinct failure types where practical.
- Do not retry permanent authorization or validation failures as though they were transient.
- Avoid uncontrolled or infinite retry loops.
- Use `$select`, `$filter`, `$expand`, or other Microsoft Graph query capabilities where appropriate to reduce unnecessary data transfer, provided this does not alter required behavior.
- Do not assume a property exists merely because it was returned for another tenant, object type, platform, API version, or request.
- Handle missing and `$null` Graph properties safely.
- Preserve partial-result awareness where an API operation cannot guarantee a complete dataset.
- Do not silently present known partial results as complete results.

### GRAPH API VERSIONS

- Prefer Microsoft Graph `v1.0` when it provides the required functionality.
- Use Microsoft Graph `beta` only when the required functionality is unavailable or insufficient in `v1.0`.
- Do not replace an existing `v1.0` request with `beta` without a functional reason.
- Do not replace an existing `beta` request with `v1.0` unless response and feature compatibility have been verified.
- Keep API-version selection explicit.
- Do not assume response schemas are identical between `v1.0` and `beta`.
- When a feature depends on `beta` behavior, preserve that requirement unless a verified supported alternative exists.

### GRAPH WRITE OPERATIONS

- Treat Microsoft Graph write/delete/action requests differently from read-only requests.
- Do not introduce a destructive or state-changing Graph operation when the requested functionality is read-only.
- State-changing operations must:
  - Validate the target object.
  - Validate required scopes.
  - Use the minimum required permission.
  - Handle API failure explicitly.
  - Never report success when Microsoft Graph returned a failure.
- Potentially destructive operations must require an explicit user action in the UI.
- Bulk destructive operations require an explicit confirmation step unless the user has specifically approved another interaction model.
- Do not silently perform additional changes beyond the operation selected by the user.
