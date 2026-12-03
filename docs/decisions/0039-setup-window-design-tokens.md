# 0039: Shared design tokens for the setup window

Date: 2026-12-03. Status: decided.

## Decision

The setup window shares one set of status and surface colours, text roles, insets, and corner
radii in [WindowDesign.swift](../../Apps/RightHere/WindowDesign.swift). It follows the grouped
macOS settings layout chosen in [0029](0029-the-window-looks-like-a-settings-window-of-macos-26.md):
a 24-point separation between sections and 8 points between a heading and its group. Related
spacing is shared by the individual pages. Frame sizes, grid positions, and divider widths describe
component geometry.

Navigation uses the system body style and page titles use the system title style. The sidebar
badge uses the system caption style, and paths stay proportional so joined scripts render correctly.
The editable configuration and argument fields share named text sizes with their AppKit views.
Status colours are paired with text or symbols. Diff lines retain their explicit plus and minus
prefixes and use foreground colours chosen separately for light and dark editor backgrounds.
Navigation arrows use directional SF Symbols that follow the window's locale.

Copying the existing literal values into page-specific styles would leave the app with the same
competing text sizes and spacing. Adopting a new window chrome would change working keyboard and
pointer interactions. The existing native controls remain the basis of the window.

The [window style check](../../script/verify_window_styles.py) checks the setup window for literal
style values, fixed-direction navigation symbols, and the control styles covered by 0029 and
[0034](0034-reconcile-the-window-on-current-main.md).

## Evidence

Offscreen captures cover the eight setup pages at the default window size in both appearances.
The Config proposal's diff uses the system editor background. Its sampled background is white
in light appearance and approximately RGB 30/30/30 in dark appearance. The four foreground and
background contrast ratios, calculated from the token values and those samples, are approximately
7.3:1 and 7.0:1 in light appearance and 9.6:1 and 7.7:1 in dark appearance.

Right-to-left captures of the Finder Menu editor and the Checks gallery cover Arabic, Persian,
Hebrew and Urdu. Both pages show forward actions pointing left. The window style check flags
both original symbol names in the earlier tree.
