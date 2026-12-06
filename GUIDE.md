# Pangolin Scales: the full guide

Everything Pangolin Scales does, in detail. For a quick introduction and the downloads, see the [README](README.md);
for building it yourself, [DEVELOPING.md](DEVELOPING.md).

## Tool groups
The left toolbar holds **tool groups**, as in Pangolin Paints. Each group has a hotkey shown as a keycap (1 to 6 by
default): pressing it picks the tool last used from that group, pressing it again cycles through the group's tools.
- Click a group's keycap to assign a hotkey (any letter or digit; Esc cancels, Backspace clears), rename or remove the group.
  A hotkey on a letter takes over that letter's single-key tool shortcut. Right-click the header for rename / remove.
- Drag a group by its header to move it up or down the toolbar. The + menu lists tools kind by kind (selection, drawing,
  shapes and text, eyedropper, view, switches), and a tool added to a group goes in beside the group's tools of the same kind.
- The **+** at the end of a group adds any tool, switch or **path operation** (union, subtract, intersect, exclude, combine,
  break apart, reverse, close or open, simplify, offset, object / stroke to path) to it; right-click one to take it out. Operation buttons
  act on the selection at once and are grayed out until enough objects are selected. The default **Path** group (6) holds
  the booleans; the hotkey of a group with operations but no tools repeats the operation last used from it.
- **Change Fill** and **Change Stroke** are operations too: each press steps through None, Solid, Linear gradient and Radial gradient.
  Selected objects each keep their own colors, a full round brings back colors and gradient stops, and with nothing selected it sets
  what new shapes get. In a group with tools they take their turn after the tools as the hotkey steps through them; in a group with no
  tools the hotkey repeats the last one used, so a group of its own steps the type with every press.
- **Switches** (Grid, Snap to Grid, Onion Skin) can sit among the tools. Clicking one turns it on and shows its settings in the
  options bar; picking a tool brings the tool's settings back, and the switch stays on. Click a switch that is on to see its settings
  again, and once more to turn it off. The default **View** group holds Hand, Zoom, Grid and Snap.
- A **color group** holds colors instead: the + of an empty group adds the current fill color or all the swatches. Clicking a color
  makes it the fill, of the selection or for new shapes; the group's hotkey steps through its colors; right-click removes one.
- **+ New Group** adds an empty group (up to 12). Workspaces > Default brings back the default groups.
- Groups are saved in `scales.cfg`.
- **Canvas mode** (Tab, or the button at the right of the menu bar) hides the toolbar, tabs, side panels and the panel under the
  canvas; a bar along the bottom shows each group as `[key] -> current tool`.
- **UI scale** (View > UI Scale): Auto sizes the interface to the screen the window is on, or a slider sets it from 50% to 500%.
  Nothing about the window limits the slider: the panels have a CSS `max-width` or `max-height`, so a very large interface keeps
  room for the canvas.

The options bar holds the current tool's settings only; its name, key and a hint on using it are at the left of the status bar.

The fill / stroke chips below the groups show the selection's paints (or those new shapes get); click one to edit it in
Properties.

## Workspaces
A workspace is a whole tool set-up: the groups, with their hotkeys, switches, operations and colors. The **Workspaces** menu
switches between the built-in Default, Illustration, Font Design and Animation and your own, which are `.scws` files in a
`workspaces` folder in the settings folder (next to the program when that folder can be written, otherwise your user data folder; `--version` prints which). Manage Workspaces saves the current set-up under a name or deletes a saved one; Import
and Export read and write a workspace file anywhere.

## The panel under the canvas
The bar under the canvas ends in a switch: **timeline**, **file browser** or hidden, which leaves just the bar. View > Timeline and
View > File Browser do the same. It starts hidden, and comes back as you left it.

**File browser**: thumbnails of the SVG drawings, fonts and images in a folder (`.png`, `.jpg`, `.webp`, `.bmp`, `.tga`, `.gif`, `.qoi`).
Double-click a folder to go into it. Right-click a file or folder to open it, show it in the system's file manager or copy
its path; right-click the empty space to open the folder being browsed in the file manager. Then drag a thumbnail:
| | on the canvas | on the tab bar, or double-click |
|-|-|-|
| SVG | adds its objects at that point, selected, as one undo step | opens it |
| Font | opens it | opens it |
| Image | becomes the tracing image, centered at that point | becomes the tracing image, fitted to the page |

## Animation
An SVG document can have frames. Each is a complete drawing of its own: nothing is tweened, and every tool works on the frame you
are on. The Frame menu and the timeline add, duplicate, delete and move frames.
- **Timeline**: a strip of thumbnails with tag bars above them. Click a frame to go to it, drag it to move it, double-click for its
  duration, right-click for a menu; the wheel scrolls.
- **Playback**: Enter plays and stops, through all frames or the tag picked in the timeline. Anything that edits stops it.
- **Tags** name a range of frames, with a direction (forward, reverse, ping-pong) and a color.
- **Onion skin**: the frames before and after this one drawn faintly under it, with how many and how strongly in the options bar.
- **Undo** is one list for the whole document. Undoing a change from another frame goes to that frame, and frame changes (new, delete,
  move, durations, tags) undo too.
- **Saving**: a document with one frame saves as a plain SVG, as it always has. With more, each frame is a top-level
  `<g data-pangolin-frame="DURATION_MS">` holding its objects, and tags are in `data-pangolin-tags` on the `svg` element. Frames after
  the first are `display="none"`, so a viewer without animation shows frame 1, and a discrete `<animate>` in each makes the
  file play in a browser.
- **Export** (Ctrl+Shift+E): a PNG of the current frame, a numbered PNG sequence (`name_0001.png`) or an animated GIF, for all frames or
  just the selected tag.

## SVG editing
- **Tools**: select (move, scale, rotate), node edit, pen (click for a straight line, drag for a curve; click the first point to close straight, drag it to close with a curve), freehand
  (fits smooth Bezier curves to your stroke), eraser, rectangle, ellipse, line, text, eyedropper, hand, zoom.
- **Sculpt** (U): a brush that moves the lines and edges under it, fading towards its edge. Corners stay corners, the moved part is fitted with
  a few curves when the stroke ends, and what the brush didn't reach keeps its exact points. Size, Strength and pen pressure are in the options bar.
- **Extend** (X): open lines show a mark on each end; press on one and drag to keep drawing from it, as part of the same object. A stroke that
  carries on in about the same direction joins without a kink. With Close Open Paths on, ending on the line's other end closes it.
- **Eraser** (E): drag over a shape to cut part of it away. Filled shapes keep a smooth, editable cut edge, and the rest of their outline
  keeps its original curves. Lines and outlines without a fill are split, so they stay lines. With a selection, only the selected objects
  are erased. The eraser end of a pen uses it from any tool that works on shapes, pressure sets the width, and a tool group's
  **Use for pen eraser** gives that end another tool instead, as in Pangolin Paints and Pixels. Text has to become a path first.
- **Nodes**: drag anchors and handles (handles mirror when a node is smooth, Alt breaks the symmetry), double click a segment to add a
  node, make nodes smooth or corner, delete nodes, move with the arrow keys. The **control points** tool (Shift+A) picks control points
  only, including ones lying on their anchor: where several overlap, click to step through them, then drag or use the arrow keys.
- **Style**: fill and stroke as none, solid, linear or radial gradient (stops, spread, draggable gradient handles on the canvas), with
  an HSV picker, RGB and alpha sliders, a hex field, swatches (their **Presets** button pastes web colors copied as text,
  such as `#264653, rgb(42, 157, 143), teal`, copies them as hex codes, and saves them as a preset of your own in the
  `palettes` folder) and recent colors, stroke width, caps, joins, dashes, opacity, even-odd fill, corner radius, exact X / Y / W / H.
- **Objects**: group / ungroup, z-order, lock and hide, duplicate, copy / paste (also as SVG text with other apps), flip, rotate 90,
  align and distribute, an objects panel (drag rows to reorder objects or move them in and out of groups; drop beside the
  list to cancel).
- **Path menu**: union, subtract, intersect, exclude, combine, break apart, reverse, close or open, simplify, offset in and out, stroke to path,
  object to path, text to outlines. Booleans keep untouched curves exact. Paths stay open unless you close them with the pen or
  turn on **Close Open Paths**, which lets freehand strokes close when they end near their start, and lets booleans and offset
  join the ends of open paths with a straight line. While it is off, union merges open paths into one path without closing
  them, and offset or any other boolean involving an open path is refused.
- **Text** with the bundled fonts and every installed TTF / OTF (the font button opens a searchable list, each name written
  in its own font; size is a slider).
  With the text tool, click a text object to edit it or drag it to move it. Text stays live until converted to outlines.
- **Grid**, snap to grid, a tracing image under or over the drawing, undo (100 steps).
- **Navigator** at the bottom of the right panel: the whole page with the visible area marked; click or drag to move the view (View > Navigator).
- **Files**: open and save SVG (paths, shapes, groups, transforms, `use`, gradients, inline CSS, `<style>` classes and ids, arcs,
  text / tspan), export at any scale, with or without a background. Unsupported elements (filters, masks, clip paths, images,
  patterns) are skipped and the status bar says so.

## Font editing
- Create a font, or open a `.ttf` / `.otf` (TrueType and CFF outlines, composites are flattened). A font document has the same
  interface as an SVG (every tool, the Object / Path / Text menus, the objects and properties panel) plus a **Font** menu and a
  font panel. Each glyph is a drawing of its own: shapes, groups, hidden and locked objects and its undo history stay with the
  glyph when you move to another one.
- The glyph's outline is everything visible as it is painted: fills, and strokes as their outline shape. Hide an object to leave it
  out.
- Metric guides on the canvas: baseline, x-height, cap height, ascender, descender, origin and advance width. The status bar shows
  the pointer in font units.
- Glyph grid with thumbnails and a filter, add whole character sets (A-Z, a-z, digits, punctuation, ASCII, Latin-1), edit glyph name,
  code point and advance width, center a glyph, fit the advance to the outline.
- **Fix direction** orients contours the TrueType way, **Remove overlap** merges overlapping strokes into clean outlines. Overlap
  removal also runs on export (switchable).
- A preview line sets any text in the font being edited. Export writes a TrueType file (`glyf`, `cmap`, `head`, `hhea`, `hmtx`,
  `loca`, `maxp`, `name`, `OS/2`, `post`, `kern`); cubic curves are converted to quadratics.

## Shortcuts (F1, or Help > Keyboard Shortcuts in the app)
| | |
|-|-|
| 1 - 6 | tool groups (press again to cycle) |
| Tab | canvas mode |
| V / A / Shift+A / P / B | select / node edit / control points / pen / freehand (F also works) |
| R / O / L / T / I | rectangle / ellipse / line / text / eyedropper |
| E, [ / ] | eraser, smaller / bigger eraser |
| U, [ / ] | sculpt, smaller / bigger brush |
| X | extend a line from its end |
| H, Space (hold), middle drag | pan |
| Wheel, Ctrl+= / Ctrl+- (or + / -) | zoom |
| Ctrl+0 / Ctrl+1 / Ctrl+2 | fit to window / 100% / 200% |
| Ctrl+Z / Ctrl+Shift+Z | undo / redo |
| Ctrl+C, X, V, J | copy, cut, paste, duplicate |
| Ctrl+A / Ctrl+D (or Ctrl+Shift+A) | select all / deselect |
| Ctrl+G / Ctrl+Shift+G | group / ungroup |
| PgUp, PgDn, Home, End | raise, lower, to front, to back |
| Ctrl+Alt+= / Ctrl+Alt+- / Ctrl+Alt+8 | union / subtract / intersect |
| Ctrl+K / Ctrl+Shift+K | combine / break apart |
| Ctrl+; / Ctrl+Shift+; | grid / snap |
| Alt+N | new frame |
| , / . | previous / next frame |
| Shift+, / Shift+. | first / last frame |
| Enter | play or stop (the pen tool has Enter for itself) |
| Alt+O | onion skin |
| Ctrl+S / Ctrl+Shift+S / Ctrl+Shift+E | save / save as / export |
| Shift while dragging | keep proportions, 15 degree steps |
| Alt while dragging | draw from the center, break handle symmetry |
| [ and ] (font mode) | previous / next glyph |
| F1 | the list of shortcuts |

## Customising the interface
The interface is laid out and styled with CSS through [OdinUI](https://gitlab.com/patrick.pixelshuffle/odinui), like Pangolin
Paints and with the same color variables. The default theme is [assets/ui/theme.css](assets/ui/theme.css). To change it,
create `theme.css` in the settings folder (next to the program when that folder can be written, otherwise your user data folder; `--version` prints which): it is applied on top of the default theme and reloaded while the program runs,
so it only needs what you change.

```css
:root   { --accent: #6aa8ff; --accent-tint: rgba(106, 168, 255, 0.22); --panel: #1f2430; }
#body   { flex-direction: row-reverse; }   /* tools on the right, objects and properties on the left */
#right  { width: 300px; }
#objects { flex-basis: 50%; }               /* a taller object list */
```

The color variables in `:root` also drive the parts the program draws itself (object list, properties, glyph grid,
dialogs, menus). Icons are SVG files in `assets/icons`, drawn by the document renderer at the screen's resolution, and
behave like a font in CSS (`font-family: icons`), so `color` and `font-size` style them like text.

## Known limits
- Fonts: simple glyphs only on export (composites are flattened on import), no hinting, no kerning editor (the `kern` table is only written if
  pairs exist), imports at most 3000 glyphs of a font, and undo history is per glyph. Fix direction turns a glyph whose contours
  it changes back into a single path.
- SVG: `tspan` color overrides, text on a path, clip paths, masks, filters, patterns and embedded images are not supported.

## AI agents
AI agents such as Claude can use Pangolin Scales as an API, through the [Model Context Protocol](https://modelcontextprotocol.io)
or plain HTTP. There are two ways to connect one.

### Local API: the app you have open
Turn on **Edit > Preferences > Local API access for AI agents**. While it's on, the app answers on
`http://127.0.0.1:7842`, an address only this computer can reach. Web pages can't use it, and it's off until you turn it on.
The agent works on the drawing in front of you, so you watch each change as it happens, and Edit > Undo takes back
anything it did. The status bar says what the agent just did.

Nothing needs installing: click **Copy for agent** in Preferences and paste the sentence to your agent. It tells the
agent the address, and the agent reads the instructions from the app itself (`GET http://127.0.0.1:7842/` explains every
tool and how to call it, with `curl` examples). Agents that speak MCP can use `http://127.0.0.1:7842/mcp` instead, for
example `claude mcp add --transport http pangolin-scales http://127.0.0.1:7842/mcp`. Each Pangolin app has its own port
(Pixels 7840, Paints 7841, Scales 7842); change it in Preferences if another program already uses it.

### MCP: the agent starts its own copy
An MCP client can start the program itself with `--mcp` and talk to it over standard input and output:

- `PangolinScales --mcp` runs with no window. The agent gets its own drawings and fonts to work on. Your settings are read,
  and nothing of yours is changed. Good for automation, such as working through a folder of files.
- `PangolinScales --mcp --show` opens the usual window as well. The window closes when the agent's session ends, asking first
  if anything is unsaved.

To add it to Claude Code (use the full path to the program; on Windows `PangolinScales-console.exe`, on macOS
`PangolinScales.app/Contents/MacOS/PangolinScales`):

```sh
claude mcp add pangolin-scales -- /path/to/PangolinScales --mcp
```

Other MCP clients (Claude Desktop and so on) take the same command in their settings:

```json
{ "mcpServers": { "pangolin-scales": { "command": "/path/to/PangolinScales", "args": ["--mcp"] } } }
```

### What the agent can do
Both ways offer the same tools:

| Tool | What it does |
|---|---|
| `document_info` | The drawing or font as JSON: size, the objects (with bounds, fill and stroke), selection, frames, font metrics |
| `get_image`, `read_pixels`, `get_svg` | See it (a PNG), read exact pixel colors, or read the exact geometry as SVG |
| `list_operations`, `run_operations` | Arrange, align, booleans, offset and simplify, styles, transforms, frames, page size and export. A list of them runs as one undo step, and if one fails the document is put back |
| `add_shape`, `add_path`, `add_text`, `import_svg` | Rectangles, ellipses, polygons, stars, lines; paths from SVG path data; text; whole SVG snippets |
| `select_objects`, `set_style`, `transform_objects`, `update_object` | Change what's there: fill, stroke, dashes, gradients, move, scale, rotate |
| `new_font`, `list_glyphs`, `select_glyph`, `get_glyph`, `set_glyph`, `add_glyphs`, `set_font_info`, `preview_text` | Fonts: draw glyphs from SVG path data, set metrics, preview text in the font |
| `new_document`, `open_document`, `save_document`, `export_image` | Files: SVG, TTF, PNG and GIF |
| `list_documents`, `switch_document`, `close_document`, `undo`, `redo`, `history` | Open documents and history: `history` lists the agent's changes, and `undo` can go back to just after one |

Each tool call that changes the drawing is one step in Edit > Undo.

## License
BSD 3-Clause. See [LICENSE](LICENSE).
