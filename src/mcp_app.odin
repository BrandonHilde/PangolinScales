package pangolin

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:unicode/utf8"

// The MCP server's Scales side (see shared_mcp.odin): the document tools, and the vector work that the macro nodes
// don't make easy: shapes and paths with their own style, SVG in and out, selecting by id, transforms by numbers,
// and glyphs of a font.

mcp_app_instructions :: proc() -> string {
	return `Pangolin Scales is a vector drawing and font editor. A drawing is a page of objects (paths, rectangles, ellipses, text, groups) with fills, strokes and gradients, saved as SVG; it can have frames for frame-by-frame animation (exported as PNGs or a GIF). A font document (.ttf/.otf, or new_font) edits one glyph at a time with the same tools.
- Coordinates are document units (1 unit = 1 pixel at 100% export), x right and y down from the page's top-left corner.
- Draw with add_shape, add_path (SVG path data), add_text or import_svg; read exact geometry with get_svg. Each object has an id (document_info); select_objects picks objects by id or name, and set_style, transform_objects and update_object change them. Operations (list_operations) work on the selection: booleans (cmd.Union ...), align, group, arrange, path operations.
- Objects are listed back to front: index 0 is the backmost. get_image shows the page on white.
- Fonts: list_glyphs, select_glyph, set_glyph (outline from SVG path data in font units, y up from the baseline), get_glyph, add_glyphs, set_font_info, preview_text. The canvas of a glyph has y down from the ascender: y_canvas = ascender - y_font.`
}

// --mcp without --show: the app with no window, answering requests until stdin closes. The user's settings are read;
// nothing of theirs is written.
mcp_headless :: proc(open: []string) -> int {
	tool_groups_default()
	name_set(&eraser_preset, "Normal")
	name_set(&sculpt_preset, "Normal")
	prefs_load()
	fonts_scan()
	d := doc_new(.Svg, "Untitled", 1024, 768)
	add_doc(d)
	for p in open {
		if ok, msg := mcp_app_open(p); !ok do fmt.eprintln(msg)
	}
	mcp_start()
	mcp_serve()
	return 0
}

// ---------------------------------------------------------------------------
// Document
// ---------------------------------------------------------------------------

MCP_INFO_MAX_OBJECTS :: 400 // document_info lists at most this many objects

@(private = "file")
json_num :: proc(sb: ^strings.Builder, v: f32) {
	strings.write_string(sb, fnum(v))
}

@(private = "file")
json_bounds :: proc(sb: ^strings.Builder, b: Bounds) {
	if bounds_empty(b) {
		strings.write_string(sb, "null")
		return
	}
	fmt.sbprintf(sb, `{{"x":%s,"y":%s,"width":%s,"height":%s}}`, fnum(b.x0), fnum(b.y0), fnum(b.x1 - b.x0), fnum(b.y1 - b.y0))
}

@(private = "file")
json_paint :: proc(sb: ^strings.Builder, p: Paint) {
	switch p.kind {
	case .None:
		strings.write_string(sb, `"none"`)
	case .Solid:
		json_color(sb, p.color)
	case .Linear, .Radial:
		fmt.sbprintf(sb, `{{"type":"%s","stops":[`, p.kind == .Linear ? "linear" : "radial")
		for i in 0 ..< p.nstops {
			if i > 0 do strings.write_byte(sb, ',')
			fmt.sbprintf(sb, `{{"offset":%s,"color":`, fnum(p.stops[i].t))
			json_color(sb, p.stops[i].color)
			strings.write_byte(sb, '}')
		}
		strings.write_string(sb, "]}")
	}
}

NODE_KIND_NAMES := [Node_Kind]string {
	.Group   = "group",
	.Path    = "path",
	.Rect    = "rect",
	.Ellipse = "ellipse",
	.Text    = "text",
}

@(private = "file")
json_object :: proc(sb: ^strings.Builder, d: ^Doc, n: ^Node, index: int, count: ^int) {
	count^ += 1
	fmt.sbprintf(sb, `{{"index":%d,"id":%d,"name":`, index, n.uid)
	json_str(sb, name_str(&n.name))
	fmt.sbprintf(sb, `,"type":"%s","bounds":`, NODE_KIND_NAMES[n.kind])
	json_bounds(sb, node_doc_bounds(d, n))
	if !n.visible do strings.write_string(sb, `,"visible":false`)
	if n.locked do strings.write_string(sb, `,"locked":true`)
	if sel_has(d, n.uid) do strings.write_string(sb, `,"selected":true`)
	if n.kind != .Group {
		strings.write_string(sb, `,"fill":`)
		json_paint(sb, n.fill)
		strings.write_string(sb, `,"stroke":`)
		json_paint(sb, n.stroke)
		if n.stroke.kind != .None {
			strings.write_string(sb, `,"stroke_width":`)
			json_num(sb, n.sw * mat_scale_factor(node_world(d.root, n)))
		}
		if n.even_odd do strings.write_string(sb, `,"fill_rule":"evenodd"`)
	}
	if n.opacity < 1 do fmt.sbprintf(sb, `,"opacity":%d`, int(math.round(n.opacity * 100)))
	if n.kind == .Text {
		strings.write_string(sb, `,"text":`)
		json_str(sb, text_str(n))
		strings.write_string(sb, `,"font":`)
		json_str(sb, name_str(&n.font))
		strings.write_string(sb, `,"size":`)
		json_num(sb, n.size)
	}
	if n.kind == .Group {
		strings.write_string(sb, `,"children":[`)
		for c, i in n.children {
			if count^ >= MCP_INFO_MAX_OBJECTS do break
			if i > 0 do strings.write_byte(sb, ',')
			json_object(sb, d, c, i, count)
		}
		strings.write_byte(sb, ']')
	}
	strings.write_byte(sb, '}')
}

mcp_app_doc_info :: proc(sb: ^strings.Builder) {
	d := doc
	if d.font != nil do font_sync(d)
	strings.write_string(sb, `{"name":`)
	json_str(sb, name_str(&d.title))
	strings.write_string(sb, `,"path":`)
	json_str(sb, d.path)
	fmt.sbprintf(sb, `,"kind":"%s","modified":%v,"width":%s,"height":%s`, d.kind == .Font ? "font" : "drawing", d.modified, fnum(d.w), fnum(d.h))
	if f := d.font; f != nil {
		strings.write_string(sb, `,"font":{"family":`)
		json_str(sb, name_str(&f.family))
		strings.write_string(sb, `,"style":`)
		json_str(sb, name_str(&f.style))
		fmt.sbprintf(sb, `,"units_per_em":%d,"ascender":%d,"descender":%d,"cap_height":%d,"x_height":%d,"line_gap":%d,"glyphs":%d`, f.upm, f.asc, f.desc, f.cap_height, f.x_height, f.line_gap, len(f.glyphs))
		if g := font_cur(d); g != nil {
			fmt.sbprintf(sb, `,"current_glyph":{{"index":%d,"name":`, f.cur)
			json_str(sb, name_str(&g.name))
			if len(g.unicodes) > 0 {
				fmt.sbprintf(sb, `,"unicode":"U+%04X","char":`, int(g.unicodes[0]))
				json_str(sb, fmt.tprintf("%c", g.unicodes[0]))
			}
			strings.write_string(sb, `,"advance":`)
			json_num(sb, g.advance)
			strings.write_string(sb, `,"bounds_font_units":`)
			json_bounds(sb, path_bounds(g.segs[:]))
			strings.write_string(sb, `}`)
		}
		strings.write_string(sb, `,"note":"The page is the current glyph: x from its origin, y down from the ascender (y_canvas = ascender - y_font). Its objects make up the glyph's outline."}`)
	}
	strings.write_string(sb, `,"objects":[`)
	count := 0
	for c, i in d.root.children {
		if count >= MCP_INFO_MAX_OBJECTS do break
		if i > 0 do strings.write_byte(sb, ',')
		json_object(sb, d, c, i, &count)
	}
	strings.write_byte(sb, ']')
	total := len(all_objects(d))
	if total > count do fmt.sbprintf(sb, `,"objects_not_listed":%d`, total - count)
	strings.write_string(sb, `,"selection":[`)
	for n, i in sel_nodes(d) {
		if i > 0 do strings.write_byte(sb, ',')
		fmt.sbprintf(sb, "%d", n.uid)
	}
	strings.write_string(sb, `],"selection_bounds":`)
	json_bounds(sb, sel_bounds(d))
	if d.kind != .Font {
		fmt.sbprintf(sb, `,"frames":%d,"active_frame":%d`, len(d.frames), d.active_frame)
		if len(d.frames) > 1 {
			strings.write_string(sb, `,"frame_durations_ms":[`)
			for f, i in d.frames {
				if i > 0 do strings.write_byte(sb, ',')
				fmt.sbprintf(sb, "%d", f.duration)
			}
			strings.write_byte(sb, ']')
		}
	}
	strings.write_string(sb, `,"new_shape_style":{"fill":`)
	json_paint(sb, cur_fill)
	strings.write_string(sb, `,"stroke":`)
	json_paint(sb, cur_stroke)
	strings.write_string(sb, `,"stroke_width":`)
	json_num(sb, cur_sw)
	strings.write_string(sb, `,"font":`)
	json_str(sb, cur_font_name())
	fmt.sbprintf(sb, `}},"undo_steps":%d,"redo_steps":%d}}`, len(d.undo), len(d.redo))
}

MCP_PIXELS_MAX :: 8192 // longest side get_image and read_pixels render

mcp_app_pixels :: proc(layer: int) -> (pix: []Color, w, h: int, msg: string) {
	d := doc
	if d.font != nil do font_sync(d)
	if max(d.w, d.h) > MCP_PIXELS_MAX do return nil, 0, 0, fmt.tprintf("the page is larger than %d units: export it with a smaller scale instead", MCP_PIXELS_MAX)
	kids := d.root.children[:]
	if layer >= 0 {
		if layer >= len(kids) do return nil, 0, 0, fmt.tprintf("layer means a top level object here: there are %d (0..%d, back to front)", len(kids), len(kids) - 1)
		// one object on a transparent page
		w, h = max(int(d.w + 0.5), 1), max(int(d.h + 0.5), 1)
		pix = make([]Color, w * h)
		r: Raster
		raster_init(&r, w, h)
		defer raster_free(&r)
		render_node(&r, pix, kids[layer], MAT_ID, 1)
		return
	}
	tmp: []Color
	tmp, w, h = render_to_pixels(d, 1, WHITE, true)
	return slice.clone(tmp), w, h, ""
}

mcp_app_new :: proc(w, h: int, bg: Color, args: json.Object) -> (ok: bool, msg: string) {
	if k, _ := mcp_arg_str(args, "kind"); strings.equal_fold(k, "font") {
		f := font_new_blank()
		d := font_edit_doc(f, "Untitled font")
		d.modified = false
		add_doc(d)
		return true, ""
	}
	d := doc_new(.Svg, "Untitled", f32(w), f32(h))
	if bg.a > 0 && bg != WHITE {
		// the page itself is white: another color is a rectangle covering it
		n := node_new(d, .Rect)
		name_set(&n.name, "Background")
		n.w, n.h = f32(w), f32(h)
		n.fill, n.stroke = paint_solid(bg), paint_none()
		append(&d.root.children, n)
	}
	d.modified = false
	add_doc(d)
	return true, ""
}

mcp_app_open :: proc(path: string) -> (ok: bool, msg: string) {
	if !os.exists(path) do return false, fmt.tprintf("there is no file %s", path)
	for d, i in docs {
		if d.path != "" && d.path == path {
			mcp_app_switch(i)
			return true, ""
		}
	}
	switch lower_ext(path) {
	case ".svg":
		d, lok := svg_load(path)
		if !lok do return false, fmt.tprintf("could not read %s as an SVG file", path)
		add_doc(d)
		recent_add(path)
		if len(svg_skipped) > 0 do return true, fmt.tprintf("opened, with %d unsupported element(s) skipped (e.g. <%s>)", len(svg_skipped), svg_skipped[0])
	case ".ttf", ".otf":
		d, fok := font_open_doc(path)
		if !fok do return false, fmt.tprintf("could not read %s as a TrueType font", path)
		d.path = strings.clone(path) // save_document without a path writes the font back
		d.modified = false
		add_doc(d)
		recent_add(path)
	case:
		return false, "Pangolin Scales opens .svg drawings and .ttf / .otf fonts"
	}
	return true, ""
}

mcp_app_save :: proc(path: string) -> (ok: bool, msg: string) {
	d := doc
	p := path
	if p == "" {
		if d.path == "" do return false, d.kind == .Font ? "the font has no file of its own yet: give a path (.ttf)" : "the drawing has no file yet: give a path"
		p = d.path
	}
	ext := d.kind == .Font ? ".ttf" : ".svg"
	if lower_ext(p) != ext do p = fmt.tprintf("%s%s", p, ext)
	return doc_save_to(d, p)
}

mcp_app_export :: proc(path: string, scale_pct: int) -> (ok: bool, msg: string) {
	d := doc
	k := -1
	switch lower_ext(path) {
	case ".png":
		k = 0
	case ".svg":
		k = 1
	case ".gif":
		k = 3
		if len(d.frames) < 2 do return false, "a GIF needs more than one frame"
	case ".ttf", ".otf":
		k = 4
	case:
		return false, "the extension must be .png, .svg, .gif (frames) or .ttf (fonts)"
	}
	scale := f32(clamp(scale_pct, 1, 10000)) / 100
	if k == 0 || k == 3 {
		if max(d.w, d.h) * scale > 30000 do return false, "the image would be larger than 30000 pixels"
	}
	return doc_export_to(d, path, k, scale, true)
}

mcp_app_docs :: proc() -> (names: []string, active: int) {
	out := make([]string, len(docs), context.temp_allocator)
	for d, i in docs {
		out[i] = fmt.tprintf("%s (%s, %sx%s)%s", doc_display_name(d), d.kind == .Font ? "font" : "drawing", fnum(d.w), fnum(d.h), d.path != "" ? fmt.tprintf(" %s", d.path) : "")
		if d == doc do active = i
	}
	return out, active
}

mcp_app_switch :: proc(i: int) -> bool {
	if i < 0 || i >= len(docs) do return false
	if docs[i] == doc do return true
	tools_cancel()
	stop_playback()
	play_tag = -1
	doc = docs[i]
	render_invalidate()
	return true
}

mcp_app_close :: proc(discard: bool) -> (ok: bool, msg: string) {
	if doc.modified && !discard do return false, "the document has unsaved changes: save it, or pass discard: true"
	doc_close_now(doc)
	return true, ""
}

mcp_app_undo :: proc(redo: bool) -> bool {
	d := doc
	tools_cancel()
	stop_playback()
	if len(redo ? d.redo : d.undo) == 0 do return false
	if redo do history_redo(d)
	else do history_undo(d)
	if d.font != nil do font_sync(d)
	render_invalidate()
	return true
}

// ---------------------------------------------------------------------------
// Arguments
// ---------------------------------------------------------------------------

// A paint from a JSON value: a color, "none", or {"type": "linear" | "radial", "from", "to", "angle"} (a gradient
// across box `b`).
@(private = "file")
mcp_paint :: proc(v: json.Value, b: Bounds) -> (p: Paint, ok: bool) {
	#partial switch x in v {
	case json.String:
		if strings.equal_fold(string(x), "none") || strings.equal_fold(string(x), "transparent") do return paint_none(), true
	case json.Null:
		return paint_none(), true
	case json.Object:
		t, _ := x["type"].(json.String)
		kind := 0
		switch strings.to_lower(string(t), context.temp_allocator) {
		case "linear":
			kind = 2
		case "radial":
			kind = 3
		case "solid", "":
			kind = 0
		case "none":
			return paint_none(), true
		case:
			return
		}
		c1, ok1 := mcp_arg_color(x, "from", {0, 0, 0, 255})
		if kind == 0 {
			c1, ok1 = mcp_arg_color(x, "color", c1)
		}
		c2, ok2 := mcp_arg_color(x, "to", {255, 255, 255, 255})
		if !ok1 || !ok2 do return
		ang, _ := mcp_arg_num(x, "angle")
		return make_paint(kind, c1, c2, f32(ang), b), true
	}
	c := mcp_color(v) or_return
	return paint_solid(c), true
}

PAINT_HELP :: `a color ("#ff8800", "rgb(...)", a CSS name, [r,g,b(,a)]), "none", or a gradient {"type":"linear"|"radial","from":color,"to":color,"angle":degrees (linear: 0 runs left to right, 90 top to bottom)}.`

STYLE_PROPS :: `"fill":{"description":"Fill paint. A color (\"#ff8800\", \"rgb(...)\", a CSS name, [r,g,b(,a)]), \"none\", or a gradient {\"type\":\"linear\"|\"radial\",\"from\":color,\"to\":color,\"angle\":degrees (linear: 0 runs left to right, 90 top to bottom)}."},
"stroke":{"description":"Outline paint, same forms as fill."},
"stroke_width":{"type":"number","minimum":0,"description":"Outline width in document units."},
"opacity":{"type":"number","minimum":0,"maximum":100,"description":"Percent: 100 is solid."},
"cap":{"type":"string","enum":["butt","round","square"]},
"join":{"type":"string","enum":["miter","round","bevel"]},
"dash":{"description":"\"solid\", \"dashed\", \"dotted\", \"dash-dot\", or a list of up to 4 on/off lengths."},
"fill_rule":{"type":"string","enum":["nonzero","evenodd"]}`

// Applies the style arguments to `n`. False (with the reason in `r`) if one doesn't make sense. Lengths are in
// document units: `k` is how much the object's own transform and its groups' scale it (1 for a new object).
@(private = "file")
style_from_args :: proc(n: ^Node, args: json.Object, r: ^Mcp_Result, k: f32 = 1) -> bool {
	k := max(k, 1e-6)
	b := node_local_bounds(n)
	if v, has := args["fill"]; has {
		p, ok := mcp_paint(v, b)
		if !ok {
			mcp_fail(r, "fill must be " + PAINT_HELP)
			return false
		}
		n.fill = p
	}
	if v, has := args["stroke"]; has {
		p, ok := mcp_paint(v, b)
		if !ok {
			mcp_fail(r, "stroke must be " + PAINT_HELP)
			return false
		}
		n.stroke = p
		if p.kind != .None && n.sw <= 0 do n.sw = 1
	}
	if w, ok := mcp_arg_num(args, "stroke_width"); ok {
		if w < 0 {
			mcp_fail(r, "stroke_width can't be negative")
			return false
		}
		n.sw = f32(w) / k
	}
	if o, ok := mcp_arg_num(args, "opacity"); ok do n.opacity = clamp(f32(o) / 100, 0, 1)
	if s, ok := mcp_arg_str(args, "cap"); ok {
		switch strings.to_lower(s, context.temp_allocator) {
		case "butt":
			n.cap = .Butt
		case "round":
			n.cap = .Round
		case "square":
			n.cap = .Square
		case:
			mcp_fail(r, "cap must be butt, round or square")
			return false
		}
	}
	if s, ok := mcp_arg_str(args, "join"); ok {
		switch strings.to_lower(s, context.temp_allocator) {
		case "miter":
			n.join = .Miter
		case "round":
			n.join = .Round
		case "bevel":
			n.join = .Bevel
		case:
			mcp_fail(r, "join must be miter, round or bevel")
			return false
		}
	}
	if v, has := args["dash"]; has {
		w := max(n.sw, 1)
		#partial switch x in v {
		case json.String:
			switch strings.to_lower(string(x), context.temp_allocator) {
			case "solid", "none":
				n.ndash = 0
			case "dashed":
				n.ndash, n.dash = 2, {w * 4, w * 2, 0, 0}
			case "dotted":
				n.ndash, n.dash = 2, {0.01, w * 2, 0, 0}
				n.cap = .Round
			case "dash-dot":
				n.ndash, n.dash = 4, {w * 4, w * 2, 0.01, w * 2}
			case:
				mcp_fail(r, "dash must be solid, dashed, dotted, dash-dot or a list of lengths")
				return false
			}
		case json.Array:
			if len(x) > 4 {
				mcp_fail(r, "dash takes at most 4 lengths")
				return false
			}
			n.ndash = 0
			n.dash = {}
			for e, i in x {
				l: f64
				#partial switch y in e {
				case json.Integer:
					l = f64(y)
				case json.Float:
					l = y
				case:
					mcp_fail(r, "dash lengths must be numbers")
					return false
				}
				n.dash[i] = max(f32(l), 0) / k
				n.ndash += 1
			}
			if n.ndash % 2 == 1 && n.ndash < 4 {
				// an odd list repeats, as in SVG
				for i in 0 ..< n.ndash do if n.ndash + i < 4 do n.dash[n.ndash + i] = n.dash[i]
				n.ndash = min(n.ndash * 2, 4)
			}
		case:
			mcp_fail(r, "dash must be a name or a list of lengths")
			return false
		}
	}
	if s, ok := mcp_arg_str(args, "fill_rule"); ok {
		switch strings.to_lower(s, context.temp_allocator) {
		case "nonzero":
			n.even_odd = false
		case "evenodd":
			n.even_odd = true
		case:
			mcp_fail(r, "fill_rule must be nonzero or evenodd")
			return false
		}
	}
	return true
}

// The name argument, if given.
@(private = "file")
name_arg :: proc(n: ^Node, args: json.Object) {
	if s, ok := mcp_arg_str(args, "name"); ok && strings.trim_space(s) != "" do name_set(&n.name, strings.trim_space(s))
}

// Selects the objects whose ids are listed in args["ids"], if given. False (with the reason) if one isn't there.
@(private = "file")
select_ids :: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
	v, has := args["ids"]
	if !has do return true
	ids, ok := v.(json.Array)
	if !ok {
		mcp_fail(r, "ids must be a list of object ids (document_info)")
		return false
	}
	clear(&d.sel)
	for e in ids {
		id: i64
		#partial switch x in e {
		case json.Integer:
			id = x
		case json.Float:
			id = i64(x)
		case:
			mcp_fail(r, "ids must be numbers")
			return false
		}
		n := node_find(d.root, u32(id))
		if n == nil || n == d.root {
			mcp_failf(r, "there is no object with id %d: see document_info", id)
			return false
		}
		if !sel_has(d, n.uid) do append(&d.sel, n.uid)
	}
	return true
}

// Runs `body` as one undo step; a failure puts the document back.
@(private = "file")
mcp_edit :: proc(r: ^Mcp_Result, args: json.Object, body: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool, summary := true) {
	if ok, msg := macro_begin(); !ok {
		mcp_fail(r, msg)
		return
	}
	ok := body(doc, args, r)
	macro_end(ok)
	if ok && summary do mcp_doc_summary(r)
	if !ok && !r.error do r.error = true
}

@(private = "file")
num_arg :: proc(args: json.Object, key: string, def: f32) -> f32 {
	v, ok := mcp_arg_num(args, key)
	return ok ? f32(v) : def
}

// A point from [x, y].
@(private = "file")
point_arg :: proc(args: json.Object, key: string) -> (p: Vec2, has, ok: bool) {
	v, h := args[key]
	if !h do return {}, false, true
	pts, pok := mcp_points(v)
	if !pok || len(pts) != 1 do return {}, true, false
	return pts[0], true, true
}

// ---------------------------------------------------------------------------
// Drawing
// ---------------------------------------------------------------------------

@(private = "file")
add_shape :: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
	kind, _ := mcp_arg_str(args, "shape")
	n: ^Node
	switch strings.to_lower(kind, context.temp_allocator) {
	case "rect", "rectangle", "square":
		n = new_shape(d, .Rect)
		n.x, n.y = num_arg(args, "x", 0), num_arg(args, "y", 0)
		n.w = num_arg(args, "width", 100)
		n.h = num_arg(args, "height", n.w)
		rad := num_arg(args, "corner_radius", 0)
		n.rx = min(rad, n.w / 2, n.h / 2)
		n.ry = n.rx
		if n.w < 0 || n.h < 0 {
			mcp_fail(r, "width and height can't be negative")
			return false
		}
	case "ellipse", "circle":
		n = new_shape(d, .Ellipse)
		if strings.equal_fold(kind, "circle") do name_set(&n.name, "Circle")
		n.x, n.y = num_arg(args, "cx", 50), num_arg(args, "cy", 50)
		rr := num_arg(args, "r", 50)
		n.w = num_arg(args, "rx", rr)
		n.h = num_arg(args, "ry", n.w)
		if n.w < 0 || n.h < 0 {
			mcp_fail(r, "the radii can't be negative")
			return false
		}
	case "polygon", "star":
		n = new_shape(d, .Path)
		star := strings.equal_fold(kind, "star")
		name_set(&n.name, star ? "Star" : "Polygon")
		sides := mcp_arg_int(args, "sides", 5)
		if sides < 3 || sides > 500 {
			mcp_fail(r, "sides must be 3..500")
			return false
		}
		polygon_path(&n.segs, {num_arg(args, "cx", 50), num_arg(args, "cy", 50)}, num_arg(args, "r", 50), sides, star, clamp(num_arg(args, "inner", 0.5), 0.01, 0.99), num_arg(args, "rotation", 0))
	case "line":
		n = new_shape(d, .Path)
		name_set(&n.name, "Line")
		n.fill = paint_none()
		if n.stroke.kind == .None do n.stroke = paint_solid({40, 30, 24, 255})
		if n.sw <= 0 do n.sw = 1
		path_move(&n.segs, {num_arg(args, "x1", 0), num_arg(args, "y1", 0)})
		path_line(&n.segs, {num_arg(args, "x2", 100), num_arg(args, "y2", 100)})
	case "polyline", "points":
		pts, ok := mcp_points(args["points"])
		if !ok || len(pts) < 2 {
			mcp_fail(r, "points must be [[x, y], ...] with at least 2 points")
			return false
		}
		n = new_shape(d, .Path)
		closed := mcp_arg_bool(args, "closed", false)
		name_set(&n.name, closed ? "Polygon" : "Polyline")
		if !closed do n.fill = paint_none()
		for p, i in pts {
			if i == 0 do path_move(&n.segs, p)
			else do path_line(&n.segs, p)
		}
		if closed do path_close(&n.segs)
	case:
		mcp_fail(r, "shape must be rect, ellipse, circle, polygon, star, line or polyline")
		return false
	}
	if !style_from_args(n, args, r) {
		node_free(n)
		return false
	}
	name_arg(n, args)
	add_object(d, n, "")
	mcp_textf(r, "Added %s id %d.", NODE_KIND_NAMES[n.kind], n.uid)
	return true
}

@(private = "file")
add_path :: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
	s, _ := mcp_arg_str(args, "d")
	segs := make(Path, context.temp_allocator)
	parse_path_data(s, &segs)
	if len(segs) == 0 {
		mcp_fail(r, "d must be SVG path data, like \"M10 10 L90 10 L50 80 Z\"")
		return false
	}
	n := new_shape(d, .Path)
	n.segs = path_clone(segs[:])
	if _, has := args["fill"]; !has && path_has_unclosed_subpath(segs[:]) {
		n.fill = paint_none() // an open path is a line: it takes no fill unless one is asked for
	}
	if !style_from_args(n, args, r) {
		node_free(n)
		return false
	}
	name_arg(n, args)
	add_object(d, n, "")
	mcp_textf(r, "Added path id %d, %d segments.", n.uid, len(n.segs))
	return true
}

@(private = "file")
add_text :: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
	s, _ := mcp_arg_str(args, "text")
	if s == "" {
		mcp_fail(r, "text is required")
		return false
	}
	font := cur_font_name()
	if f, has := mcp_arg_str(args, "font"); has && f != "" {
		font = font_lookup(f)
		if font == "" {
			mcp_failf(r, "no font matches %q: see list_fonts", f)
			return false
		}
	}
	n := new_shape(d, .Text)
	n.x, n.y = num_arg(args, "x", 0), num_arg(args, "y", 0)
	n.size = num_arg(args, "size", cur_text_size)
	if n.size <= 0 {
		mcp_fail(r, "size must be above 0")
		return false
	}
	n.font = make_name(font)
	n.stroke = paint_none()
	append(&n.text, ..transmute([]u8)s)
	first, _, _ := strings.partition(s, "\n")
	name_set(&n.name, first)
	if !style_from_args(n, args, r) {
		node_free(n)
		return false
	}
	name_arg(n, args)
	switch a, _ := mcp_arg_str(args, "align"); strings.to_lower(a, context.temp_allocator) {
	case "center", "centre", "middle":
		b := text_bounds(n)
		n.x -= (b.x0 + b.x1) / 2 - n.x
	case "right", "end":
		b := text_bounds(n)
		n.x -= b.x1 - n.x
	}
	add_object(d, n, "")
	b := node_doc_bounds(d, n)
	mcp_textf(r, "Added text id %d; it covers x=%s..%s, y=%s..%s.", n.uid, fnum(b.x0), fnum(b.x1), fnum(b.y0), fnum(b.y1))
	return true
}

@(private = "file")
import_svg :: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
	s, _ := mcp_arg_str(args, "svg")
	if strings.trim_space(s) == "" {
		mcp_fail(r, "svg is required")
		return false
	}
	if !strings.contains(s, "<svg") {
		// elements alone: in the document's own units
		s = fmt.tprintf(`<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s">%s</svg>`, fnum(d.w), fnum(d.h), s)
	}
	src, ok := svg_parse(s)
	if !ok {
		mcp_fail(r, "that isn't SVG that can be read")
		return false
	}
	defer doc_free(src)
	kids := frame_root(src, 0).children[:]
	if len(kids) == 0 {
		mcp_fail(r, "the SVG has nothing drawable in it")
		return false
	}
	n := doc_add_objects(d, kids)
	doc_changed(d)
	sb := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sb, "Added %d object(s), now selected: ids", n)
	for u in d.sel do fmt.sbprintf(&sb, " %d", u)
	if len(svg_skipped) > 0 do fmt.sbprintf(&sb, ". Skipped unsupported elements, e.g. <%s>", svg_skipped[0])
	mcp_text(r, strings.to_string(sb))
	return true
}

// ---------------------------------------------------------------------------
// Changing objects
// ---------------------------------------------------------------------------

@(private = "file")
select_objects :: proc(args: json.Object, r: ^Mcp_Result) {
	d := doc
	add := mcp_arg_bool(args, "add", false)
	if mcp_arg_bool(args, "none", false) {
		clear(&d.sel)
		mcp_text(r, "Nothing is selected.")
		return
	}
	found := make([dynamic]^Node, context.temp_allocator)
	if mcp_arg_bool(args, "all", false) {
		for c in d.root.children do if c.visible && !c.locked do append(&found, c)
	}
	if v, has := args["ids"]; has {
		ids, ok := v.(json.Array)
		if !ok {
			mcp_fail(r, "ids must be a list of object ids")
			return
		}
		for e in ids {
			id: i64
			#partial switch x in e {
			case json.Integer:
				id = x
			case json.Float:
				id = i64(x)
			}
			n := node_find(d.root, u32(id))
			if n == nil || n == d.root {
				mcp_failf(r, "there is no object with id %d: see document_info", id)
				return
			}
			append(&found, n)
		}
	}
	if v, has := args["names"]; has {
		names, ok := v.(json.Array)
		if !ok {
			mcp_fail(r, "names must be a list of names")
			return
		}
		for e in names {
			s, _ := e.(json.String)
			n := object_by_name(d, string(s))
			if n == nil {
				mcp_failf(r, "there is no object called %q", s)
				return
			}
			append(&found, n)
		}
	}
	if v, has := args["indices"]; has {
		idx, ok := v.(json.Array)
		if !ok {
			mcp_fail(r, "indices must be a list of top level indices")
			return
		}
		for e in idx {
			i := -1
			#partial switch x in e {
			case json.Integer:
				i = int(x)
			}
			if i < 0 || i >= len(d.root.children) {
				mcp_failf(r, "there is no top level object %v (0..%d)", e, len(d.root.children) - 1)
				return
			}
			append(&found, d.root.children[i])
		}
	}
	if t, has := mcp_arg_str(args, "type"); has {
		want := -1
		for name, k in NODE_KIND_NAMES do if strings.equal_fold(name, t) do want = int(k)
		if want < 0 {
			mcp_fail(r, "type must be path, rect, ellipse, text or group")
			return
		}
		for n in all_objects(d) do if int(n.kind) == want && n.visible && !n.locked do append(&found, n)
	}
	if !add do clear(&d.sel)
	for n in found do if !sel_has(d, n.uid) do append(&d.sel, n.uid)
	sb := strings.builder_make(context.temp_allocator)
	sel := sel_nodes(d)
	fmt.sbprintf(&sb, "%d selected:", len(sel))
	for n in sel do fmt.sbprintf(&sb, " %d (%s)", n.uid, name_str(&n.name))
	if len(sel) > 0 {
		b := sel_bounds(d)
		fmt.sbprintf(&sb, "; bounds x=%s y=%s width=%s height=%s", fnum(b.x0), fnum(b.y0), fnum(bounds_w(b)), fnum(bounds_h(b)))
	}
	mcp_text(r, strings.to_string(sb))
}

@(private = "file")
set_style :: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
	if !select_ids(d, args, r) do return false
	nodes := sel_nodes(d)
	if len(nodes) == 0 {
		// the style new shapes get
		tmp := Node{fill = cur_fill, stroke = cur_stroke, sw = cur_sw, cap = cur_cap, join = cur_join, miter = cur_miter, dash = cur_dash, ndash = cur_ndash, opacity = 1}
		if !style_from_args(&tmp, args, r) do return false
		cur_fill, cur_stroke, cur_sw, cur_cap, cur_join, cur_dash, cur_ndash = tmp.fill, tmp.stroke, tmp.sw, tmp.cap, tmp.join, tmp.dash, tmp.ndash
		mcp_text(r, "Nothing is selected: set the style new shapes get.")
		return true
	}
	history_push(d)
	// inside a selected group, what it holds
	targets := make([dynamic]^Node, context.temp_allocator)
	add :: proc(n: ^Node, out: ^[dynamic]^Node) {
		if n.kind != .Group {
			append(out, n)
			return
		}
		for c in n.children do if !c.locked do add(c, out)
	}
	for n in nodes do add(n, &targets)
	for n in targets {
		if !style_from_args(n, args, r, mat_scale_factor(node_world(d.root, n))) do return false
	}
	for n in nodes do name_arg(n, args)
	doc_changed(d)
	mcp_textf(r, "Styled %d object(s).", len(targets))
	return true
}

@(private = "file")
anchor_arg :: proc(args: json.Object, b: Bounds, def: int, r: ^Mcp_Result) -> (p: Vec2, ok: bool) {
	v, has := args["anchor"]
	if !has do return anchor_point(b, def), true
	#partial switch x in v {
	case json.String:
		for k, i in ANCHOR_KEYS do if strings.equal_fold(k, string(x)) do return anchor_point(b, i), true
	case json.Array:
		pts, pok := mcp_points(v)
		if pok && len(pts) == 1 do return pts[0], true
	}
	mcp_fail(r, "anchor must be one of top-left, top, top-right, left, center, right, bottom-left, bottom, bottom-right, or a point [x, y]")
	return
}

@(private = "file")
transform_objects :: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
	if !select_ids(d, args, r) do return false
	if len(sel_nodes(d)) == 0 {
		mcp_fail(r, "nothing is selected: give ids, or select objects first")
		return false
	}
	history_push(d)
	apply :: proc(d: ^Doc, m: Mat) {
		for n in sel_nodes(d) do node_apply_world(d, n, n.xf, m)
	}
	around :: proc(m: Mat, p: Vec2) -> Mat {
		return mat_mul(mat_translate(p.x, p.y), mat_mul(m, mat_translate(-p.x, -p.y)))
	}
	did := false
	if v, has := args["size"]; has {
		pts, ok := mcp_points(v)
		if !ok || len(pts) != 1 {
			mcp_fail(r, "size must be [width, height]; 0 for one of them keeps the proportions")
			return false
		}
		b := sel_bounds(d)
		w, h := pts[0].x, pts[0].y
		bw, bh := bounds_w(b), bounds_h(b)
		sx, sy: f32
		switch {
		case w > 0 && h > 0 && bw > 0 && bh > 0:
			sx, sy = w / bw, h / bh
		case w > 0 && bw > 0:
			sx = w / bw
			sy = sx
		case h > 0 && bh > 0:
			sy = h / bh
			sx = sy
		case:
			mcp_fail(r, "size needs a width or height above 0, and a selection with that extent")
			return false
		}
		p := anchor_arg(args, b, 0, r) or_return
		apply(d, around(mat_scale(sx, sy), p))
		did = true
	}
	if v, has := args["scale"]; has {
		sx, sy: f32
		#partial switch x in v {
		case json.Integer:
			sx = f32(x)
			sy = sx
		case json.Float:
			sx = f32(x)
			sy = sx
		case json.Array:
			pts, ok := mcp_points(v)
			if !ok || len(pts) != 1 {
				mcp_fail(r, "scale must be a factor or [sx, sy]")
				return false
			}
			sx, sy = pts[0].x, pts[0].y
		}
		if sx == 0 || sy == 0 {
			mcp_fail(r, "scale must be a factor (1 keeps the size) or [sx, sy], not 0")
			return false
		}
		p := anchor_arg(args, sel_bounds(d), 4, r) or_return
		apply(d, around(mat_scale(sx, sy), p))
		did = true
	}
	if v, has := args["skew"]; has {
		pts, ok := mcp_points(v)
		if !ok || len(pts) != 1 || abs(pts[0].x) >= 89 || abs(pts[0].y) >= 89 {
			mcp_fail(r, "skew must be [x_degrees, y_degrees], each under 89")
			return false
		}
		p := anchor_arg(args, sel_bounds(d), 4, r) or_return
		apply(d, around(Mat{1, math.tan(deg2rad(pts[0].y)), math.tan(deg2rad(pts[0].x)), 1, 0, 0}, p))
		did = true
	}
	if a, ok := mcp_arg_num(args, "rotate"); ok {
		p := anchor_arg(args, sel_bounds(d), 4, r) or_return
		apply(d, around(mat_rotate(deg2rad(f32(a))), p))
		did = true
	}
	if mv, has, ok := point_arg(args, "move"); has {
		if !ok {
			mcp_fail(r, "move must be [dx, dy]")
			return false
		}
		apply(d, mat_translate(mv.x, mv.y))
		did = true
	}
	if to, has, ok := point_arg(args, "move_to"); has {
		if !ok {
			mcp_fail(r, "move_to must be [x, y]")
			return false
		}
		b := sel_bounds(d)
		k := 0
		if s, sok := mcp_arg_str(args, "anchor"); sok {
			for key, i in ANCHOR_KEYS do if strings.equal_fold(key, s) do k = i
		}
		p := anchor_point(b, k)
		apply(d, mat_translate(to.x - p.x, to.y - p.y))
		did = true
	}
	if !did {
		mcp_fail(r, "give move, move_to, scale, size, rotate or skew")
		return false
	}
	doc_changed(d)
	b := sel_bounds(d)
	mcp_textf(r, "The selection now covers x=%s y=%s width=%s height=%s.", fnum(b.x0), fnum(b.y0), fnum(bounds_w(b)), fnum(bounds_h(b)))
	return true
}

@(private = "file")
update_object :: proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
	id := mcp_arg_int(args, "id", -1)
	n := id > 0 ? node_find(d.root, u32(id)) : nil
	if n == nil || n == d.root {
		mcp_fail(r, "id must be an object's id (document_info)")
		return false
	}
	history_push(d)
	if v, ok := args["visible"].(json.Boolean); ok do n.visible = bool(v)
	if v, ok := args["locked"].(json.Boolean); ok do n.locked = bool(v)
	if s, ok := mcp_arg_str(args, "text"); ok {
		if n.kind != .Text {
			mcp_fail(r, "only a text object has text")
			return false
		}
		clear(&n.text)
		append(&n.text, ..transmute([]u8)s)
	}
	if f, ok := mcp_arg_str(args, "font"); ok {
		if n.kind != .Text {
			mcp_fail(r, "only a text object has a font")
			return false
		}
		name := font_lookup(f)
		if name == "" {
			mcp_failf(r, "no font matches %q: see list_fonts", f)
			return false
		}
		n.font = make_name(name)
	}
	if sz, ok := mcp_arg_num(args, "size"); ok {
		if n.kind != .Text || sz <= 0 {
			mcp_fail(r, "size is a text object's font size, above 0")
			return false
		}
		n.size = f32(sz)
	}
	if s, ok := mcp_arg_str(args, "d"); ok {
		if n.kind == .Group {
			mcp_fail(r, "a group has no outline of its own")
			return false
		}
		segs := make(Path, context.temp_allocator)
		parse_path_data(s, &segs)
		if len(segs) == 0 {
			mcp_fail(r, "d must be SVG path data")
			return false
		}
		// in document units: undo the transforms of the object and its groups
		inv, iok := mat_inv(node_parent_world(d, n))
		if !iok {
			mcp_fail(r, "the object's group is squashed flat")
			return false
		}
		path_transform(segs[:], inv)
		if n.kind == .Text do clear(&n.text)
		n.kind = .Path
		delete(n.segs)
		n.segs = path_clone(segs[:])
		n.xf = MAT_ID
	}
	if !style_from_args(n, args, r, mat_scale_factor(node_world(d.root, n))) do return false
	name_arg(n, args)
	doc_changed(d)
	mcp_textf(r, "Updated object %d.", n.uid)
	return true
}

// The selected objects (or all) as an SVG document.
@(private = "file")
get_svg :: proc(args: json.Object, r: ^Mcp_Result) {
	d := doc
	if d.font != nil do font_sync(d)
	saved := svg_opts
	defer svg_opts = saved
	svg_opts.precision = clamp(mcp_arg_int(args, "precision", 3), 0, 6)
	if v, has := args["ids"]; has {
		ids, ok := v.(json.Array)
		if !ok {
			mcp_fail(r, "ids must be a list of object ids")
			return
		}
		tmp := doc_new(.Svg, "part", d.w, d.h)
		defer doc_free(tmp)
		for e in ids {
			id, _ := e.(json.Integer)
			n := node_find(d.root, u32(id))
			if n == nil || n == d.root {
				mcp_failf(r, "there is no object with id %d", id)
				return
			}
			c := node_clone(n)
			c.xf = mat_mul(node_parent_world(d, n), n.xf) // where it is on the page, out of its groups
			append(&tmp.root.children, c)
		}
		mcp_text(r, svg_string(tmp))
		return
	}
	mcp_text(r, svg_string(d))
}

// ---------------------------------------------------------------------------
// Fonts
// ---------------------------------------------------------------------------

@(private = "file")
font_doc_check :: proc(r: ^Mcp_Result) -> ^Doc {
	d := doc
	if d.kind != .Font || d.font == nil {
		mcp_fail(r, "the active document is not a font: open a .ttf/.otf, or use new_font (switch_document to pick another)")
		return nil
	}
	font_sync(d)
	return d
}

// The glyph a JSON value names: an index, one character, "U+0041" / "0x41", or a glyph name. -1 if none.
@(private = "file")
glyph_find :: proc(f: ^Font_Doc, v: json.Value) -> int {
	#partial switch x in v {
	case json.Integer:
		return int(x) >= 0 && int(x) < len(f.glyphs) ? int(x) : -1
	case json.String:
		s := string(x)
		cp := rune(-1)
		if utf8.rune_count_in_string(s) == 1 {
			for c in s do cp = c
		} else if len(s) > 2 && (strings.has_prefix(strings.to_upper(s, context.temp_allocator), "U+") || strings.has_prefix(strings.to_lower(s, context.temp_allocator), "0x")) {
			if n, ok := strconv.parse_int(s[2:], 16); ok do cp = rune(n)
		}
		if cp >= 0 {
			for g, i in f.glyphs do for u in g.unicodes do if u == cp do return i
		}
		for &g, i in f.glyphs do if name_str(&g.name) == s do return i
		if cp < 0 do for &g, i in f.glyphs do if strings.equal_fold(name_str(&g.name), s) do return i
	}
	return -1
}

@(private = "file")
glyph_line :: proc(sb: ^strings.Builder, f: ^Font_Doc, i: int) {
	g := &f.glyphs[i]
	fmt.sbprintf(sb, `{{"index":%d,"name":`, i)
	json_str(sb, name_str(&g.name))
	if len(g.unicodes) > 0 {
		fmt.sbprintf(sb, `,"unicode":"U+%04X","char":`, int(g.unicodes[0]))
		json_str(sb, fmt.tprintf("%c", g.unicodes[0]))
	}
	strings.write_string(sb, `,"advance":`)
	json_num(sb, g.advance)
	strings.write_string(sb, `,"bounds":`)
	json_bounds(sb, path_bounds(g.segs[:]))
	if i == f.cur do strings.write_string(sb, `,"current":true`)
	strings.write_byte(sb, '}')
}

@(private = "file")
list_glyphs :: proc(args: json.Object, r: ^Mcp_Result) {
	d := font_doc_check(r)
	if d == nil do return
	f := d.font
	filter, _ := mcp_arg_str(args, "search")
	sb := strings.builder_make(context.temp_allocator)
	strings.write_byte(&sb, '[')
	k := 0
	for i in 0 ..< len(f.glyphs) {
		if !glyph_matches(&f.glyphs[i], filter) do continue
		if k > 0 do strings.write_string(&sb, ",\n")
		glyph_line(&sb, f, i)
		k += 1
	}
	strings.write_byte(&sb, ']')
	mcp_text(r, strings.to_string(sb))
}

@(private = "file")
select_glyph :: proc(args: json.Object, r: ^Mcp_Result) {
	d := font_doc_check(r)
	if d == nil do return
	gi := glyph_find(d.font, args["glyph"])
	if gi < 0 {
		mcp_fail(r, "glyph must be an index, a character, \"U+0041\" or a glyph name (list_glyphs)")
		return
	}
	if gi != d.font.cur {
		if dialog.kind != .None {
			mcp_fail(r, mcp_window_open(dialog.kind))
			return
		}
		font_select_glyph(d, gi)
	}
	mcp_doc_summary(r)
}

@(private = "file")
get_glyph :: proc(args: json.Object, r: ^Mcp_Result) {
	d := font_doc_check(r)
	if d == nil do return
	gi := d.font.cur
	if v, has := args["glyph"]; has {
		gi = glyph_find(d.font, v)
		if gi < 0 {
			mcp_fail(r, "no such glyph (list_glyphs)")
			return
		}
	}
	saved := svg_opts
	defer svg_opts = saved
	svg_opts.precision = clamp(mcp_arg_int(args, "precision", 2), 0, 6)
	sb := strings.builder_make(context.temp_allocator)
	glyph_line(&sb, d.font, gi)
	strings.write_string(&sb, "\nOutline in font units (y up from the baseline):\n")
	strings.write_string(&sb, path_data(d.font.glyphs[gi].segs[:]))
	mcp_text(r, strings.to_string(sb))
}

@(private = "file")
set_glyph :: proc(args: json.Object, r: ^Mcp_Result) {
	d := font_doc_check(r)
	if d == nil do return
	f := d.font
	if v, has := args["glyph"]; has {
		gi := glyph_find(f, v)
		if gi < 0 {
			mcp_fail(r, "no such glyph (list_glyphs; add_glyphs adds one)")
			return
		}
		// another glyph has its own undo history: going to it isn't a change
		if gi != f.cur {
			if dialog.kind != .None {
				mcp_fail(r, mcp_window_open(dialog.kind))
				return
			}
			font_select_glyph(d, gi)
		}
	}
	mcp_edit(r, args, proc(d: ^Doc, args: json.Object, r: ^Mcp_Result) -> bool {
		f := d.font
		g := font_cur(d)
		if s, has := mcp_arg_str(args, "d"); has {
			segs := make(Path, context.temp_allocator)
			parse_path_data(s, &segs)
			if len(segs) == 0 && strings.trim_space(s) != "" {
				mcp_fail(r, "d must be SVG path data in font units, like \"M50 0 L300 700 L550 0 Z\"")
				return false
			}
			if mcp_arg_bool(args, "y_down", false) {
				// given in the canvas's units: to font units
				for &sg in segs {
					sg.p.y = f.em_top - sg.p.y
					sg.c1.y = f.em_top - sg.c1.y
					sg.c2.y = f.em_top - sg.c2.y
				}
			}
			history_push(d)
			font_set_outline(d, segs[:])
			doc_changed(d)
		}
		if a, ok := mcp_arg_num(args, "advance"); ok {
			if a < 0 {
				mcp_fail(r, "advance can't be negative")
				return false
			}
			g.advance = f32(a)
			g.ver += 1
			f.ver += 1
			d.modified = true
		}
		if s, ok := mcp_arg_str(args, "name"); ok && strings.trim_space(s) != "" {
			name_set(&g.name, strings.trim_space(s))
			f.ver += 1
			d.modified = true
		}
		if s, ok := mcp_arg_str(args, "unicode"); ok {
			t := strings.trim_space(s)
			if strings.has_prefix(strings.to_upper(t, context.temp_allocator), "U+") do t = t[2:]
			if t == "" {
				clear(&g.unicodes)
			} else if v, vok := strconv.parse_int(t, 16); vok && v >= 0 && v <= 0x10ffff {
				if len(g.unicodes) > 0 do g.unicodes[0] = rune(v)
				else do append(&g.unicodes, rune(v))
			} else {
				mcp_fail(r, "unicode must be a hex code like \"0041\" or \"U+0041\"")
				return false
			}
			f.ver += 1
			d.modified = true
		}
		font_sync(d)
		sb := strings.builder_make(context.temp_allocator)
		strings.write_string(&sb, "Glyph now: ")
		glyph_line(&sb, f, f.cur)
		mcp_text(r, strings.to_string(sb))
		return true
	}, summary = false)
}

@(private = "file")
add_glyphs :: proc(args: json.Object, r: ^Mcp_Result) {
	d := font_doc_check(r)
	if d == nil do return
	f := d.font
	chars, _ := mcp_arg_str(args, "chars")
	if chars == "" {
		mcp_fail(r, "chars is required: the characters to add glyphs for, like \"abc0123\"")
		return
	}
	added := make([dynamic]string, context.temp_allocator)
	for cp in chars {
		exists := false
		for g in f.glyphs do for u in g.unicodes do if u == cp do exists = true
		if exists do continue
		append(&f.glyphs, font_default_glyph(cp, cp == ' ' ? f32(f.upm) / 4 : f32(f.upm) * 0.6))
		append(&added, fmt.tprintf("%c (index %d)", cp, len(f.glyphs) - 1))
	}
	f.ver += 1
	if len(added) > 0 do d.modified = true
	mcp_textf(r, "Added %d glyph(s)%s%s. They have no outline yet: set_glyph draws one. (Adding glyphs isn't undone by undo.)", len(added), len(added) > 0 ? ": " : "", strings.join(added[:], ", ", context.temp_allocator))
}

@(private = "file")
set_font_info :: proc(args: json.Object, r: ^Mcp_Result) {
	d := font_doc_check(r)
	if d == nil do return
	f := d.font
	if s, ok := mcp_arg_str(args, "family"); ok do name_set(&f.family, s)
	if s, ok := mcp_arg_str(args, "style"); ok do name_set(&f.style, s)
	metrics := false
	set :: proc(args: json.Object, key: string, v: ^int, lo, hi: int, changed: ^bool) {
		if n, ok := mcp_arg_num(args, key); ok {
			nv := clamp(int(math.round(n)), lo, hi)
			if nv != v^ do changed^ = true
			v^ = nv
		}
	}
	set(args, "ascender", &f.asc, 0, 20000, &metrics)
	set(args, "descender", &f.desc, -20000, 0, &metrics)
	set(args, "cap_height", &f.cap_height, 0, 20000, &metrics)
	set(args, "x_height", &f.x_height, 0, 20000, &metrics)
	lg := false
	set(args, "line_gap", &f.line_gap, 0, 20000, &lg)
	if v, ok := args["remove_overlap"].(json.Boolean); ok do f.remove_overlap = bool(v)
	f.ver += 1
	d.modified = true
	if metrics do font_metrics_changed(d)
	mcp_doc_summary(r)
}

@(private = "file")
preview_text :: proc(args: json.Object, r: ^Mcp_Result) {
	d := font_doc_check(r)
	if d == nil do return
	f := d.font
	s, _ := mcp_arg_str(args, "text")
	if s == "" do s = "Hamburgefonstiv 0123"
	size := clamp(mcp_arg_int(args, "size", 96), 8, 1000)
	em := f32(f.asc - f.desc)
	k := f32(size) / max(f32(f.upm), 1)
	lines := strings.split_lines(s, context.temp_allocator)
	line_h := (em + f32(f.line_gap)) * k
	width: f32 = 0
	for l in lines {
		x: f32 = 0
		for ch in l {
			gi := glyph_find(f, json.String(fmt.tprintf("%c", ch)))
			x += gi >= 0 ? f.glyphs[gi].advance * k : f32(f.upm) * 0.4 * k
		}
		width = max(width, x)
	}
	pad := f32(size) / 8
	w, h := int(width + pad * 2) + 1, int(line_h * f32(len(lines)) + pad * 2) + 1
	if w * h > 4096 * 4096 {
		mcp_fail(r, "that preview would be too large: use a smaller size or less text")
		return
	}
	pix := make([]Color, w * h, context.temp_allocator)
	for &c in pix do c = WHITE
	rs: Raster
	raster_init(&rs, w, h)
	defer raster_free(&rs)
	ink := paint_solid({20, 20, 28, 255})
	missing := make([dynamic]rune, context.temp_allocator)
	for l, li in lines {
		x := pad
		by := pad + f32(li) * line_h + f32(f.asc) * k
		for ch in l {
			gi := glyph_find(f, json.String(fmt.tprintf("%c", ch)))
			if gi < 0 {
				if ch != ' ' do append(&missing, ch)
				x += f32(f.upm) * 0.4 * k
				continue
			}
			g := &f.glyphs[gi]
			draw_segs(&rs, pix, g.segs[:], Mat{k, 0, 0, -k, x, by}, &ink, .Non_Zero, 1)
			x += g.advance * k
		}
	}
	mcp_png(r, encode_png(pix, w, h))
	if len(missing) > 0 do mcp_textf(r, "No glyph for: %s (left as gaps).", utf8_string(missing[:]))
}

@(private = "file")
utf8_string :: proc(rs: []rune) -> string {
	sb := strings.builder_make(context.temp_allocator)
	for c in rs do strings.write_rune(&sb, c)
	return strings.to_string(sb)
}

// ---------------------------------------------------------------------------
// Tools
// ---------------------------------------------------------------------------

mcp_app_tools :: proc(out: ^[dynamic]Mcp_Tool) {
	append(out, ..[]Mcp_Tool {
		{
			name = "add_shape",
			title = "Add a shape",
			help = "Adds a rectangle (rounded with corner_radius), ellipse or circle, regular polygon, star, line or polyline in front of everything, selects it, as one undo step. Style parts left out take the style for new shapes (document_info's new_shape_style).",
			schema = `{"type":"object","properties":{
"shape":{"type":"string","enum":["rect","ellipse","circle","polygon","star","line","polyline"]},
"x":{"type":"number","description":"rect: left edge"},"y":{"type":"number","description":"rect: top edge"},
"width":{"type":"number"},"height":{"type":"number","description":"rect: default = width"},"corner_radius":{"type":"number"},
"cx":{"type":"number","description":"ellipse, circle, polygon, star: center"},"cy":{"type":"number"},
"r":{"type":"number","description":"circle radius; polygon / star: center to each point"},"rx":{"type":"number"},"ry":{"type":"number"},
"sides":{"type":"integer","description":"polygon corners or star points (default 5)"},"inner":{"type":"number","description":"star: inner radius as a fraction of r (default 0.5)"},"rotation":{"type":"number","description":"polygon / star: degrees clockwise; the first point is straight up"},
"x1":{"type":"number"},"y1":{"type":"number"},"x2":{"type":"number"},"y2":{"type":"number"},
"points":{"type":"array","description":"polyline: [[x, y], ...]"},"closed":{"type":"boolean","description":"polyline: close it into a polygon (filled)"},
"name":{"type":"string"},` + STYLE_PROPS + `},"required":["shape"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, args, add_shape)},
		},
		{
			name = "add_path",
			title = "Add a path",
			help = "Adds a path from SVG path data (M L H V C S Q T A Z, absolute or relative) in document units, in front of everything, and selects it, as one undo step. An open path gets no fill unless one is given.",
			schema = `{"type":"object","properties":{"d":{"type":"string","description":"SVG path data, e.g. \"M10 10 C 40 0, 60 0, 90 10 L 50 90 Z\"."},"name":{"type":"string"},` + STYLE_PROPS + `},"required":["d"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, args, add_path)},
		},
		{
			name = "add_text",
			title = "Add text",
			help = "Adds a text object (editable later; update_object changes its text) and selects it. y is the baseline of the first line. The reply gives the text's bounds.",
			schema = `{"type":"object","properties":{"text":{"type":"string","description":"\n starts a new line."},"x":{"type":"number"},"y":{"type":"number","description":"Baseline of the first line."},"size":{"type":"number","description":"Font size in document units (default 32)."},"font":{"type":"string","description":"A font from list_fonts (default Alice)."},"align":{"type":"string","enum":["left","center","right"],"description":"Where x is: the left edge (default), the middle or the right edge."},"name":{"type":"string"},` + STYLE_PROPS + `},"required":["text","x","y"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, args, add_text)},
		},
		{
			name = "import_svg",
			title = "Import SVG",
			help = "Adds SVG markup to the drawing as objects (paths, shapes, groups, text, gradients, transforms), selected, as one undo step. Give a whole <svg> document or just elements; elements alone are in document units.",
			schema = `{"type":"object","properties":{"svg":{"type":"string","description":"An <svg> document, or elements like <circle cx=\"50\" cy=\"50\" r=\"40\" fill=\"red\"/>."}},"required":["svg"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, args, import_svg)},
		},
		{
			name = "get_svg",
			title = "Get SVG",
			help = "The drawing (or some objects, with ids) as SVG text: exact geometry, styles and transforms. Nothing changes.",
			schema = `{"type":"object","properties":{"ids":{"type":"array","items":{"type":"integer"},"description":"Only these objects, placed where they are on the page."},"precision":{"type":"integer","minimum":0,"maximum":6,"description":"Decimals (default 3)."}}}`,
			read_only = true,
			call = get_svg,
		},
		{
			name = "select_objects",
			title = "Select objects",
			help = "Selects objects, which operations (run_operations) then work on. By ids (document_info, any depth), names, top level indices (0 is the backmost), type, or all; add keeps what was selected. Not an undo step.",
			schema = `{"type":"object","properties":{"ids":{"type":"array","items":{"type":"integer"}},"names":{"type":"array","items":{"type":"string"}},"indices":{"type":"array","items":{"type":"integer"}},"type":{"type":"string","enum":["path","rect","ellipse","text","group"]},"all":{"type":"boolean"},"none":{"type":"boolean","description":"Deselect everything."},"add":{"type":"boolean"}}}`,
			call = select_objects,
		},
		{
			name = "set_style",
			title = "Set style",
			help = "Sets the fill, stroke and other style of the selected objects (or those in ids), inside groups too, as one undo step. With nothing selected, it sets the style new shapes get.",
			schema = `{"type":"object","properties":{"ids":{"type":"array","items":{"type":"integer"},"description":"Select these first."},"name":{"type":"string","description":"Rename the objects too."},` + STYLE_PROPS + `}}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, args, set_style)},
		},
		{
			name = "transform_objects",
			title = "Transform objects",
			help = "Moves, scales, resizes, skews and rotates the selected objects (or those in ids) as one undo step, in this order: size, scale, skew, rotate, move, move_to. Strokes scale with the objects.",
			schema = `{"type":"object","properties":{"ids":{"type":"array","items":{"type":"integer"},"description":"Select these first."},
"size":{"type":"array","items":{"type":"number"},"description":"[width, height] of the selection's box; 0 for one keeps the proportions. Anchor default top-left."},
"scale":{"description":"A factor (1 keeps the size) or [sx, sy]; negative flips. Anchor default center."},
"skew":{"type":"array","items":{"type":"number"},"description":"[x_degrees, y_degrees]."},
"rotate":{"type":"number","description":"Degrees clockwise, around the anchor (default center)."},
"move":{"type":"array","items":{"type":"number"},"description":"[dx, dy]."},
"move_to":{"type":"array","items":{"type":"number"},"description":"[x, y]: where the anchor point of the selection's box goes (anchor default top-left)."},
"anchor":{"description":"top-left, top, top-right, left, center, right, bottom-left, bottom, bottom-right, or a point [x, y] (not for move_to)."}}}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, args, transform_objects)},
		},
		{
			name = "update_object",
			title = "Update an object",
			help = "Changes one object by id, as one undo step: its text, font and size (text objects), its outline (d: SVG path data in document units; it becomes a path), visibility, lock, name and style.",
			schema = `{"type":"object","properties":{"id":{"type":"integer"},"text":{"type":"string"},"font":{"type":"string"},"size":{"type":"number"},"d":{"type":"string"},"visible":{"type":"boolean"},"locked":{"type":"boolean"},"name":{"type":"string"},` + STYLE_PROPS + `},"required":["id"]}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {mcp_edit(r, args, update_object)},
		},
		{
			name = "list_fonts",
			title = "List fonts",
			help = "The fonts text can use: the two that come with the app (Alice, Jersey 10) and those installed on this computer.",
			schema = `{"type":"object","properties":{"search":{"type":"string"}}}`,
			read_only = true,
			call = proc(args: json.Object, r: ^Mcp_Result) {
				fonts_scan()
				q, _ := mcp_arg_str(args, "search")
				low := strings.to_lower(q, context.temp_allocator)
				sb := strings.builder_make(context.temp_allocator)
				n := 0
				for f in ufonts {
					if low != "" && !strings.contains(strings.to_lower(f.name, context.temp_allocator), low) do continue
					if n > 0 do strings.write_string(&sb, ", ")
					strings.write_string(&sb, f.name)
					n += 1
				}
				mcp_text(r, n > 0 ? strings.to_string(sb) : "No font matches.")
			},
		},
		{
			name = "new_font",
			title = "New font",
			help = "Opens a new font document with .notdef, space and A-Z (no outlines yet), and makes it active.",
			schema = `{"type":"object","properties":{"family":{"type":"string"}}}`,
			call = proc(args: json.Object, r: ^Mcp_Result) {
				f := font_new_blank()
				if s, ok := mcp_arg_str(args, "family"); ok && s != "" do name_set(&f.family, s)
				d := font_edit_doc(f, name_str(&f.family))
				d.modified = false
				add_doc(d)
				mcp_doc_summary(r)
			},
		},
		{
			name = "list_glyphs",
			title = "List glyphs",
			help = "The font's glyphs: index, name, character, advance width and outline bounds (font units, y up).",
			schema = `{"type":"object","properties":{"search":{"type":"string","description":"A name, a character or a hex code."}}}`,
			read_only = true,
			call = list_glyphs,
		},
		{
			name = "select_glyph",
			title = "Edit another glyph",
			help = "Makes a glyph the one shown and edited (its objects become the document's objects). Each glyph keeps its own undo history.",
			schema = `{"type":"object","properties":{"glyph":{"description":"An index, one character, \"U+0041\" or a glyph name."}},"required":["glyph"]}`,
			call = select_glyph,
		},
		{
			name = "get_glyph",
			title = "Get a glyph's outline",
			help = "A glyph's outline as SVG path data in font units (y up from the baseline), with its advance and bounds.",
			schema = `{"type":"object","properties":{"glyph":{"description":"Default: the current glyph."},"precision":{"type":"integer","minimum":0,"maximum":6}}}`,
			read_only = true,
			call = get_glyph,
		},
		{
			name = "set_glyph",
			title = "Set a glyph",
			help = "Goes to a glyph and sets its outline from SVG path data in font units (y up from the baseline; outer contours clockwise, holes counter-clockwise, or run cmd.Font_Fix_Direction), and/or its advance width, name and unicode. The outline is one undo step of that glyph.",
			schema = `{"type":"object","properties":{"glyph":{"description":"An index, one character, \"U+0041\" or a glyph name. Default: the current glyph."},"d":{"type":"string","description":"The outline. Empty clears it."},"y_down":{"type":"boolean","description":"d is in the canvas's units (y down from the ascender) instead."},"advance":{"type":"number"},"name":{"type":"string"},"unicode":{"type":"string","description":"Hex, like \"0041\"; empty: none."}}}`,
			call = set_glyph,
		},
		{
			name = "add_glyphs",
			title = "Add glyphs",
			help = "Adds an empty glyph for each character the font doesn't have yet.",
			schema = `{"type":"object","properties":{"chars":{"type":"string"}},"required":["chars"]}`,
			call = add_glyphs,
		},
		{
			name = "set_font_info",
			title = "Set font info",
			help = "Sets the font's names and metrics (font units). Changing the ascender moves the canvas with it, so outlines keep their place in font units.",
			schema = `{"type":"object","properties":{"family":{"type":"string"},"style":{"type":"string"},"ascender":{"type":"integer"},"descender":{"type":"integer","description":"Negative."},"cap_height":{"type":"integer"},"x_height":{"type":"integer"},"line_gap":{"type":"integer"},"remove_overlap":{"type":"boolean","description":"Merge overlapping contours when exporting."}}}`,
			call = set_font_info,
		},
		{
			name = "preview_text",
			title = "Preview text in the font",
			help = "A PNG of text set in the font being edited, black on white.",
			schema = `{"type":"object","properties":{"text":{"type":"string","description":"\n starts a new line."},"size":{"type":"integer","minimum":8,"maximum":1000,"description":"Pixels per em (default 96)."}}}`,
			read_only = true,
			call = preview_text,
		},
	})
}
