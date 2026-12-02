# IDEAS for INTUNER

## UI

## Device-related actions
### Sync devices from Device Sync Age
Not implemented in 0.4.1; the existing Device Lookup sync action is separate.

* [ ] Added by BRWI on 2026-11-26: In **Reports -> Device Reports -> Device Sync Age -> Windows**, offer an action to trigger an Intune sync for devices needing a check-in.
* [ ] Define the sync-age threshold and let the operator review target devices and confirm before sending sync requests.
* [ ] Verify required Microsoft Graph permissions and Intune RBAC; read-only access is insufficient. Reuse the existing device-sync implementation and its permission checks where applicable rather than assuming a generic ReadWrite scope.
* [ ] Show per-device request outcomes and distinguish a sync request being accepted from a device actually completing its check-in.


## Graph Query optimization
* [ ] Analyze Graph queries across the project for execution-time improvements.
* [ ] If an optimization reduces functionality or coverage, explain the trade-off and obtain approval rather than implementing it silently.


## Report cleanup
* [ ] Review each report category for duplicates or overlapping reports.
* [ ] Explain which overlapping reports offer the least distinct value before proposing removal.

## Put a PC in BitLocker recovery mode
* [ ] Investigate whether a supported action exists, its device impact, and required permissions before considering implementation. Do not treat this as an existing capability.

## Check if Apps are updated
* [x] Implemented by BRWI on 2026-11-24: Windows report compares explicitly mapped Intune Win32 packages and discovered device versions against the public winget catalog.

## Additional feature ideas
* [ ] Added by BRWI on 2026-11-24: Device troubleshooting dashboard combining compliance failures, recent sync, failed apps, and policies. The existing tenant-level Operational Overview is not a per-device troubleshooting dashboard.
* [ ] Added by BRWI on 2026-11-24: Update readiness report for Windows devices nearing end of support or missing a required version. The Operational Overview already includes an unsupported-Windows-release metric; a dedicated readiness report remains proposed.
* [ ] Added by BRWI on 2026-11-24: Assignment explorer showing user or device targeting, including groups and filters. Existing device assignment lookup and app assignment audit provide related functionality; assess remaining gaps before adding a separate explorer.
* [ ] Added by BRWI on 2026-11-24: Stale device report with configurable check-in thresholds. Device Sync Age and Operational Overview already provide related check-in reporting; review overlap first.
* [x] Implemented by BRWI on 2026-11-26: Export captured report tables and count summaries as UTF-8 CSV files directly to the configured Downloads folder, without overwriting existing files. **C** opens a result screen showing saved paths or errors; returning restores the report page. All loaded pages are included, but plain-text metrics and warnings are not exported.
* [ ] Added by BRWI on 2026-11-24: Before-and-after snapshots to compare Intune configurations over time.