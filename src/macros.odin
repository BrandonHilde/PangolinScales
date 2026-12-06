package pangolin

import "core:fmt"
import "core:math"
import "core:reflect"
import "core:slice"
import "core:strings"

// Node macros: Scales' side. The graph, its file format and the interpreter are shared (shared_macro.odin,
// shared_macro_io.odin); here are the nodes Scales offers and the code that runs them. See PangolinShared/MacroPlan.md.
// The MCP server (shared_mcp.odin) offers the same nodes to AI agents as its operations.
//
// Node ids: cmd.<Cmd> runs a command that needs no settings; the rest (object.*, style.*, shape.*, image.*, frame.*,
// path.*, font.*, file.*) stand in for things that otherwise need a window or the mouse, with their settings.
// Every node runs without opening a window or a file picker.

macro_app_id :: proc() -> string {
	return "scales"
}

macro_dir :: proc() -> string {
	return fmt.tprintf("%smacros/", gfx_data_dir())
}

// A number about the open document, for the Document Info node (MACRO_INFO order): the page size, how many objects
// the drawing has (top level), the first selected one's number (1 is the backmost, 0: nothing selected), the frames.
macro_info :: proc(what: int) -> f64 {
	d := doc
	if d == nil do return 0
	switch what {
	case 0:
		return f64(d.w)
	case 1:
		return f64(d.h)
	case 2:
		return f64(len(d.root.children))
	case 3:
		for c, i in d.root.children do if sel_has(d, c.uid) do return f64(i + 1)
		return 0
	case 4:
		return f64(len(d.frames))
	case 5:
		return f64(d.active_frame + 1)
	}
	return 0
}

macro_preview :: proc(r: Rect) {
	ctl_well(r)
}

macro_renamed :: proc(old, new: string) {}

// Values for a Text setting to pick from: "objects" lists the drawing's object names, frontmost first, each once.
macro_suggest :: proc(what: string) -> []string {
	out := make([dynamic]string, context.temp_allocator)
	d := doc
	if what != "objects" || d == nil do return out[:]
	objs := all_objects(d)
	#reverse for n in objs {
		name := strings.clone(name_str(&n.name), context.temp_allocator)
		seen := false
		for o in out do if strings.equal_fold(o, name) do seen = true
		if !seen && name != "" do append(&out, name)
	}
	return out[:]
}

// A copy of the document where the Document wire splits: each branch starts from it.
Macro_Snap :: struct {
	s:   Doc_State, // every frame, the tags and the page size
	sel: []u32,
}

// A copy of a state that holds every frame (state_take_frames).
state_clone_frames :: proc(s: ^Doc_State) -> Doc_State {
	out := s^
	out.frames = make([]Frame, len(s.frames))
	for f, i in s.frames do out.frames[i] = Frame{root = node_clone(f.root), duration = f.duration, thumb_ver = -1}
	out.tags = slice.clone(s.tags)
	return out
}

macro_snapshot :: proc() -> rawptr {
	if doc == nil do return nil
	sn := new(Macro_Snap)
	sn^ = {state_take_frames(doc), slice.clone(doc.sel[:])}
	return sn
}

macro_restore :: proc(p: rawptr) {
	sn := (^Macro_Snap)(p)
	d := doc
	state_restore(d, state_clone_frames(&sn.s))
	clear(&d.sel)
	for u in sn.sel do if node_find(d.root, u) != nil do append(&d.sel, u)
	if d.font != nil do font_sync(d)
}

macro_snapshot_free :: proc(p: rawptr) {
	sn := (^Macro_Snap)(p)
	state_free(&sn.s)
	delete(sn.sel)
	free(sn)
}

// ---------------------------------------------------------------------------
// Catalogue
// ---------------------------------------------------------------------------

Macro_Cmd :: struct {
	cmd:  Cmd,
	cat:  string,
	name: string,
}

// Commands that are nodes as they are.
MACRO_CMDS := [?]Macro_Cmd {
	{.Cut, "Edit", "Cut"},
	{.Copy, "Edit", "Copy"},
	{.Paste, "Edit", "Paste"},
	{.Paste_In_Place, "Edit", "Paste in Place"},
	{.Duplicate, "Edit", "Duplicate"},
	{.Delete, "Edit", "Delete"},
	{.Select_All, "Select", "Select All"},
	{.Deselect, "Select", "Deselect"},
	{.Group, "Object", "Group"},
	{.Ungroup, "Object", "Ungroup"},
	{.Raise, "Object", "Raise"},
	{.Lower, "Object", "Lower"},
	{.To_Front, "Object", "Bring to Front"},
	{.To_Back, "Object", "Send to Back"},
	{.Flip_H, "Object", "Flip Horizontal"},
	{.Flip_V, "Object", "Flip Vertical"},
	{.Rotate_CW, "Object", "Rotate 90 CW"},
	{.Rotate_CCW, "Object", "Rotate 90 CCW"},
	{.Align_Left, "Align", "Align Left"},
	{.Align_Center, "Align", "Align Centers Horizontally"},
	{.Align_Right, "Align", "Align Right"},
	{.Align_Top, "Align", "Align Top"},
	{.Align_Middle, "Align", "Align Middles Vertically"},
	{.Align_Bottom, "Align", "Align Bottom"},
	{.Distribute_H, "Align", "Distribute Horizontally"},
	{.Distribute_V, "Align", "Distribute Vertically"},
	{.Object_To_Path, "Path", "Object to Path"},
	{.Stroke_To_Path, "Path", "Stroke to Path"},
	{.Union, "Path", "Union"},
	{.Subtract, "Path", "Subtract"},
	{.Intersect, "Path", "Intersect"},
	{.Exclude, "Path", "Exclude"},
	{.Combine, "Path", "Combine"},
	{.Break_Apart, "Path", "Break Apart"},
	{.Reverse, "Path", "Reverse Direction"},
	{.Close_Or_Open, "Path", "Close or Open Path"},
	{.Simplify, "Path", "Simplify"},
	{.Offset_Out, "Path", "Offset Outward"},
	{.Offset_In, "Path", "Offset Inward"},
	{.Text_To_Outlines, "Path", "Text to Outlines"},
	{.Change_Fill, "Style", "Change Fill Type"},
	{.Change_Stroke, "Style", "Change Stroke Type"},
	{.Fit_Page_To_Content, "Page", "Fit Page to Content"},
	{.Frame_New, "Frame", "New Frame"},
	{.Frame_Dup, "Frame", "Duplicate Frame"},
	{.Frame_Del, "Frame", "Delete Frame"},
	{.Frame_Left, "Frame", "Move Frame Left"},
	{.Frame_Right, "Frame", "Move Frame Right"},
	{.Frame_Prev, "Frame", "Previous Frame"},
	{.Frame_Next, "Frame", "Next Frame"},
	{.Frame_First, "Frame", "First Frame"},
	{.Frame_Last, "Frame", "Last Frame"},
	{.Font_Fix_Direction, "Font", "Fix Contour Direction"},
	{.Font_Remove_Overlap, "Font", "Remove Overlap"},
}

// Commands whose windows ask for settings: a node with those settings stands in for them.
MACRO_CMD_NODES := [?]struct {
	cmd: Cmd,
	id:  string,
} {
	{.Page_Size, "image.Canvas_Size"},
	{.Frame_Props, "frame.Duration"},
	{.Save, "file.Save"},
	{.Export, "file.Export"},
	{.Font_Export, "file.Export"},
}

// Commands that are not nodes: they ask for a file, open a window, only change the view or a setting of the app, step
// to another glyph (its own undo history), or would undo the macro itself.
MACRO_CMD_EXCLUDED := [?]Cmd {
	.New, .New_Font, .Open, .Save_As, .Recent_Clear, .Close_Doc, .Quit, .Undo, .Redo,
	.Fit_View, .Actual_Size, .Zoom_200, .Zoom_In, .Zoom_Out, .Toggle_Grid, .Toggle_Snap, .Toggle_Canvas_Mode,
	.Toggle_Close_Paths, .Toggle_Onion, .Toggle_Timeline, .Toggle_Files, .Toggle_Navigator, .UI_Scale,
	.Trace_Load, .Trace_Clear, .Trace_More, .Trace_Less, .Font_Add_Glyphs, .Font_Prev_Glyph, .Font_Next_Glyph,
	.Play, .Tags, .Shortcuts, .About, .Preferences, .Ws_Manage, .Ws_Import, .Ws_Export,
}

ANCHOR_KEYS := [9]string{"top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom", "bottom-right"}
OBJECT_PICKS := [9]string{"name", "all named", "number", "top", "bottom", "above", "below", "all", "kind"}
OBJECT_KINDS := [5]string{"path", "rect", "ellipse", "text", "group"}
PAINT_KINDS := [4]string{"solid", "none", "linear", "radial"}
CAP_KEYS := [4]string{"keep", "butt", "round", "square"}
JOIN_KEYS := [4]string{"keep", "miter", "round", "bevel"}
PATTERN_KEYS := [5]string{"keep", "solid", "dashed", "dotted", "dash-dot"}
AREA_MODES := [2]string{"inside", "touching"}
FILL_RULES := [2]string{"nonzero", "evenodd"}
EXPORT_KINDS := [5]string{"png", "svg", "png sequence", "gif", "ttf"}

@(private = "file")
cat: [dynamic]Macro_Def

@(private = "file")
cmd_is_node: #sparse [Cmd]bool

macro_catalogue :: proc() -> []Macro_Def {
	if len(cat) == 0 do macro_catalogue_build()
	return cat[:]
}

// The id of command `c`'s node, if it has one that needs no settings.
macro_cmd_id :: proc(c: Cmd) -> (string, bool) {
	macro_catalogue()
	if !cmd_is_node[c] do return "", false
	return fmt.tprintf("cmd.%v", c), true
}

@(private = "file")
keep :: proc(s: string) -> string {
	return strings.clone(s)
}

@(private = "file")
num :: proc(key, name: string, lo, hi, def: f64, suffix, help: string) -> Macro_Setting {
	return {key = key, name = name, type = .Number, lo = lo, hi = hi, def = {num = def}, suffix = suffix, help = help}
}

@(private = "file")
choice :: proc(key, name: string, choices: []string, def: int, help: string) -> Macro_Setting {
	return {key = key, name = name, type = .Choice, choices = choices, def = {num = f64(def)}, help = help}
}

@(private = "file")
flag :: proc(key, name: string, def: bool, help: string) -> Macro_Setting {
	return {key = key, name = name, type = .Bool, def = {num = def ? 1 : 0}, help = help}
}

@(private = "file")
color :: proc(key, name: string, def: Color, help: string) -> Macro_Setting {
	return {key = key, name = name, type = .Color, def = {col = def}, help = help}
}

@(private = "file")
text_setting :: proc(key, name, def, help: string, browse := false) -> Macro_Setting {
	return {key = key, name = name, type = .Text, def = {text = def}, help = help, browse = browse}
}

@(private = "file")
only :: proc(s: Macro_Setting, cond: string) -> Macro_Setting {
	s := s
	s.only = cond
	return s
}

@(private = "file")
node :: proc(id, name, category, help: string, settings: ..Macro_Setting) {
	s := make([]Macro_Setting, len(settings))
	copy(s, settings)
	append(&cat, Macro_Def{id = id, name = name, category = category, help = help, settings = s})
}

COORD :: 1e6 // the range of a coordinate setting

macro_catalogue_build :: proc() {
	for c in MACRO_CMDS {
		node(keep(fmt.tprintf("cmd.%v", c.cmd)), c.name, c.cat, cmd_help(c.cmd))
		cmd_is_node[c.cmd] = true
	}

	// selecting objects
	pick_name := text_setting("name", "Name", "Path", "The object's name: pick it from the drawing's objects with the arrow, or type it. Capitals don't matter; if no object has exactly this name, the frontmost whose name contains it is picked. With \"all named\", every object whose name contains it is picked. Objects inside groups count too.")
	pick_name.only = "which=name|all named"
	pick_name.suggest = "objects"
	node("object.Pick", "Select Objects", "Select", "Select objects so the steps after this work on them: by name, by number (1 is the backmost), the frontmost or backmost, the one in front of or behind the selected object, all of them, or every object of a kind. Hidden and locked objects are skipped unless picked by name or number.",
		choice("which", "Which", OBJECT_PICKS[:], 0, "How to find the objects: by name, every object whose name contains the text, by number, the top (frontmost) or bottom (backmost) object, the one above or below the selected object, all objects, or all objects of one kind."),
		pick_name,
		only(num("number", "Number", 1, 100000, 1, "", "The object's number among the drawing's top level objects: 1 is the backmost."), "which=number"),
		only(choice("kind", "Kind", OBJECT_KINDS[:], 0, "Which kind of object to select."), "which=kind"),
		flag("add", "Add to Selection", false, "Add the objects to those already selected, instead of selecting them alone."))
	node("object.Select_Area", "Select in Area", "Select", "Select the top level objects inside, or touching, a rectangle of the page.",
		num("x", "Left", -COORD, COORD, 0, "", "The left edge of the area, in document units."),
		num("y", "Top", -COORD, COORD, 0, "", "The top edge of the area."),
		num("w", "Width", 0, COORD, 100, "", "The width of the area."),
		num("h", "Height", 0, COORD, 100, "", "The height of the area."),
		choice("mode", "Mode", AREA_MODES[:], 0, "Select objects wholly inside the area, or every object that touches it."),
		flag("add", "Add to Selection", false, "Add the objects to those already selected."))

	// objects
	ANCHOR_TIP :: "Which point of the selection's box stays put, or is placed: a corner, the middle of an edge, or the center."
	node("object.Move", "Move", "Object", "Move the selected objects by a distance.",
		num("dx", "Across", -COORD, COORD, 10, "", "How far to move them to the right, in document units. Negative moves them left."),
		num("dy", "Down", -COORD, COORD, 0, "", "How far to move them down. Negative moves them up."))
	node("object.Move_To", "Move To", "Object", "Move the selected objects so a point of their box lands on a position.",
		num("x", "X", -COORD, COORD, 0, "", "Where the anchor point goes, across."),
		num("y", "Y", -COORD, COORD, 0, "", "Where the anchor point goes, down."),
		choice("anchor", "Anchor", ANCHOR_KEYS[:], 0, ANCHOR_TIP))
	node("object.Resize", "Resize", "Object", "Scale the selected objects so their box gets a size. Leave the width or the height at 0 to keep the proportions.",
		num("width", "Width", 0, COORD, 100, "", "The new width of the selection's box. 0 follows the height."),
		num("height", "Height", 0, COORD, 0, "", "The new height of the selection's box. 0 follows the width."),
		choice("anchor", "Anchor", ANCHOR_KEYS[:], 0, ANCHOR_TIP))
	node("object.Scale", "Scale", "Object", "Scale the selected objects by a percentage. Strokes scale with them.",
		num("x", "Across", -10000, 10000, 200, "%", "The new width as a percentage of the current one. Negative flips them."),
		num("y", "Down", -10000, 10000, 0, "%", "The new height as a percentage. 0 follows the width."),
		choice("anchor", "Anchor", ANCHOR_KEYS[:], 4, ANCHOR_TIP))
	node("object.Rotate", "Rotate", "Object", "Turn the selected objects by an angle.",
		num("angle", "Angle", -360, 360, 45, " deg", "How far to turn them, clockwise. Negative turns them counter-clockwise."),
		choice("anchor", "Around", ANCHOR_KEYS[:], 4, "The point of the selection's box they turn around."))
	node("object.Skew", "Skew", "Object", "Slant the selected objects.",
		num("x", "Across", -89, 89, 15, " deg", "Slant the vertical edges by this angle."),
		num("y", "Down", -89, 89, 0, " deg", "Slant the horizontal edges by this angle."),
		choice("anchor", "Around", ANCHOR_KEYS[:], 4, "The point of the selection's box that stays put."))
	node("object.Rename", "Rename", "Object", "Give the selected objects a new name.", text_setting("name", "Name", "Shape", "The name shown in the Objects list."))
	node("object.Visible", "Show or Hide", "Object", "Show or hide the selected objects.", flag("visible", "Visible", true, "Show them. A hidden object isn't drawn or exported."))
	node("object.Lock", "Lock", "Object", "Lock or unlock the selected objects.", flag("locked", "Locked", true, "Protect them from being picked on the canvas."))

	// style
	PAINT_TIP :: "A solid color, nothing, or a two-color gradient across the object."
	ANGLE_TIP :: "The direction of a linear gradient: 0 runs left to right, 90 top to bottom."
	for stroke in ([2]bool{false, true}) {
		what := stroke ? "stroke" : "fill"
		node(stroke ? "style.Stroke" : "style.Fill", stroke ? "Set Stroke" : "Set Fill", "Style",
			stroke ? "Set the outline paint of the selected objects (inside selected groups, of what they hold). It also becomes the stroke of new shapes." : "Set the paint inside the selected objects (inside selected groups, of what they hold). It also becomes the fill of new shapes.",
			choice("paint", "Paint", PAINT_KINDS[:], 0, PAINT_TIP),
			only(color("color", "Color", stroke ? Color{40, 30, 24, 255} : Color{246, 170, 104, 255}, fmt.tprintf("The %s color, or a gradient's first color.", what)), "paint=solid|linear|radial"),
			only(color("color2", "End color", {255, 255, 255, 255}, "The gradient's last color."), "paint=linear|radial"),
			only(num("angle", "Angle", -360, 360, 0, " deg", ANGLE_TIP), "paint=linear"))
	}
	node("style.Stroke_Width", "Stroke Width", "Style", "Set the stroke width of the selected objects, and of new shapes.", num("width", "Width", 0, 10000, 2, "", "The width of the outline, in document units."))
	node("style.Line", "Line Style", "Style", "Set how the selected objects' outlines end, turn corners and are broken into dashes. Keep leaves that part as it is.",
		choice("cap", "Line ends", CAP_KEYS[:], 0, "Flat ends at the end point, round ends, or square ends past it."),
		choice("join", "Corners", JOIN_KEYS[:], 0, "Sharp, round or cut-off corners."),
		choice("pattern", "Pattern", PATTERN_KEYS[:], 0, "A solid line, dashes, dots or dash-dot, sized from the stroke width."),
		num("miter", "Miter limit", 0, 100, 0, "", "How far a sharp corner may reach before it is cut off, as a multiple of the width. 0 keeps it."))
	node("style.Opacity", "Opacity", "Style", "Set how solid the selected objects are.", num("opacity", "Opacity", 0, 100, 100, "%", "100 covers what is behind, 0 hides it."))
	node("style.Fill_Rule", "Fill Rule", "Style", "Set which parts of the selected shapes are inside, where their outlines cross or nest.", choice("rule", "Rule", FILL_RULES[:], 0, "Nonzero fills nested outlines that go the same way; evenodd leaves every second one as a hole."))

	// drawing
	FILL_NOTE :: " It takes the current fill and stroke (set them with Set Fill and Set Stroke), is added in front of everything and becomes the selection."
	NAME_TIP :: "The new object's name in the Objects list. Empty gives the usual one."
	node("shape.Rect", "Add Rectangle", "Draw", "Add a rectangle, with rounded corners if it has a radius." + FILL_NOTE,
		num("x", "Left", -COORD, COORD, 0, "", "The left edge, in document units."), num("y", "Top", -COORD, COORD, 0, "", "The top edge."),
		num("w", "Width", 0, COORD, 100, "", "The width."), num("h", "Height", 0, COORD, 100, "", "The height."),
		num("radius", "Corner radius", 0, COORD, 0, "", "How round the corners are."), text_setting("name", "Name", "", NAME_TIP))
	node("shape.Ellipse", "Add Ellipse", "Draw", "Add an ellipse or a circle around a center." + FILL_NOTE,
		num("cx", "Center X", -COORD, COORD, 50, "", "The center, across."), num("cy", "Center Y", -COORD, COORD, 50, "", "The center, down."),
		num("rx", "Radius X", 0, COORD, 50, "", "Half the width."), num("ry", "Radius Y", 0, COORD, 0, "", "Half the height. 0 makes a circle."),
		text_setting("name", "Name", "", NAME_TIP))
	node("shape.Polygon", "Add Polygon or Star", "Draw", "Add a regular polygon, or a star, around a center, with its first point straight up." + FILL_NOTE,
		num("cx", "Center X", -COORD, COORD, 50, "", "The center, across."), num("cy", "Center Y", -COORD, COORD, 50, "", "The center, down."),
		num("radius", "Radius", 0, COORD, 50, "", "From the center to each point."),
		num("sides", "Points", 3, 200, 5, "", "How many corners (or points of the star)."),
		flag("star", "Star", false, "Make a star: points with dents between them."),
		only(num("inner", "Dent depth", 1, 99, 50, "%", "How far in the dents are, as a percentage of the radius."), "star=1"),
		num("rotation", "Rotation", -360, 360, 0, " deg", "Turn it clockwise by this angle."), text_setting("name", "Name", "", NAME_TIP))
	node("shape.Line", "Add Line", "Draw", "Add a straight line. It has no fill; with no stroke set it gets a dark one." + FILL_NOTE,
		num("x1", "From X", -COORD, COORD, 0, "", ""), num("y1", "From Y", -COORD, COORD, 0, "", ""),
		num("x2", "To X", -COORD, COORD, 100, "", ""), num("y2", "To Y", -COORD, COORD, 100, "", ""), text_setting("name", "Name", "", NAME_TIP))
	node("shape.Path", "Add Path", "Draw", "Add a path from SVG path data (M, L, H, V, C, S, Q, T, A, Z, and their relative forms)." + FILL_NOTE,
		text_setting("d", "Path data", "M 0 0 L 100 0 L 50 80 Z", "The outline, as in an SVG <path d=\"...\">, in document units."), text_setting("name", "Name", "", NAME_TIP))
	node("shape.Text", "Add Text", "Draw", "Add a text object, which stays editable. It takes the current fill." + FILL_NOTE,
		text_setting("text", "Text", "Text", "The text. A line break starts a new line."),
		num("x", "X", -COORD, COORD, 0, "", "Where the first line starts, across."), num("y", "Baseline", -COORD, COORD, 50, "", "Where the first line sits, down: the baseline, not the top."),
		num("size", "Size", 1, 10000, 32, "", "The font size, in document units."),
		text_setting("font", "Font", "", "A font name (bundled: Alice, Jersey 10; or one installed on this computer). Empty uses the current one."), text_setting("name", "Name", "", NAME_TIP))

	// path operations with an amount
	node("path.Offset", "Offset by", "Path", "Grow (positive) or shrink (negative) the selected shapes by a distance.", num("distance", "Distance", -10000, 10000, 5, "", "How far the outline moves out, in document units. Negative moves it in."))
	node("path.Simplify", "Simplify by", "Path", "Redraw the selected shapes with fewer points.", num("tolerance", "Tolerance", 0.01, 1000, 1, "", "How far the outline may move, in document units. Higher gives fewer points."))

	// page
	node("image.Canvas_Size", "Page Size", "Page", "Change the page size without scaling the drawing. Leave the width or the height at 0 to keep it.",
		num("width", "Width", 0, 100000, 0, "", "The new page width. 0 keeps the current one."),
		num("height", "Height", 0, 100000, 0, "", "The new page height. 0 keeps the current one."),
		choice("anchor", "Anchor", ANCHOR_KEYS[:], 0, "Where the drawing stays in the new page: top-left keeps every object where it is; the others add or cut the space on the other sides."))
	node("image.Size", "Scale Page", "Page", "Scale the page and everything on it, in every frame, to a size. Leave the width or the height at 0 to keep the proportions.",
		num("width", "Width", 0, 100000, 0, "", "The new page width. 0 follows the height."),
		num("height", "Height", 0, 100000, 0, "", "The new page height. 0 follows the width."))
	node("image.Scale", "Scale Page by", "Page", "Scale the page and everything on it, in every frame, by a percentage.", num("percent", "Scale", 1, 10000, 50, "%", "The new size as a percentage of the current one."))

	// frames
	node("frame.Go", "Go to Frame", "Frame", "Show a frame by its number.", num("frame", "Frame", 1, 100000, 1, "", "The frame's number: 1 is the first."))
	node("frame.Duration", "Frame Duration", "Frame", cmd_help(.Frame_Props),
		num("ms", "Duration", 10, 60000, 100, " ms", "How long the frame shows when the animation plays."),
		flag("all", "All frames", false, "Give every frame this duration, not just the current one."))

	// fonts
	node("font.Center_Glyph", "Center Glyph", "Font", "Move the glyph's outline so the space on its left and right is equal within the advance width.")
	node("font.Fit_Advance", "Fit Advance", "Font", "Set the advance width from the outline, leaving as much space on the right as there is on the left.")
	node("font.Advance", "Advance Width", "Font", "Set the glyph's advance width: where the next character starts.", num("width", "Width", 0, 20000, 600, "", "In font units."))

	// file
	node("file.Save", "Save", "File", "Save the document without asking where: a drawing as SVG, a font as TrueType.",
		text_setting("path", "File", "", "Leave it empty to save to the document's own file. Or set where to save it: the document then belongs to that file. {dir} is the document's folder and {name} its file name.", true))
	node("file.Export", "Export", "File", "Write a copy of the document without asking where: the page as a PNG or SVG, the frames as numbered PNGs or an animated GIF, or a font as TrueType.",
		choice("format", "Format", EXPORT_KINDS[:], 0, "The file format. A PNG is the current frame (or glyph); a PNG sequence and a GIF take every frame; TrueType is for fonts."),
		num("scale", "Scale", 1, 10000, 100, "%", "The image size compared to the page: 100% is one pixel per document unit."),
		flag("transparent", "Transparent background", true, "Leave the page see-through where nothing is drawn. Off: the page is white."),
		text_setting("path", "File", "{dir}/{name}.{ext}", "Where to write it. {dir} is the document's folder, {name} its file name, {frame} the frame number and {ext} the format's extension.", true))
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

// Every object of the drawing, back to front, each group before what it holds (temp memory).
all_objects :: proc(d: ^Doc) -> []^Node {
	out := make([dynamic]^Node, context.temp_allocator)
	walk :: proc(n: ^Node, out: ^[dynamic]^Node) {
		for c in n.children {
			append(out, c)
			walk(c, out)
		}
	}
	walk(d.root, &out)
	return out[:]
}

// The object called `name` (any capitals), else the frontmost whose name contains it, or nil.
object_by_name :: proc(d: ^Doc, name: string) -> ^Node {
	objs := all_objects(d)
	#reverse for n in objs do if strings.equal_fold(name_str(&n.name), name) do return n
	low := strings.to_lower(name, context.temp_allocator)
	#reverse for n in objs do if strings.contains(strings.to_lower(name_str(&n.name), context.temp_allocator), low) do return n
	return nil
}

// The objects a style change reaches: inside a selected group, what it holds, since a group draws nothing itself.
@(private = "file")
style_targets :: proc(d: ^Doc) -> []^Node {
	out := make([dynamic]^Node, context.temp_allocator)
	add :: proc(n: ^Node, out: ^[dynamic]^Node) {
		if n.kind != .Group {
			append(out, n)
			return
		}
		for c in n.children do if !c.locked do add(c, out)
	}
	for n in sel_nodes(d) do add(n, &out)
	return out[:]
}

// A paint from the style nodes' settings: kind is a PAINT_KINDS index, `b` the object's own bounds.
make_paint :: proc(kind: int, c1, c2: Color, angle: f32, b: Bounds) -> Paint {
	switch kind {
	case 1:
		p := paint_none()
		p.color = c1 // kept, so changing back to a color finds it
		return p
	case 2, 3:
		g := paint_make_gradient(paint_solid(c1), b, kind == 3)
		g.nstops = 2
		g.stops[0] = Stop{0, c1}
		g.stops[1] = Stop{1, c2}
		g.color = c1
		if kind == 2 && !bounds_empty(b) {
			a := deg2rad(angle)
			dir := Vec2{math.cos(a), math.sin(a)}
			half := (abs(bounds_w(b) * dir.x) + abs(bounds_h(b) * dir.y)) / 2
			c := bounds_center(b)
			g.p0, g.p1 = c - dir * half, c + dir * half
		}
		return g
	}
	return paint_solid(c1)
}

// The point of box `b` that anchor `a` (ANCHOR_KEYS index) names.
anchor_point :: proc(b: Bounds, a: int) -> Vec2 {
	col, row := a % 3, a / 3
	return {b.x0 + bounds_w(b) * f32(col) / 2, b.y0 + bounds_h(b) * f32(row) / 2}
}

// Applies a document-space transform to the selected objects.
@(private = "file")
sel_transform :: proc(d: ^Doc, m: Mat) {
	history_push(d)
	for n in sel_nodes(d) do node_apply_world(d, n, n.xf, m)
	doc_changed(d)
}

// `m` applied around point `p`.
@(private = "file")
around :: proc(m: Mat, p: Vec2) -> Mat {
	return mat_mul(mat_translate(p.x, p.y), mat_mul(m, mat_translate(-p.x, -p.y)))
}

// Adds a new object in front of everything and selects it.
add_object :: proc(d: ^Doc, n: ^Node, name: string) {
	if name != "" do name_set(&n.name, name)
	node_fit_gradients(n)
	history_push(d)
	append(&d.root.children, n)
	sel_set(d, n)
	doc_changed(d)
}

// A regular polygon or a star around `c`, its first point straight up (turned by `rot` degrees).
polygon_path :: proc(p: ^Path, c: Vec2, r: f32, sides: int, star: bool, inner, rot: f32) {
	n := star ? sides * 2 : sides
	for i in 0 ..< n {
		a := deg2rad(rot - 90) + f32(i) * 2 * math.PI / f32(n)
		rr := star && i % 2 == 1 ? r * inner : r
		q := c + Vec2{math.cos(a), math.sin(a)} * rr
		if i == 0 do path_move(p, q)
		else do path_line(p, q)
	}
	path_close(p)
}

// The font named `name` (any capitals, or the first whose name contains it), or "" if none.
font_lookup :: proc(name: string) -> string {
	fonts_scan()
	for f in ufonts do if strings.equal_fold(f.name, name) do return f.name
	low := strings.to_lower(name, context.temp_allocator)
	for f in ufonts do if strings.contains(strings.to_lower(f.name, context.temp_allocator), low) do return f.name
	return ""
}

// Scales every frame's drawing and the page.
@(private = "file")
page_scale :: proc(d: ^Doc, w, h: f32) {
	sx, sy := w / max(d.w, 1e-6), h / max(d.h, 1e-6)
	frames_history_push(d)
	for _, i in d.frames do for c in frame_root(d, i).children do node_apply(c, mat_scale(sx, sy))
	d.w, d.h = w, h
	doc_changed(d)
}

// The folder a path starts with, without the last slash.
@(private = "file")
path_dir :: proc(p: string) -> string {
	i := strings.last_index_any(p, "/\\")
	return i >= 0 ? p[:i] : ""
}

// A path from its template: {dir} the document's folder, {name} its file name, {frame} the frame number, {ext} the
// format's extension. The file gets that extension.
macro_export_path :: proc(d: ^Doc, tmpl, ext: string) -> (path: string, ok: bool, msg: string) {
	dir := d.path != "" ? path_dir(d.path) : ""
	name := d.path != "" ? path_stem(d.path) : name_str(&d.title)
	if strings.contains(tmpl, "{dir}") && dir == "" {
		return "", false, "the document has never been saved, so {dir} is not a folder yet"
	}
	p := tmpl
	p, _ = strings.replace_all(p, "{dir}", dir, context.temp_allocator)
	p, _ = strings.replace_all(p, "{name}", name, context.temp_allocator)
	p, _ = strings.replace_all(p, "{frame}", fmt.tprintf("%03d", d.active_frame + 1), context.temp_allocator)
	p, _ = strings.replace_all(p, "{ext}", ext, context.temp_allocator)
	p = strings.trim_space(p)
	if p == "" || strings.has_suffix(p, "/") || strings.has_suffix(p, "\\") do return "", false, "the file name is empty"
	is_abs := strings.has_prefix(p, "/") || strings.has_prefix(p, "\\") || (len(p) > 2 && p[1] == ':')
	if !is_abs {
		if dir == "" do return "", false, "the document has never been saved, so the file needs a full path"
		p = fmt.tprintf("%s/%s", dir, p)
	}
	if path_ext(p) == "" {
		p = fmt.tprintf("%s.%s", p, ext)
	} else if lower_ext(p) != fmt.tprintf(".%s", ext) {
		p = fmt.tprintf("%s.%s", strings.trim_suffix(p, path_ext(p)), ext)
	}
	return p, true, ""
}

// Saves the document to `path` without asking anything: a drawing as SVG, a font as TrueType. The document then
// belongs to that file.
doc_save_to :: proc(d: ^Doc, path: string) -> (ok: bool, msg: string) {
	tools_cancel()
	size := 0
	if d.kind == .Font {
		font_sync(d)
		data, err := ttf_write(d.font)
		if data == nil do return false, err
		if !write_file(path, data) do return false, fmt.tprintf("could not write %s", path)
		size = len(data)
	} else {
		s := svg_string(d)
		if !write_file(path, transmute([]u8)s) do return false, fmt.tprintf("could not write %s", path)
		size = len(s)
	}
	if path != d.path {
		if d.path != "" do delete(d.path)
		d.path = strings.clone(path)
		if d.kind != .Font do d.title = make_name(path_stem(path))
	}
	d.modified = false
	recent_add(path)
	return true, fmt.tprintf("Saved %s (%d bytes)", path, size)
}

// Writes a copy of the document, in the format EXPORT_KINDS[kind] names.
doc_export_to :: proc(d: ^Doc, path: string, kind: int, scale: f32, transparent: bool) -> (ok: bool, msg: string) {
	tools_cancel()
	if d.font != nil do font_sync(d)
	switch EXPORT_KINDS[clamp(kind, 0, len(EXPORT_KINDS) - 1)] {
	case "png":
		pix, w, h := render_to_pixels(d, scale, WHITE, !transparent)
		if !write_file(path, encode_png(pix, w, h)) do return false, fmt.tprintf("could not write %s", path)
		return true, fmt.tprintf("Exported %s (%dx%d)", path, w, h)
	case "svg":
		s := svg_string(d)
		if !write_file(path, transmute([]u8)s) do return false, fmt.tprintf("could not write %s", path)
		return true, fmt.tprintf("Exported %s", path)
	case "png sequence":
		stem := strings.trim_suffix(path, path_ext(path))
		lo, hi := export_frame_range(d)
		n := export_sequence(d, stem, scale, !transparent)
		if n != hi - lo + 1 do return false, "could not write all the files"
		return true, fmt.tprintf("Exported %d PNG files, %s_0001.png and on", n, stem)
	case "gif":
		data, w, h := export_gif_bytes(d, scale, export_gif_loop, !transparent)
		if data == nil || !write_file(path, data) do return false, fmt.tprintf("could not write %s", path)
		return true, fmt.tprintf("Exported %s (%d frames, %dx%d)", path, len(d.frames), w, h)
	case "ttf":
		if d.kind != .Font do return false, "only a font exports as TrueType"
		data, err := ttf_write(d.font)
		if data == nil do return false, err
		if !write_file(path, data) do return false, fmt.tprintf("could not write %s", path)
		return true, fmt.tprintf("Exported %s (%d glyphs)", path, len(d.font.glyphs))
	}
	return false, "unknown format"
}

// ---------------------------------------------------------------------------
// Running a node
// ---------------------------------------------------------------------------

// Runs one node. `args` are its settings in the order of `def.settings`.
macro_exec :: proc(def: ^Macro_Def, args: []Macro_Value) -> (ok: bool, msg: string) {
	d := doc
	if d == nil do return false, "there is no document open"
	kind, _, name := strings.partition(def.id, ".")
	if kind == "cmd" {
		c, cok := reflect.enum_from_name(Cmd, name)
		if !cok || !cmd_is_node[c] do return false, "unknown command"
		return macro_exec_cmd(d, c)
	}
	needs_sel := kind == "object" || kind == "path" || (kind == "style" && def.id != "style.Fill" && def.id != "style.Stroke" && def.id != "style.Stroke_Width" && def.id != "style.Line")
	if def.id == "object.Pick" || def.id == "object.Select_Area" do needs_sel = false
	if needs_sel && len(sel_nodes(d)) == 0 do return false, "nothing is selected (select objects first, e.g. with object.Pick)"
	if kind == "font" {
		if d.kind != .Font do return false, "this works on a font"
		if font_cur(d) == nil do return false, "the font has no glyphs"
	}
	switch def.id {
	case "object.Pick":
		return exec_pick(d, args)
	case "object.Select_Area":
		x, y, w, h := f32(args[0].num), f32(args[1].num), f32(args[2].num), f32(args[3].num)
		area := Bounds{x, y, x + w, y + h}
		inside := macro_int(args, 4) == 0
		if !macro_bool(args, 5) do clear(&d.sel)
		for c in d.root.children {
			if !c.visible || c.locked || sel_has(d, c.uid) do continue
			b := node_doc_bounds(d, c)
			if bounds_empty(b) do continue
			hit := inside ? (b.x0 >= area.x0 && b.y0 >= area.y0 && b.x1 <= area.x1 && b.y1 <= area.y1) : bounds_overlap(b, area)
			if hit do append(&d.sel, c.uid)
		}
		if len(d.sel) == 0 do return false, "no object is in that area"
	case "object.Move":
		sel_transform(d, mat_translate(f32(args[0].num), f32(args[1].num)))
	case "object.Move_To":
		b := sel_bounds(d)
		if bounds_empty(b) do return false, "the selection has no size"
		p := anchor_point(b, macro_int(args, 2))
		sel_transform(d, mat_translate(f32(args[0].num) - p.x, f32(args[1].num) - p.y))
	case "object.Resize":
		b := sel_bounds(d)
		w, h := f32(args[0].num), f32(args[1].num)
		bw, bh := bounds_w(b), bounds_h(b)
		if w <= 0 && h <= 0 do return false, "give it a width or a height"
		if bounds_empty(b) do return false, "the selection has no size"
		sx, sy: f32
		switch {
		case w > 0 && h > 0:
			if bw <= 0 || bh <= 0 do return false, "the selection is flat: give only the size it has"
			sx, sy = w / bw, h / bh
		case w > 0:
			if bw <= 0 do return false, "the selection has no width"
			sx = w / bw
			sy = sx
		case:
			if bh <= 0 do return false, "the selection has no height"
			sy = h / bh
			sx = sy
		}
		sel_transform(d, around(mat_scale(sx, sy), anchor_point(b, macro_int(args, 2))))
	case "object.Scale":
		sx := f32(args[0].num) / 100
		sy := args[1].num == 0 ? sx : f32(args[1].num) / 100
		if sx == 0 do return false, "the scale can't be 0"
		sel_transform(d, around(mat_scale(sx, sy), anchor_point(sel_bounds(d), macro_int(args, 2))))
	case "object.Rotate":
		sel_transform(d, around(mat_rotate(deg2rad(f32(args[0].num))), anchor_point(sel_bounds(d), macro_int(args, 1))))
	case "object.Skew":
		m := Mat{1, math.tan(deg2rad(f32(args[1].num))), math.tan(deg2rad(f32(args[0].num))), 1, 0, 0}
		sel_transform(d, around(m, anchor_point(sel_bounds(d), macro_int(args, 2))))
	case "object.Rename":
		nm := strings.trim_space(args[0].text)
		if nm == "" do return false, "give the name"
		history_push(d)
		for n in sel_nodes(d) do name_set(&n.name, nm)
		doc_changed(d)
	case "object.Visible", "object.Lock":
		history_push(d)
		for n in sel_nodes(d) {
			if def.id == "object.Visible" do n.visible = macro_bool(args, 0)
			else do n.locked = macro_bool(args, 0)
		}
		doc_changed(d)
	case "style.Fill", "style.Stroke":
		stroke := def.id == "style.Stroke"
		k := macro_int(args, 0)
		c1, c2, ang := args[1].col, args[2].col, f32(args[3].num)
		targets := style_targets(d)
		if len(targets) > 0 {
			history_push(d)
			for n in targets {
				p := make_paint(k, c1, c2, ang, node_local_bounds(n))
				if stroke {
					n.stroke = p
					if k != 1 && n.sw <= 0 do n.sw = cur_sw > 0 ? cur_sw : 1
				} else {
					n.fill = p
				}
			}
			doc_changed(d)
		}
		// new shapes get it too (a gradient across a 100 unit box, fitted to each new shape)
		p := make_paint(k, c1, c2, ang, Bounds{0, 0, 100, 100})
		if stroke do cur_stroke = p
		else do cur_fill = p
	case "style.Stroke_Width":
		w := f32(args[0].num)
		cur_sw = w
		if len(d.sel) > 0 {
			history_push(d)
			// in document units, whatever the object's transform
			for n in style_targets(d) do n.sw = w / max(mat_scale_factor(node_world(d.root, n)), 1e-6)
			doc_changed(d)
		}
	case "style.Line":
		cap, join, pattern, miter := macro_int(args, 0), macro_int(args, 1), macro_int(args, 2), f32(args[3].num)
		apply :: proc(cap, join, pattern: int, miter: f32, sw: f32, c: ^Cap, j: ^Join, ml: ^f32, dash: ^[4]f32, ndash: ^int) {
			if cap > 0 do c^ = Cap(cap - 1)
			if join > 0 do j^ = Join(join - 1)
			if miter > 0 do ml^ = max(miter, 1)
			if pattern > 0 {
				w := max(sw, 1)
				switch pattern - 1 {
				case 0: ndash^ = 0
				case 1: ndash^, dash^ = 2, {w * 4, w * 2, 0, 0}
				case 2: ndash^, dash^ = 2, {0.01, w * 2, 0, 0}
				case 3: ndash^, dash^ = 4, {w * 4, w * 2, 0.01, w * 2}
				}
				// a dot is a very short dash, which only a round cap shows
				if pattern - 1 == 2 do c^ = .Round
			}
		}
		apply(cap, join, pattern, miter, cur_sw, &cur_cap, &cur_join, &cur_miter, &cur_dash, &cur_ndash)
		if len(d.sel) > 0 {
			history_push(d)
			for n in style_targets(d) do apply(cap, join, pattern, miter, n.sw, &n.cap, &n.join, &n.miter, &n.dash, &n.ndash)
			doc_changed(d)
		}
	case "style.Opacity":
		history_push(d)
		for n in sel_nodes(d) do n.opacity = clamp(f32(args[0].num) / 100, 0, 1)
		doc_changed(d)
	case "style.Fill_Rule":
		history_push(d)
		for n in style_targets(d) do n.even_odd = macro_int(args, 0) == 1
		doc_changed(d)
	case "shape.Rect":
		n := new_shape(d, .Rect)
		n.x, n.y, n.w, n.h = f32(args[0].num), f32(args[1].num), f32(args[2].num), f32(args[3].num)
		r := min(f32(args[4].num), n.w / 2, n.h / 2)
		n.rx, n.ry = r, r
		add_object(d, n, strings.trim_space(args[5].text))
	case "shape.Ellipse":
		n := new_shape(d, .Ellipse)
		n.x, n.y, n.w, n.h = f32(args[0].num), f32(args[1].num), f32(args[2].num), f32(args[3].num)
		if n.h <= 0 do n.h = n.w
		add_object(d, n, strings.trim_space(args[4].text))
	case "shape.Polygon":
		n := new_shape(d, .Path)
		star := macro_bool(args, 4)
		name_set(&n.name, star ? "Star" : "Polygon")
		polygon_path(&n.segs, {f32(args[0].num), f32(args[1].num)}, f32(args[2].num), macro_int(args, 3), star, f32(args[5].num) / 100, f32(args[6].num))
		add_object(d, n, strings.trim_space(args[7].text))
	case "shape.Line":
		n := new_shape(d, .Path)
		name_set(&n.name, "Line")
		n.fill = paint_none()
		if n.stroke.kind == .None do n.stroke = paint_solid({40, 30, 24, 255})
		if n.sw <= 0 do n.sw = 1
		path_move(&n.segs, {f32(args[0].num), f32(args[1].num)})
		path_line(&n.segs, {f32(args[2].num), f32(args[3].num)})
		add_object(d, n, strings.trim_space(args[4].text))
	case "shape.Path":
		segs := make(Path, context.temp_allocator)
		parse_path_data(args[0].text, &segs)
		if len(segs) == 0 do return false, "the path data has no outline in it"
		n := new_shape(d, .Path)
		n.segs = path_clone(segs[:])
		add_object(d, n, strings.trim_space(args[1].text))
	case "shape.Text":
		s := args[0].text
		if s == "" do return false, "give the text"
		font := cur_font_name()
		if f := strings.trim_space(args[4].text); f != "" {
			font = font_lookup(f)
			if font == "" do return false, fmt.tprintf("no font is called %s", f)
		}
		n := new_shape(d, .Text)
		n.x, n.y, n.size = f32(args[1].num), f32(args[2].num), f32(args[3].num)
		n.font = make_name(font)
		n.stroke = paint_none()
		append(&n.text, ..transmute([]u8)s)
		first, _, _ := strings.partition(s, "\n")
		name_set(&n.name, first)
		add_object(d, n, strings.trim_space(args[5].text))
	case "path.Offset":
		if !any_shape(sel_nodes(d)) do return false, "only groups are selected"
		dist := f32(args[0].num)
		if dist == 0 do return true, ""
		v := d.version
		set_status("")
		cmd_offset_by(d, dist)
		if d.version == v do return false, status_or("the shapes could not be offset")
	case "path.Simplify":
		if !any_shape(sel_nodes(d)) do return false, "only groups are selected"
		cmd_simplify_tol(d, max(f32(args[0].num), 0.01))
	case "image.Canvas_Size":
		w, h := f32(args[0].num), f32(args[1].num)
		if w <= 0 do w = d.w
		if h <= 0 do h = d.h
		if d.kind == .Font do return false, "a glyph's page follows its advance width and the font's metrics"
		a := macro_int(args, 2)
		off := Vec2{(w - d.w) * f32(a % 3) / 2, (h - d.h) * f32(a / 3) / 2}
		frames_history_push(d)
		if off != {} do for _, i in d.frames do tree_shift(frame_root(d, i), off.x, off.y)
		d.w, d.h = w, h
		doc_changed(d)
	case "image.Size", "image.Scale":
		if d.kind == .Font do return false, "a glyph's page follows its advance width and the font's metrics"
		w, h: f32
		if def.id == "image.Scale" {
			k := f32(args[0].num) / 100
			w, h = d.w * k, d.h * k
		} else {
			w, h = f32(args[0].num), f32(args[1].num)
			if w <= 0 && h <= 0 do return false, "give it a width or a height"
			if w <= 0 do w = d.w * h / d.h
			if h <= 0 do h = d.h * w / d.w
		}
		page_scale(d, max(w, 1), max(h, 1))
	case "frame.Go":
		if d.kind == .Font do return false, "a font has no frames"
		f := macro_int(args, 0) - 1
		if f < 0 || f >= len(d.frames) do return false, fmt.tprintf("there is no frame %d (the document has %d)", f + 1, len(d.frames))
		frame_set(d, f)
	case "frame.Duration":
		if d.kind == .Font do return false, "a font has no frames"
		frames_set_duration(d, clamp(macro_int(args, 0), 10, 60000), macro_bool(args, 1))
	case "font.Center_Glyph":
		font_sync(d)
		if len(font_cur(d).segs) == 0 do return false, "the glyph has no outline"
		font_center_glyph(d)
	case "font.Fit_Advance":
		font_sync(d)
		if len(font_cur(d).segs) == 0 do return false, "the glyph has no outline"
		font_fit_advance(d)
	case "font.Advance":
		g := font_cur(d)
		g.advance = f32(max(macro_int(args, 0), 0))
		g.ver += 1
		d.font.ver += 1
		d.modified = true
		font_sync(d)
	case "file.Save":
		path := d.path
		if t := strings.trim_space(args[0].text); t != "" {
			p, pok, pmsg := macro_export_path(d, t, d.kind == .Font ? "ttf" : "svg")
			if !pok do return false, pmsg
			path = p
		}
		if path == "" do return false, "the document has never been saved: give the file in the Save node"
		return doc_save_to(d, path)
	case "file.Export":
		k := macro_int(args, 0)
		ext := EXPORT_KINDS[clamp(k, 0, len(EXPORT_KINDS) - 1)]
		switch ext {
		case "png sequence":
			ext = "png"
			if len(d.frames) < 2 do return false, "this format needs more than one frame"
		case "gif":
			if len(d.frames) < 2 do return false, "this format needs more than one frame"
		}
		path, pok, pmsg := macro_export_path(d, args[3].text, ext)
		if !pok do return false, pmsg
		return doc_export_to(d, path, k, f32(args[1].num) / 100, macro_bool(args, 2))
	case:
		return false, "unknown node"
	}
	return true, ""
}

// The status bar's message, or `fallback` when there is none.
@(private = "file")
status_or :: proc(fallback: string) -> string {
	s := name_str(&status_msg)
	return s != "" ? fmt.tprintf("%s", s) : fallback
}

@(private = "file")
exec_pick :: proc(d: ^Doc, args: []Macro_Value) -> (ok: bool, msg: string) {
	add := macro_bool(args, 4)
	found := make([dynamic]^Node, context.temp_allocator)
	kids := d.root.children[:]
	usable :: proc(n: ^Node) -> bool {return n.visible && !n.locked}
	switch OBJECT_PICKS[clamp(macro_int(args, 0), 0, len(OBJECT_PICKS) - 1)] {
	case "name":
		want := strings.trim_space(args[1].text)
		if want == "" do return false, "give the name of the object to select"
		n := object_by_name(d, want)
		if n == nil do return false, fmt.tprintf("there is no object called %s", want)
		append(&found, n)
	case "all named":
		want := strings.to_lower(strings.trim_space(args[1].text), context.temp_allocator)
		if want == "" do return false, "give the name of the objects to select"
		for n in all_objects(d) do if strings.contains(strings.to_lower(name_str(&n.name), context.temp_allocator), want) do append(&found, n)
		if len(found) == 0 do return false, fmt.tprintf("no object's name has %s in it", strings.trim_space(args[1].text))
	case "number":
		i := macro_int(args, 2) - 1
		if i < 0 || i >= len(kids) do return false, fmt.tprintf("there is no object %d (the drawing has %d)", i + 1, len(kids))
		append(&found, kids[i])
	case "top":
		#reverse for n in kids do if len(found) == 0 && usable(n) do append(&found, n)
	case "bottom":
		for n in kids do if len(found) == 0 && usable(n) do append(&found, n)
	case "above", "below":
		cur := first_selected(d)
		if cur == nil do return false, "nothing is selected to start from"
		p := node_parent(d.root, cur)
		i := node_index(p, cur)
		step := OBJECT_PICKS[macro_int(args, 0)] == "above" ? 1 : -1
		for k := i + step; k >= 0 && k < len(p.children); k += step {
			if usable(p.children[k]) {
				append(&found, p.children[k])
				break
			}
		}
		if len(found) == 0 do return false, fmt.tprintf("there is no object %s it", step > 0 ? "in front of" : "behind")
	case "all":
		for n in kids do if usable(n) do append(&found, n)
	case "kind":
		kinds := [5]Node_Kind{.Path, .Rect, .Ellipse, .Text, .Group}
		want := kinds[clamp(macro_int(args, 3), 0, 4)]
		for n in all_objects(d) do if n.kind == want && usable(n) do append(&found, n)
	}
	if len(found) == 0 do return false, "there is no such object"
	if !add do clear(&d.sel)
	for n in found do if !sel_has(d, n.uid) do append(&d.sel, n.uid)
	return true, ""
}

@(private = "file")
macro_exec_cmd :: proc(d: ^Doc, c: Cmd) -> (ok: bool, msg: string) {
	nodes := sel_nodes(d)
	#partial switch c {
	case .Cut, .Copy, .Duplicate, .Delete, .Group, .Raise, .Lower, .To_Front, .To_Back, .Flip_H, .Flip_V, .Rotate_CW, .Rotate_CCW,
	     .Align_Left, .Align_Center, .Align_Right, .Align_Top, .Align_Middle, .Align_Bottom, .Object_To_Path:
		if len(nodes) == 0 do return false, "nothing is selected (select objects first, e.g. with object.Pick)"
	case .Ungroup:
		any_group := false
		for n in nodes do if n.kind == .Group do any_group = true
		if !any_group do return false, "no group is selected"
	case .Distribute_H, .Distribute_V:
		if len(nodes) < 3 do return false, "select three or more objects"
	case .Union, .Subtract, .Intersect, .Exclude, .Combine:
		if len(nodes) < 2 do return false, "select two or more objects"
	case .Stroke_To_Path, .Break_Apart, .Reverse, .Simplify, .Offset_Out, .Offset_In, .Close_Or_Open:
		if !any_shape(nodes) do return false, len(nodes) == 0 ? "nothing is selected (select objects first, e.g. with object.Pick)" : "only groups are selected"
	case .Text_To_Outlines:
		any_text := false
		for n in nodes do if n.kind == .Text do any_text = true
		if !any_text do return false, "no text object is selected"
	case .Paste, .Paste_In_Place:
		if len(clip_nodes) == 0 && !strings.contains(gfx_clipboard_get(), "<svg") do return false, "the clipboard is empty"
	case .Fit_Page_To_Content:
		if d.kind == .Font do return false, "a glyph's page follows its advance width and the font's metrics"
		if len(d.root.children) == 0 do return false, "the page is empty"
	case .Frame_New, .Frame_Dup, .Frame_Del, .Frame_Left, .Frame_Right, .Frame_Prev, .Frame_Next, .Frame_First, .Frame_Last:
		if d.kind == .Font do return false, "a font has no frames"
		if c == .Frame_Del && len(d.frames) < 2 do return false, "it is the only frame"
		if c == .Frame_Left && d.active_frame == 0 do return false, "it is the first frame"
		if c == .Frame_Right && d.active_frame == len(d.frames) - 1 do return false, "it is the last frame"
	case .Font_Fix_Direction, .Font_Remove_Overlap:
		if d.kind != .Font do return false, "this works on a font"
	}
	headless := view_vp.w <= 0 // no window: nothing to fit the view to or paste into the middle of
	zoom, ox, oy := d.zoom, d.ox, d.oy
	v := d.version
	set_status("")
	if headless && c == .Paste {
		run_cmd(.Paste_In_Place)
		if d.version != v do sel_center_at(d, {d.w / 2, d.h / 2})
	} else {
		run_cmd(c)
	}
	if headless do d.zoom, d.ox, d.oy = zoom, ox, oy
	// the commands that refuse say so in the status bar and change nothing
	#partial switch c {
	case .Union, .Subtract, .Intersect, .Exclude, .Offset_Out, .Offset_In, .Close_Or_Open:
		if d.version == v && name_str(&status_msg) != "" do return false, name_str(&status_msg)
	}
	if d.font != nil do font_sync(d)
	return true, ""
}

// ---------------------------------------------------------------------------
// Running
// ---------------------------------------------------------------------------

@(private = "file")
macro_doc: ^Doc
@(private = "file")
macro_was_modified: bool
@(private = "file")
macro_edits: int
@(private = "file")
macro_glyph: int
@(private = "file")
macro_advance: f32
@(private = "file")
macro_sel: [dynamic]u32

macro_begin :: proc() -> (ok: bool, msg: string) {
	d := doc
	if d == nil do return false, "there is no document open"
	if dialog.kind != .None do return false, mcp_window_open(dialog.kind)
	tools_cancel()
	stop_playback()
	if d.font != nil {
		font_sync(d)
		macro_glyph = d.font.cur
		if g := font_cur(d); g != nil do macro_advance = g.advance
	}
	macro_was_modified = d.modified
	clear(&macro_sel)
	append(&macro_sel, ..d.sel[:])
	// every frame, the tags and the page: one undo step brings back whatever the macro changes
	frames_history_push(d)
	d.history_hold += 1
	macro_doc = d
	macro_edits = d.edits
	return true, ""
}

macro_end :: proc(keep: bool) {
	d := macro_doc
	macro_doc = nil
	if d == nil do return
	d.history_hold -= 1
	if !keep {
		history_revert(d)
		if d.font != nil && d.font.cur == macro_glyph {
			if g := font_cur(d); g != nil && g.advance != macro_advance {
				g.advance = macro_advance
				g.ver += 1
				d.font.ver += 1
			}
		}
		d.modified = macro_was_modified
		clear(&d.sel)
		for u in macro_sel do if node_find(d.root, u) != nil do append(&d.sel, u)
	} else if d.edits == macro_edits {
		// nothing in the drawing changed (only the selection or the frame shown, say): no undo step for it
		history_discard(d)
	}
	if d.font != nil do font_sync(d)
	render_invalidate()
}
