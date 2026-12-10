## THEMES

This file defines the supported theme names and how visual roles map to the terminal's 16-color ANSI palette. UI and feature guidance should describe semantic roles, not hard-code a theme's colors. Keep these mappings aligned with the current renderer.

### SUPPORTED THEMES

| Theme | Background | Default text |
| --- | --- | --- |
| Transylvania (Default) | Black | White |
| Old-School | Blue | Gray |
| Dracula | `#282A36` (rendered as ANSI Black `#21222C`) | ANSI White `#F8F8F2` |
| Monokai | ANSI Black `#2D2A2E` | ANSI White `#FCFCFA` |
| Catppuccin | Mocha ANSI Black `#1E1E2E` | Mocha ANSI White `#CDD6F4` |

Dracula uses the official [Dracula Classic ANSI palette](https://draculatheme.com/spec). The intended canvas background is `#282A36`; the renderer cannot emit that RGB value and uses the ANSI Black slot (`#21222C`) as an approximation. Likewise, the canonical selection color (`#44475A`) is approximated with ANSI Bright Black (`#6272A4`). The renderer selects named ANSI colors rather than RGB values, so exact slot colors depend on the terminal emulator using Dracula's ANSI palette.

Monokai uses the [Monokai Pro ANSI palette](https://terminalthemes.com/themes/monokai-pro). Its semantic roles map to the ANSI slots for background `#2D2A2E`, foreground `#FCFCFA`, red `#FF6188`, green `#A9DC76`, yellow `#FFD866`, orange `#FC9867`, purple `#AB9DF2`, cyan `#78DCE8`, and subdued text `#727072`.

Catppuccin uses the official [Mocha palette](https://catppuccin.com/palette/). Its semantic roles map to ANSI slots for background `#1E1E2E`, text `#CDD6F4`, selection/subdued text `#45475A`, red `#F38BA8`, green `#A6E3A1`, yellow `#F9E2AF`, blue `#89B4FA`, pink `#F5C2E7`, mauve `#CBA6F7`, and teal `#94E2D5`.

As with Dracula, the renderer uses named ANSI colors rather than RGB values. Set the terminal emulator's ANSI palette to the selected theme for its colors to match exactly; otherwise the renderer uses the nearest available ANSI slots.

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

| Visual role | Monokai Pro ANSI slot | Renderer color | Catppuccin Mocha ANSI slot | Renderer color |
| --- | --- | --- | --- | --- |
| Default text | White `#FCFCFA` | Gray | White `#CDD6F4` | Gray |
| Canvas background | Black `#2D2A2E` | Black | Black `#1E1E2E` | Black |
| Selection and subdued text | Bright Black `#727072` | DarkGray | Bright Black `#45475A` | DarkGray |
| Error and alert | Red `#FF6188` | Red | Red `#F38BA8` | Red |
| Warning | Yellow `#FFD866` | Brown | Yellow `#F9E2AF` | Brown |
| Success and healthy state | Green `#A9DC76` | Green | Green `#A6E3A1` | Green |
| Application identity, navigation, and headings | Cyan `#78DCE8` | Cyan | Cyan `#94E2D5` | Cyan |
| Action/input emphasis and activity | Blue `#FC9867` | Blue | Bright Magenta `#F5C2E7` | BrightMagenta |
| Purple accent | Magenta `#AB9DF2` | Magenta | Magenta `#CBA6F7` | Magenta |

- Dracula maps the renderer's default White text to ANSI White, and its subdued Gray text to ANSI Bright Black.
- Dracula maps bright red, yellow, green, cyan, magenta, and blue roles to the corresponding regular ANSI slots listed above.
- Selected rows use white text on ANSI Bright Black in Dracula, Monokai, and Catppuccin. Transylvania (Default) and Old-School use black text on a white background.
- Monokai maps action emphasis to ANSI Blue (orange) and purple accents to ANSI Magenta.
- Catppuccin maps action emphasis to ANSI Bright Magenta (pink) and purple accents to ANSI Magenta (mauve).
- Monokai and Catppuccin use the dark-theme selection style: white text on ANSI Bright Black.
- Input contents remain black on a white background; input borders and accents use the active theme's action/input color mapping.
