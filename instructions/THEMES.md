## THEMES

This file defines the supported theme names and how visual roles map to the terminal's 16-color ANSI palette. UI and feature guidance should describe semantic roles, not hard-code a theme's colors. Keep these mappings aligned with the current renderer.

### SUPPORTED THEMES

| Theme | Background | Default text |
| --- | --- | --- |
| Dracula | `#282A36` (rendered as ANSI Black `#21222C`) | ANSI White `#F8F8F2` |
| Gray-ish | DarkGray | Black |
| Monokai | ANSI Black `#2D2A2E` | ANSI White `#FCFCFA` |
| Old-School | Blue | Gray |
| Redmondish | ANSI White | ANSI Black |
| Transylvania | Black | White |

Dracula is the default for new installations or when no valid saved theme is available. An explicit saved theme is retained.
List themes alphabetically by theme name in Settings.

Dracula uses the official [Dracula Classic ANSI palette](https://draculatheme.com/spec). The intended canvas background is `#282A36`; the renderer cannot emit that RGB value and uses the ANSI Black slot (`#21222C`) as an approximation. Likewise, the canonical selection color (`#44475A`) is approximated with ANSI Bright Black (`#6272A4`). The renderer selects named ANSI colors rather than RGB values, so exact slot colors depend on the terminal emulator using Dracula's ANSI palette.

Monokai uses the [Monokai Pro ANSI palette](https://terminalthemes.com/themes/monokai-pro). Its semantic roles map to the ANSI slots for background `#2D2A2E`, foreground `#FCFCFA`, red `#FF6188`, green `#A9DC76`, yellow `#FFD866`, orange `#FC9867`, purple `#AB9DF2`, cyan `#78DCE8`, and subdued text `#727072`.

Redmondish uses ANSI White for its canvas and ANSI Black for default text. Selection uses black text on ANSI Bright Blue; action emphasis uses ANSI Blue, while headings, links, and application identity use ANSI Bright Blue. The renderer uses named ANSI colors rather than RGB, so the exact shades depend on the terminal emulator's ANSI palette.

Gray-ish uses ANSI DarkGray for its canvas, black for neutral text, ANSI Bright Yellow for focus and action keys, and black text on ANSI Gray for selected rows. Unmapped foreground roles use white.

Existing saved `Transylvania (Default)` preferences are mapped to Transylvania, `Solarized Light` to Dracula, and `Catppuccin` to Redmondish.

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

| Visual role | Monokai Pro ANSI slot | Renderer color | Redmondish ANSI slot | Renderer color |
| --- | --- | --- | --- | --- |
| Default text | White `#FCFCFA` | Gray | Black | Black |
| Canvas background | Black `#2D2A2E` | Black | White | White |
| Selection and subdued text | Bright Black `#727072` | DarkGray | Bright Blue selection / subdued text | Black on BrightBlue / DarkGray |
| Error and alert | Red `#FF6188` | Red | Bright Red | BrightRed |
| Warning | Yellow `#FFD866` | Brown | Bright Yellow | BrightYellow |
| Success and healthy state | Green `#A9DC76` | Green | Bright Green | BrightGreen |
| Application identity, navigation, and headings | Cyan `#78DCE8` | Cyan | Bright Blue | BrightBlue |
| Action/input emphasis and activity | Blue `#FC9867` | Blue | Blue | Blue |
| Additional blue accent | Magenta `#AB9DF2` | Magenta | Bright Blue | BrightBlue |

- Dracula maps the renderer's default White text to ANSI White, and its subdued Gray text to ANSI Bright Black.
- Dracula maps bright red, yellow, green, cyan, magenta, and blue roles to the corresponding regular ANSI slots listed above.
- Selected rows use white text on ANSI Bright Black in Dracula and Monokai. Transylvania and Old-School use black text on a white background; Redmondish uses black text on ANSI Bright Blue.
- Old-School search matches use black text on ANSI Bright Yellow, including within selected rows.
- Monokai maps action emphasis to ANSI Blue (orange) and its purple accent to ANSI Magenta.
- Redmondish maps action emphasis to ANSI Blue and structural highlights to ANSI Bright Blue. Semantic status colors remain distinct.
- Input contents remain black on a white background; input borders and accents use the active theme's action/input color mapping.
