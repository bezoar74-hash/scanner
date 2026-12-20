/*
 * Copyright (C) 2009-2015 Canonical Ltd.
 * Author: Robert Ancell <robert.ancell@canonical.com>
 *
 * This program is free software: you can redistribute it and/or modify it under
 * the terms of the GNU General Public License as published by the Free Software
 * Foundation, either version 3 of the License, or (at your option) any later
 * version. See http://www.gnu.org/copyleft/gpl.html the full text of the
 * license.
 */

// FIXME: When scrolling, copy existing render sideways?
// FIXME: Only render pages that change and only the part that changed

public class BookView : Gtk.Box
{
    /* Book being rendered */
    public Book book { get; private set; }
    private HashTable<Page, PageView> page_data;

    /* True if the view needs to be laid out again */
    private bool need_layout;
    private bool laying_out;
    private double anchor_x = 0.5;
    private double anchor_y = 0.5;
    private bool pending_center;
    private double pan_x;
    private double pan_y;
    private bool dragging;
    private Gtk.DrawingArea horizontal_bar;
    private Gtk.DrawingArea vertical_bar;

    private Gtk.DrawingArea make_bar (Gtk.Adjustment adj, bool horizontal)
    {
        var bar = new Gtk.DrawingArea ();
        bar.set_size_request (horizontal ? 48 : 20, horizontal ? 20 : 48);
        bar.set_cursor_from_name (horizontal ? "ew-resize" : "ns-resize");
        bar.tooltip_text = horizontal ? "Прокрутить по горизонтали" : "Прокрутить по вертикали";
        double length = 0, pos = 0, travel = 0, origin = 0;
        var drag = new Gtk.GestureDrag ();
        bar.set_draw_func ((area, cr, w, h) => {
            double span = (horizontal ? w : h) - 6;
            length = double.min (span, double.max (40, span * adj.page_size / double.max (1, adj.upper)));
            travel = span - length;
            pos = 3 + travel * adj.value / double.max (1, adj.upper - adj.page_size);
            cr.set_source_rgba (0.50, 0.55, 0.62, 0.22);
            cr.paint ();
            if (!horizontal) { cr.translate (w, 0); cr.rotate (Math.PI / 2); }
            cr.set_line_cap (Cairo.LineCap.ROUND);
            cr.set_line_width (14);
            cr.set_source_rgb (0.15, 0.43, 0.82);
            cr.move_to (pos + 7, 10);
            cr.line_to (pos + length - 7, 10);
            cr.stroke ();
        });
        adj.changed.connect (bar.queue_draw);
        adj.value_changed.connect (bar.queue_draw);
        drag.drag_begin.connect ((x, y) => {
            double at = horizontal ? x : y;
            if (travel > 0 && (at < pos || at > pos + length))
                adj.value = (at - 3 - length / 2) * (adj.upper - adj.page_size) / travel;
            origin = adj.value;
        });
        drag.drag_update.connect ((dx, dy) => {
            if (travel > 0)
                adj.value = origin + (horizontal ? dx : dy) * (adj.upper - adj.page_size) / travel;
        });
        bar.add_controller (drag);
        return bar;
    }

    private void update_bars ()
    {
        horizontal_bar.visible = vertical_bar.visible = zoom > 1 && selected_page_view != null;
    }

    private void remember_center ()
    {
        if (pending_center || selected_page_view == null) return;
        var page = selected_page_view;
        var h = scrolled_window.hadjustment;
        var v = scrolled_window.vadjustment;
        anchor_x = h.upper > h.page_size ? (h.value + h.page_size / 2 - page.x_offset) / page.width : 0.5;
        anchor_y = v.upper > v.page_size ? (v.value + v.page_size / 2 - page.y_offset) / page.height : 0.5;
        pending_center = true;
    }

    private double zoom = 1.0;
    public void change_zoom (double factor)
    {
        remember_center ();
        zoom = (zoom * factor).clamp (1.0, 4.0);
        update_bars ();
        need_layout = true;
        redraw ();
    }
    public void fit_page ()
    {
        pending_center = true;
        anchor_x = anchor_y = 0.5;
        zoom = 1.0;
        update_bars ();
        need_layout = true;
        redraw ();
    }
    
    /* Currently selected page */
    private PageView? selected_page_view = null;
    public Page? selected_page
    {
        get
        {
            if (selected_page_view != null)
                return selected_page_view.page;
            else
                return null;
        }
        set
        {
            if (selected_page == value)
                return;

            if (value != null)
                select_page_view (page_data.lookup (value));
            else
                select_page_view (null);
        }
    }

    /* Widget being rendered to */
    private Gtk.ScrolledWindow scrolled_window;
    private Gtk.DrawingArea drawing_area;

    private new string cursor;

    private Gtk.EventControllerMotion motion_controller;
    private Gtk.EventControllerScroll cursor_scroll_controller;
    private Gtk.EventControllerKey key_controller;
    private Gtk.GestureClick primary_click_gesture;
    private Gtk.GestureDrag pan;
    private Gtk.EventControllerFocus focus_controller;


    public signal void page_selected (Page? page);
    public signal void show_page (Page page);
    public signal void show_menu (Gtk.Widget from, double x, double y);

    public int x_offset
    {
        get { return (int) scrolled_window.get_hadjustment ().get_value (); }
        set { scrolled_window.get_hadjustment ().set_value ((double) value); }
    }

    public BookView (Book book)
    {
        GLib.Object (orientation: Gtk.Orientation.VERTICAL);
        this.book = book;

        /* Load existing pages */
        for (var i = 0; i < book.n_pages; i++)
        {
            Page page = book.get_page (i);
            add_cb (book, page);
        }

        selected_page = book.get_page (0);

        /* Watch for new pages */
        book.page_added.connect (add_cb);
        book.page_removed.connect (remove_cb);
        book.reordered.connect (reorder_cb);
        book.cleared.connect (clear_cb);

        need_layout = true;
        page_data = new HashTable<Page, PageView> (direct_hash, direct_equal);
        cursor = "default";

        drawing_area = new Gtk.DrawingArea ();
        drawing_area.set_size_request (200, 100);
        drawing_area.can_focus = true;
        drawing_area.focusable = true;
        drawing_area.vexpand = true;
        drawing_area.set_draw_func(draw_cb);

        // Separate bars keep both axes accessible regardless of overlay settings.
        scrolled_window = new Gtk.ScrolledWindow();
        scrolled_window.set_policy(Gtk.PolicyType.EXTERNAL, Gtk.PolicyType.EXTERNAL);
        scrolled_window.overlay_scrolling = false;
        scrolled_window.set_child(drawing_area);
        ((Gtk.Viewport) scrolled_window.child).scroll_to_focus = false;
        scrolled_window.hexpand = true;
        scrolled_window.vexpand = true;

        var grid = new Gtk.Grid ();
        horizontal_bar = make_bar (scrolled_window.hadjustment, true);
        vertical_bar = make_bar (scrolled_window.vadjustment, false);
        grid.attach (scrolled_window, 0, 0);
        grid.attach (vertical_bar, 1, 0);
        grid.attach (horizontal_bar, 0, 1);
        append (grid);
        update_bars ();

        drawing_area.resize.connect (drawing_area_resize_cb);

        motion_controller = new Gtk.EventControllerMotion ();
        motion_controller.motion.connect (motion_cb);
        drawing_area.add_controller(motion_controller);

        cursor_scroll_controller = new Gtk.EventControllerScroll (
            Gtk.EventControllerScrollFlags.BOTH_AXES
                | Gtk.EventControllerScrollFlags.DISCRETE
        );
        cursor_scroll_controller.scroll.connect (cursor_scroll_cb);
        drawing_area.add_controller(cursor_scroll_controller);

        key_controller = new Gtk.EventControllerKey ();
        key_controller.key_pressed.connect (key_cb);
        drawing_area.add_controller(key_controller);

        primary_click_gesture = new Gtk.GestureClick (); 
        primary_click_gesture.button = Gdk.BUTTON_PRIMARY;
        primary_click_gesture.pressed.connect (primary_pressed_cb);
        primary_click_gesture.released.connect (primary_released_cb);
        drawing_area.add_controller(primary_click_gesture);

        // Track the fixed viewport: the drawing area moves during a drag.
        pan = new Gtk.GestureDrag ();
        pan.button = 0;
        pan.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        pan.drag_begin.connect (pan_begin);
        pan.drag_update.connect (pan_update);
        pan.drag_end.connect (pan_end);
        scrolled_window.add_controller (pan);
        scrolled_window.hadjustment.notify["page-size"].connect (drawing_area_resize_cb);
        scrolled_window.vadjustment.notify["page-size"].connect (drawing_area_resize_cb);

        focus_controller = new Gtk.EventControllerFocus ();
        focus_controller.enter.connect_after (focus_cb);
        focus_controller.leave.connect_after (focus_cb);
        drawing_area.add_controller(focus_controller);

        scrolled_window.get_hadjustment ().value_changed.connect (scroll_cb);

        drawing_area.visible = true;
    }

    ~BookView ()
    {
        book.page_added.disconnect (add_cb);
        book.page_removed.disconnect (remove_cb);
        book.reordered.disconnect (reorder_cb);
        book.cleared.disconnect (clear_cb);
        drawing_area.resize.disconnect (drawing_area_resize_cb);
        motion_controller.motion.disconnect (motion_cb);
        cursor_scroll_controller.scroll.disconnect (cursor_scroll_cb);
        key_controller.key_pressed.disconnect (key_cb);
        primary_click_gesture.pressed.disconnect (primary_pressed_cb);
        primary_click_gesture.released.disconnect (primary_released_cb);
        focus_controller.enter.disconnect (focus_cb);
        focus_controller.leave.disconnect (focus_cb);
        scrolled_window.get_hadjustment ().value_changed.disconnect (scroll_cb);
    }

    private PageView get_nth_page (int n)
    {
        Page page = book.get_page (n);
        return page_data.lookup (page);
    }

    private PageView get_next_page (PageView page)
    {
        for (var i = 0; ; i++)
        {
            var p = book.get_page (i);
            if (p == null)
                break;
            if (p == page.page)
            {
                p = book.get_page (i + 1);
                if (p != null)
                    return page_data.lookup (p);
            }
        }

        return page;
    }

    private PageView get_prev_page (PageView page)
    {
        var prev_page = page;
        for (var i = 0; ; i++)
        {
            var p = book.get_page (i);
            if (p == null)
                break;
            if (p == page.page)
                return prev_page;
            prev_page = page_data.lookup (p);
        }

        return page;
    }

    private void page_view_changed_cb (PageView page)
    {
        redraw ();
    }

    private void page_view_size_changed_cb (PageView page)
    {
        need_layout = true;
        redraw ();
    }

    private void add_cb (Book book, Page page)
    {
        var page_view = new PageView (page);
        page_view.changed.connect (page_view_changed_cb);
        page_view.size_changed.connect (page_view_size_changed_cb);
        page_data.insert (page, page_view);
        need_layout = true;
        redraw ();
    }

    private void set_selected_page_view (PageView? page)
    {
        /* Deselect existing page if changed */
        if (selected_page_view != null && page != selected_page_view)
            selected_page_view.selected = true;

        selected_page_view = page;
        if (horizontal_bar != null) update_bars ();
        need_layout = true;
        redraw();
        if (selected_page_view == null)
            return;

        /* Select new page if widget has focus */
        if (!drawing_area.has_focus)
            selected_page_view.selected = false;
        else
            selected_page_view.selected = true;
    }

    private void select_page_view (PageView? page)
    {
        Page? p = null;

        if (selected_page_view == page)
            return;

        set_selected_page_view (page);

        anchor_x = anchor_y = 0.5;
        pending_center = true;

        if (page != null)
            p = page.page;
        page_selected (p);
    }

    private void remove_cb (Book book, Page page)
    {
        PageView new_selection = selected_page_view;

        /* Select previous page or next if removing the selected page */
        if (page == selected_page)
        {
            new_selection = get_prev_page (selected_page_view);
            if (new_selection == selected_page_view)
                new_selection = get_next_page (selected_page_view);
            selected_page_view = null;
        }

        var page_view = page_data.lookup (page);
        page_view.changed.disconnect (page_view_changed_cb);
        page_view.size_changed.disconnect (page_view_size_changed_cb);
        page_data.remove (page);

        select_page_view (new_selection);

        need_layout = true;
        redraw ();
    }

    private void reorder_cb (Book book)
    {
        need_layout = true;
        redraw ();
    }

    private void clear_cb (Book book)
    {
        page_data.remove_all ();
        selected_page_view = null;
        update_bars ();
        page_selected (null);
        need_layout = true;
        redraw ();
    }

    public void drawing_area_resize_cb ()
    {
        need_layout = true;
        redraw ();
    }

    private void layout ()
    {
        if (!need_layout) return;
        var page = selected_page_view;
        int width = scrolled_window.get_width ();
        int height = scrolled_window.get_height ();
        if (width <= 24 || height <= 24) return;
        laying_out = true;
        if (page == null || page.page.width <= 0 || page.page.height <= 0)
            drawing_area.set_size_request (1, 1);
        else
        {
            double scale = double.min ((width - 24.0) / page.page.width,
                                       (height - 24.0) / page.page.height);
            page.width = int.max (1, (int) (page.page.width * scale * zoom));
            int canvas_width = page.width + 16;
            int canvas_height = page.height + 16;
            if (zoom > 1)
            {
                // Leave room to drag a narrow portrait or landscape page in either direction.
                canvas_width = int.max (canvas_width, width + int.min (page.width, width / 2));
                canvas_height = int.max (canvas_height, height + int.min (page.height, height / 2));
            }
            drawing_area.set_size_request (canvas_width, canvas_height);
            page.x_offset = int.max (8, (drawing_area.get_width () - page.width) / 2);
            page.y_offset = int.max (8, (drawing_area.get_height () - page.height) / 2);
            var h = scrolled_window.hadjustment;
            var v = scrolled_window.vadjustment;
            if (pending_center && h.page_size > 0 && v.page_size > 0 &&
                h.upper == double.max (canvas_width, h.page_size) &&
                v.upper == double.max (canvas_height, v.page_size))
            {
                h.value = page.x_offset + anchor_x * page.width - h.page_size / 2;
                v.value = page.y_offset + anchor_y * page.height - v.page_size / 2;
                pending_center = false;
            }
        }
        need_layout = false;
        laying_out = false;
    }

    public void draw_cb (Gtk.DrawingArea drawing_area, Cairo.Context context, int width, int height)
    {
        layout ();

        var scroll_x = (double) x_offset;
        var scroll_right = scroll_x + scrolled_window.get_allocated_width ();

        var pages = new List<PageView> ();
        if (selected_page_view != null)
            pages.append (selected_page_view);

        var ruler_color = get_style_context ().get_color ();
        Gdk.RGBA ruler_color_selected = {};
        ruler_color_selected.parse("#3584e4");  /* Gnome Blue 3 */

        /* Render each page */
        foreach (var page in pages)
        {
            var left_edge = page.x_offset;
            var right_edge = page.x_offset + page.width;

            /* Page not visible, don't render */
            if (right_edge < scroll_x || left_edge > scroll_right)
                continue;

            context.save ();
            page.render (context, page == selected_page_view ? ruler_color_selected : ruler_color);
            context.restore ();

            if (page.selected)
                drawing_area.get_style_context ().render_focus (context,
                                                                page.x_offset,
                                                                page.y_offset,
                                                                page.width,
                                                                page.height);
        }
    }

    private PageView? get_page_at (int x, int y, out int x_, out int y_)
    {
        x_ = y_ = 0;
        for (var i = 0; i < book.n_pages; i++)
        {
            var page = get_nth_page (i);
            if (page != selected_page_view) continue;
            var left = page.x_offset;
            var right = left + page.width;
            var top = page.y_offset;
            var bottom = top + page.height;
            if (x >= left && x <= right && y >= top && y <= bottom)
            {
                x_ = x - left;
                y_ = y - top;
                return page;
            }
        }

        return null;
    }

    private void primary_pressed_cb (Gtk.GestureClick controler, int n_press, double x, double y)
    {
        button_cb(controler, Gdk.BUTTON_PRIMARY, true, n_press, x, y);
    }

    private void primary_released_cb (Gtk.GestureClick controler, int n_press, double x, double y)
    {
        button_cb(controler, Gdk.BUTTON_PRIMARY, false, n_press, x, y);
    }

    private void pan_begin (double x, double y)
    {
        var h = scrolled_window.hadjustment;
        var v = scrolled_window.vadjustment;
        pan_x = h.value;
        pan_y = v.value;
        dragging = false;
        int px, py;
        if (pan.get_current_button () != Gdk.BUTTON_SECONDARY &&
            (pan.get_current_button () != Gdk.BUTTON_PRIMARY || zoom <= 1 ||
             selected_page_view == null || selected_page_view.page.has_crop))
        {
            pan.set_state (Gtk.EventSequenceState.DENIED);
            return;
        }
        if (zoom > 1 && selected_page_view != null)
            pan.set_state (Gtk.EventSequenceState.CLAIMED);
        else if (x >= h.page_size || y >= v.page_size ||
            get_page_at ((int) (x + pan_x), (int) (y + pan_y), out px, out py) == null)
            pan.set_state (Gtk.EventSequenceState.DENIED);
    }

    private void pan_update (double dx, double dy)
    {
        if (!dragging && dx * dx + dy * dy < 16) return;
        dragging = true;
        set_cursor ("grabbing");
        scrolled_window.hadjustment.value = pan_x - dx;
        scrolled_window.vadjustment.value = pan_y - dy;
    }

    private void pan_end (double dx, double dy)
    {
        double x = 0, y = 0;
        if (pan.get_current_button () == Gdk.BUTTON_SECONDARY && !dragging && pan.get_start_point (out x, out y) && selected_page_view != null)
            show_menu (drawing_area, x + pan_x, y + pan_y);
        dragging = false;
        set_cursor ("default");
    }

    private void button_cb (Gtk.GestureClick controler, int button, bool press, int n_press, double dx, double dy)
    {
        layout ();

        drawing_area.grab_focus ();

        int x = 0, y = 0;
        if (get_page_at ((int) dx, (int) dy, out x, out y) == null && press)
            return;

        if (selected_page_view == null)
            return;

        /* Modify page */
        if (button == Gdk.BUTTON_PRIMARY)
        {
            if (press)
                selected_page_view.button_press (x, y);
            else if (press && n_press == 2)
                show_page (selected_page);
            else if (!press)
                selected_page_view.button_release (x, y);
        }


    }

    private new void set_cursor (string cursor)
    {
        if (this.cursor == cursor)
            return;
        this.cursor = cursor;

        Gdk.Cursor c = new Gdk.Cursor.from_name (cursor, null);
        drawing_area.set_cursor (c);
    }

    private void motion_cb (Gtk.EventControllerMotion controler, double dx, double dy)
    {
        if (dragging) return;
        string cursor = "default";
        
        int event_x = (int) dx;
        int event_y = (int) dy;
        
        var event_state = controler.get_current_event_state();

        /* Dragging */
        if (selected_page_view != null && (event_state & Gdk.ModifierType.BUTTON1_MASK) != 0)
        {
            var x = (int) (event_x - selected_page_view.x_offset);
            var y = (int) (event_y - selected_page_view.y_offset);
            selected_page_view.motion (x, y);
            cursor = selected_page_view.cursor;
        }
        else
        {
            int x, y;
            var over_page = get_page_at ((int) (event_x), (int) event_y, out x, out y);
            if (over_page != null)
            {
                over_page.motion (x, y);
                cursor = over_page.cursor;
            }
        }

        set_cursor (cursor);
    }

    private bool key_cb (Gtk.EventControllerKey controler, uint keyval, uint keycode, Gdk.ModifierType state)
    {
        switch (keyval)
        {
        case Gdk.Key.Home:
            selected_page = book.get_page (0);
            return true;
        case Gdk.Key.Left:
            select_page_view (get_prev_page (selected_page_view));
            return true;
        case Gdk.Key.Right:
            select_page_view (get_next_page (selected_page_view));
            return true;
        case Gdk.Key.End:
            selected_page = book.get_page ((int) book.n_pages - 1);
            return true;

        default:
            return false;
        }
    }

    private void scroll_cb (Gtk.Adjustment adjustment)
    {
        if (!laying_out)
            redraw ();
    }

    private void focus_cb (Gtk.EventControllerFocus controler)
    {
        set_selected_page_view (selected_page_view);
    }

    private bool cursor_scroll_cb (Gtk.EventControllerScroll controller, double dx, double dy)
    {
        if (zoom > 1.0) return false;
        if (dx == 0 && dy == 0) {
            return false;
        }
        else if (dy >= 0 && dx >= 0) {
            // Down and/or right
            select_next_page();
        }
        else if (dy <= 0 && dx <= 0) {
            // Up and/or left
            select_prev_page();
        }
        return true;
    }

    public void redraw ()
    {
        drawing_area.queue_draw ();
    }

    public void select_next_page ()
    {
        select_page_view (get_next_page (selected_page_view));
    }

    public void select_prev_page ()
    {
        select_page_view (get_prev_page (selected_page_view));
    }
}
