package pangolin

import "core:fmt"
import "core:strings"

// Tests of the macro nodes (the operations the MCP server offers) and of the history a running macro holds.

macros_selftest :: proc(t: ^Test_Run) {
	saved_doc := doc
	saved_fill, saved_stroke, saved_sw := cur_fill, cur_stroke, cur_sw
	defer {
		doc = saved_doc
		cur_fill, cur_stroke, cur_sw = saved_fill, saved_stroke, saved_sw
	}

	// every command is a node, stands in for one with settings, or is left out on purpose
	{
		missing := make([dynamic]string, context.temp_allocator)
		for c in Cmd {
			if c == .None || (c >= .Ws_First && c <= .Ws_Last) || (c >= .Recent_First && c <= .Recent_Last) do continue
			_, covered := macro_cmd_id(c)
			for x in MACRO_CMD_NODES do if x.cmd == c do covered = true
			for x in MACRO_CMD_EXCLUDED do if x == c do covered = true
			if !covered do append(&missing, fmt.tprintf("%v", c))
		}
		check(t, len(missing) == 0, fmt.tprintf("every command is a macro node or left out on purpose (missing: %v)", missing[:]))
		ids := make(map[string]bool, 64, context.temp_allocator)
		dup := ""
		for &d in macro_catalogue() {
			if ids[d.id] do dup = d.id
			ids[d.id] = true
		}
		for x in MACRO_CMD_NODES do check(t, ids[x.id], fmt.tprintf("%s, standing in for %v, is in the catalogue", x.id, x.cmd))
		check(t, dup == "", fmt.tprintf("node ids are unique (%s)", dup))
	}

	// a held history keeps no step of its own and drops none
	{
		d := doc_new(.Svg, "hold", 100, 100)
		defer doc_free(d)
		history_push(d)
		d.history_hold += 1
		history_push(d)
		history_discard(d)
		history_revert(d)
		check(t, len(d.undo) == 1, "while a macro holds the history, pushes, discards and reverts leave it alone")
		d.history_hold -= 1
		history_discard(d)
		check(t, len(d.undo) == 0, "released, a discard drops the last step")
	}

	d := doc_new(.Svg, "macros", 200, 100)
	defer doc_free(d)
	doc = d
	run :: proc(steps: ..[]string) -> (ok: bool, msg: string) {
		m := macro_new("Test")
		defer macro_free(m)
		prev := macro_start(m)
		for s, i in steps {
			n := macro_add_node(m, s[0], f32(i + 1) * 200, 0)
			for k := 1; k + 1 < len(s); k += 2 do macro_set_arg(m, n, s[k], s[k + 1])
			macro_link(m, prev, n.id)
			prev = n.id
		}
		ok, msg, _ = macro_run(m)
		return
	}
	// drawing and styling: one undo step
	ok, msg := run({"shape.Rect", "x", "10", "y", "10", "w", "40", "h", "20", "name", "A"}, {"shape.Ellipse", "cx", "120", "cy", "50", "rx", "30", "name", "B"},
		{"object.Pick", "which", "all"}, {"style.Fill", "color", "#ff0000"}, {"object.Move", "dx", "5", "dy", "0"})
	check(t, ok, fmt.tprintf("a macro draws, selects, styles and moves (%s)", msg))
	kids := d.root.children[:]
	check(t, len(kids) == 2 && len(d.undo) == 1 && d.history_hold == 0, "a macro is one undo step")
	if len(kids) == 2 {
		b := node_doc_bounds(d, kids[0])
		check(t, near(b.x0, 15) && near(b.x1, 55) && kids[0].fill.color == Color{255, 0, 0, 255} && kids[1].fill.color == Color{255, 0, 0, 255}, "the shapes are where and how the macro made them")
		check(t, near(node_doc_bounds(d, kids[1]).y0, 20), "a circle takes its radius both ways")
	}
	history_undo(d)
	check(t, len(d.root.children) == 0, "one undo takes the whole macro back")
	history_redo(d)
	check(t, len(d.root.children) == 2, "redo brings it back")

	// a failing step puts the document and the selection back and says why
	{
		undo0 := len(d.undo)
		clear(&d.sel)
		append(&d.sel, d.root.children[1].uid)
		d.modified = false
		fok, fmsg := run({"shape.Rect"}, {"cmd.Select_All"}, {"object.Pick", "which", "name", "name", "nothing like it"})
		check(t, !fok && strings.contains(fmsg, "nothing like it"), "a failing step stops the macro and says why")
		check(t, len(d.root.children) == 2 && len(d.undo) == undo0 && len(d.sel) == 1 && d.sel[0] == d.root.children[1].uid && !d.modified, "a failed macro leaves the drawing, its selection and its history as they were")
		// only the selection changes: no undo step
		sok, _ := run({"cmd.Select_All"})
		check(t, sok && len(d.sel) == 2 && len(d.undo) == undo0, "selecting alone adds no undo step")
		bok, bmsg := run({"cmd.Deselect"}, {"cmd.Union"})
		check(t, !bok && strings.contains(bmsg, "two or more"), "an operation without the selection it needs fails")
	}

	// the Document wire splits: the second branch's changes are put back
	{
		m := macro_new("Split")
		defer macro_free(m)
		a := macro_add_node(m, "object.Pick", 200, 0)
		macro_set_arg(m, a, "which", "all")
		b1 := macro_add_node(m, "object.Move", 400, 0)
		macro_set_arg(m, b1, "dx", "100")
		b2 := macro_add_node(m, "cmd.Delete", 400, 100)
		macro_link(m, macro_start(m), a.id)
		macro_link(m, a.id, b1.id)
		macro_link(m, a.id, b2.id)
		x0 := node_doc_bounds(d, d.root.children[0]).x0
		sok, smsg, _ := macro_run(m)
		check(t, sok, fmt.tprintf("a split macro runs (%s)", smsg))
		check(t, len(d.root.children) == 2 && near(node_doc_bounds(d, d.root.children[0]).x0, x0 + 100), "the main branch keeps its changes, a side branch's are put back")
	}

	// page and frames
	{
		pok, _ := run({"image.Canvas_Size", "width", "300", "height", "200", "anchor", "center"}, {"cmd.Frame_Dup"}, {"frame.Duration", "ms", "250", "all", "1"})
		check(t, pok && d.w == 300 && d.h == 200 && len(d.frames) == 2, "the page grows and a frame is added")
		check(t, near(node_doc_bounds(d, frame_root(d, 0).children[0]).x0, 115 + 50), "objects move with the anchor")
		history_undo(d)
		check(t, d.w == 200 && len(d.frames) == 1, "one undo takes back the page and the frame")
	}

	// a font: the macro's snapshot holds every frame, and a metrics change moves it too
	{
		f := font_new_blank()
		fd := font_edit_doc(f, "font")
		defer doc_free(fd)
		doc = fd
		fok, fmsg := run({"style.Stroke", "paint", "none"}, {"shape.Rect", "x", "100", "y", "100", "w", "200", "h", "300"}, {"font.Advance", "width", "500"})
		check(t, fok, fmt.tprintf("a macro draws a glyph (%s)", fmsg))
		g := font_cur(fd)
		b := path_bounds(g.segs[:])
		check(t, near(b.x0, 100) && near(b.y1, f32(f.asc) - 100) && g.advance == 500, "the glyph outline follows the drawing")
		f.asc += 50
		font_metrics_changed(fd)
		check(t, len(fd.undo) == 1 && fd.undo[0].structure, "a metrics change copes with a macro's undo step")
		history_undo(fd)
		font_sync(fd)
		check(t, len(font_cur(fd).segs) == 0, "undo takes the glyph's outline back")
		bad, _ := run({"font.Advance", "width", "900"}, {"object.Pick", "which", "number", "number", "7"})
		check(t, !bad && font_cur(fd).advance == 500, "a failed macro puts the advance width back")
	}
}
