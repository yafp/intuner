## VERSIONING

- Released milestones use `0.5.0`, `0.6.0`, and subsequent milestone versions.
- Development builds between milestones use the previous milestone's major/minor prefix and local build time: `0.4.YYYYMMDD-hhmmss`.
- Store a development version as numeric `ModuleVersion = '0.4.YYYYMMDD.hhmmss'` in `src\Intuner.psd1`; the application displays the fourth component as a six-digit hyphenated time. Milestones use their three-component version.
- Set the timestamp when producing a build, not when starting the application. Keep the launcher header and README version synchronized with the displayed version.
