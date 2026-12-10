## THEMES

This file defines the supported theme names and how visual roles map to the terminal's 16-color ANSI palette. UI and feature guidance should describe semantic roles, not hard-code a theme's colors. Keep these mappings aligned with the current renderer.

### SUPPORTED THEMES

| Theme | Background | Default text |
| --- | --- | --- |
| Transylvania (Default) | Black | White |
| Old-School | Blue | Gray |
| Dracula | `#282A36` (rendered as ANSI Black `#21222C`) | ANSI White `#F8F8F2` |

Dracula uses the official [Dracula Classic ANSI palette](https://draculatheme.com/spec). The intended canvas background is `#282A36`; the renderer cannot emit that RGB value and uses the ANSI Black slot (`#21222C`) as an approximation. Likewise, the canonical selection color (`#44475A`) is approximated with ANSI Bright Black (`#6272A4`). The renderer selects named ANSI colors rather than RGB values, so exact slot colors depend on the terminal emulator using Dracula's ANSI palette.

An existing saved `Solarized Light` preference is mapped to `Dracula` when loaded.

### SEMANTIC COLOR MAPPINGS

The Dracula hex values below are from the official ANSI palette. The renderer maps its existing semantic colors to the corresponding ANSI slots.

| Visual role | Canonical Dracula color | Rendered ANSI token and value | Renderer color |
| --- | --- | --- | --- |
| Default text and neutral labels | `#F8F8F2` | AnsiWhite `#F8F8F2` | Gray |
| Canvas background | `#282A36` | AnsiBlack `#21222C` | Black |
| Selection and subdued text | `#44475A` | AnsiBrightBlack `#6272A4` | DarkGray |
| Error and alert | `#FF5555` | AnsiRed `#FF5555` | Red |
| Warning | `#F1FA8C` | AnsiYellow `#F1FA8C` | Brown |
| Success and healthy state | `#50FA7B` | AnsiGreen `#50FA7B` | Green |
| Application identity, navigation, and headings | `#8BE9FD` | AnsiCyan `#8BE9FD` | Cyan |
| Action/input emphasis and activity | `#FF79C6` | AnsiMagenta `#FF79C6` | Magenta |
| Purple accent | `#BD93F9` | AnsiBlue `#BD93F9` | Blue |

- Dracula maps the renderer's default White text to ANSI White, and its subdued Gray text to ANSI Bright Black.
- Dracula maps bright red, yellow, green, cyan, magenta, and blue roles to the corresponding regular ANSI slots listed above.
- Selected rows use white text on ANSI Bright Black in Dracula. Other themes use black text on a white background.
- Input contents remain black on a white background; input borders and accents use the active theme's action/input color mapping.
