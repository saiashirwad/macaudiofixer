///|
/// Pure `UiNative` view for the redesigned single-card event-timeline popover
/// (`events.html` `renderC3`). Built exclusively from portable `UiNative`
/// primitives (`zstack`, `hstack`, `vstack`, `label`, `pressable`, `pan`,
/// `on_hover`) so `ui` remains `supported_targets = "native+js"`.

///|
/// Footer status line matching `footText` in `events.html`.
pub fn footer_text(m : PopoverModel) -> String {
  if m.hovered is Some((ch, uid)) {
    let st = m.world.channel(ch)
    let name = match find_entry(st, uid) {
      Some(e) => e.name
      None => uid
    }
    if st.is_uid_blocked(uid) {
      return "Click to unblock \{name}"
    }
    if st.connected_by_uid(uid) is None {
      return "\{name} is offline · drag to reorder, or down to block"
    }
    let live = active_uid_for(st, st.ranked)
    if live == Some(uid) && st.hold_uid == Some(uid) {
      return "Holding \{name} · click to go back to auto"
    }
    if live == Some(uid) {
      return "\{name} is live · drag to reorder, or down to block"
    }
    return "Click to use \{name} now · drag to reorder"
  }
  if m.world.paused {
    return "Paused · right-click menu bar icon to resume"
  }
  match @core.latest_takeover(m.world.history, m.now_ms) {
    Some(ev) => {
      let target = match ev.channel {
        Input => "mic"
        Output => "output"
      }
      let when = format_clock_time(
        ev.time_ms,
        m.now_ms,
        tz_offset_min=m.tz_offset_min,
      )
      "Kept \{ev.device_name} from taking the \{target} at \{when}"
    }
    None => "Everything is on auto"
  }
}

///|
/// Dashed drop-to-block slot rendered using pure `UiNative` micro-rects inside
/// a `ZStack` (exact match to `stroke-dasharray="3 3"` without ObjC).
fn drop_to_block_slot(
  ch : @core.Channel,
  top_y : Double,
  active : Bool,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let w = 339.0
  let h = 20.0
  let dash_hex = if active { accent_red_soft } else { drop_border_idle }
  let text_hex = if active { accent_red } else { ink_muted }
  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []

  // Top and bottom dashed edges (3pt dash, 3pt gap, symmetric 3pt corner inset).
  let mut x = 3.0
  while x + 3.0 <= w - 3.0 {
    kids.push(
      @UiNative.vstack(
        width=3.0,
        height=1.0,
        class="\{abs_pos(x, 0.0)} bg-[\{dash_hex}]",
        [],
      ),
    )
    kids.push(
      @UiNative.vstack(
        width=3.0,
        height=1.0,
        class="\{abs_pos(x, h - 1.0)} bg-[\{dash_hex}]",
        [],
      ),
    )
    x += 6.0
  }
  // Left and right dashed edges.
  let mut y = 3.0
  while y + 3.0 <= h - 3.0 {
    kids.push(
      @UiNative.vstack(
        width=1.0,
        height=3.0,
        class="\{abs_pos(0.0, y)} bg-[\{dash_hex}]",
        [],
      ),
    )
    kids.push(
      @UiNative.vstack(
        width=1.0,
        height=3.0,
        class="\{abs_pos(w - 1.0, y)} bg-[\{dash_hex}]",
        [],
      ),
    )
    y += 6.0
  }

  if active {
    kids.push(
      placed_box(
        14.0,
        2.0,
        92.0,
        h - 4.0,
        justify=Start,
        extra_class="bg-[\{card_bg}] rounded-[4px]",
        [ink_text("Drop to block", 11.0, text_hex, weight=Medium)],
      ),
    )
  } else {
    kids.push(
      placed_box(0.0, 0.0, w, h, justify=Center, [
        ink_text("Drop to block", 11.0, text_hex, weight=Medium),
      ]),
    )
  }
  @UiNative.zstack(
    width=w,
    height=h,
    class=abs_pos(10.0, top_y + 3.0),
    key="drop-slot-\{ch.key()}",
    testid="drop-to-block-\{ch.key()}",
    kids,
  )
}

///|
fn section_header_nodes(
  world : @core.World,
  ch : @core.Channel,
  sec : SectionLayout,
  active_uid : String?,
  out : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]],
) -> Unit {
  let st = world.channel(ch)
  out.push(
    placed_box(
      name_x,
      sec.head_y + 7.0,
      100.0,
      16.0,
      justify=Start,
      key="head-\{ch.key()}",
      testid="section-header-\{ch.key()}",
      [ink_text(ch.label(), 12.0, ink_tertiary, weight=Medium)],
    ),
  )
  let is_held = match (st.hold_uid, active_uid) {
    (Some(h), Some(a)) => h == a
    _ => false
  }
  if is_held {
    let pill = @UiNative.pressable(
      on_press=ClearHold(ch),
      width=84.0,
      height=19.0,
      testid="back-to-auto-\{ch.key()}",
      [
        @UiNative.hstack(
          width=84.0,
          height=19.0,
          align=Center,
          justify=Center,
          class="bg-[\{amber_pill_bg}] rounded-[9.5px]",
          [ink_text("Back to auto", 11.0, accent_amber, weight=Medium)],
        ),
      ],
    )
    out.push(
      @UiNative.hstack(
        width=84.0,
        height=19.0,
        align=Center,
        justify=Center,
        class=abs_pos(260.0, sec.head_y + 5.5),
        key="hold-pill-\{ch.key()}",
        [pill],
      ),
    )
  }
}

///|
fn time_axis_nodes(
  tl : TimelineLayout,
  axis_y : Double,
  out : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]],
) -> Unit {
  let h = 13.0
  for i in 0..<tl.breaks.length() {
    let b = tl.breaks[i]
    out.push(
      placed_box(
        track_x0 + b.x - 24.0,
        axis_y,
        48.0,
        h,
        justify=Center,
        key="axis-break-\{i}",
        testid="axis-break-\{i}",
        [mono_text("⋯\{b.label}", 9.0, Tertiary, weight=Medium)],
      ),
    )
  }
  for i in 0..<tl.labels.length() {
    let l = tl.labels[i]
    let (left, w, just) = match l.anchor {
      Start => (track_x0 + l.x, 148.0, @UiNative.Justify::Start)
      Middle => (track_x0 + l.x - 32.0, 64.0, @UiNative.Justify::Center)
      End => (track_x0 + l.x - 64.0, 64.0, @UiNative.Justify::End)
    }
    out.push(
      placed_box(
        left,
        axis_y,
        w,
        h,
        justify=just,
        key="axis-label-\{i}",
        testid="axis-label-\{i}",
        [mono_text(l.text, 9.0, Tertiary, weight=Medium)],
      ),
    )
  }
  out.push(
    placed_box(
      track_x1 - 36.0,
      axis_y,
      36.0,
      h,
      justify=End,
      key="axis-now",
      testid="axis-now",
      [mono_text("NOW", 9.0, Tertiary, weight=Medium)],
    ),
  )
}

///|
fn device_row_node(
  m : PopoverModel,
  tl : TimelineLayout,
  ch : @core.Channel,
  entry : @core.RankedEntry,
  row_top : Double,
  mode : RowZone,
  rank_idx : Int32,
  live_uid : String?,
  next_uid : String?,
  card_h : Double,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let st = m.world.channel(ch)
  let is_dragging = match m.drag {
    Some(d) => d.channel == ch && d.uid == entry.uid
    None => false
  }
  let is_hovered = m.hovered == Some((ch, entry.uid))
  let visual_blocked = mode == Block ||
    (match m.drag {
      Some(d) => d.channel == ch && d.uid == entry.uid && d.target_zone == Block
      None => false
    })
  let hh = if visual_blocked { blocked_row_h } else { ranked_row_h }
  let cy = hh * 0.5
  let top = match m.drag {
    Some(d) if d.channel == ch && d.uid == entry.uid =>
      (d.pointer_y - cy).max(top_pad).min(card_h - hh)
    _ => row_top
  }

  let is_connected = st.connected_by_uid(entry.uid) is Some(_)
  let is_live = !visual_blocked && live_uid == Some(entry.uid)
  let is_held = is_live && st.hold_uid == Some(entry.uid)
  let is_next = !visual_blocked && !is_live && next_uid == Some(entry.uid)

  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []

  // Row hover / drag highlight plate.
  if is_dragging || is_hovered {
    let bg = if is_dragging { row_drag_bg } else { row_hover_bg }
    kids.push(
      @UiNative.vstack(
        width=344.0,
        height=hh - 2.0,
        class="\{abs_pos(8.0, 1.0)} bg-[\{bg}] rounded-[7px]",
        [],
      ),
    )
  }

  // History track segments (or steady fallback when no history events exist yet).
  let segs = tl.segments_for(ch, entry.uid)
  let render_segs : Array[TrackSegment] = if m.world.history.is_empty() &&
    is_connected {
    let k : SegmentKind = if is_held {
      Hold
    } else if is_live {
      Live
    } else {
      Connected
    }
    [{ channel: ch, device_uid: entry.uid, x0: 0.0, x1: track_width, kind: k, }]
  } else {
    segs
  }
  for seg in render_segs {
    let sx0 = track_x0 + seg.x0
    let sw = (seg.x1 - seg.x0).max(1.0)
    if visual_blocked || seg.kind == Connected {
      let col = if visual_blocked { track_blocked } else { track_connected }
      kids.push(
        @UiNative.vstack(
          width=sw,
          height=1.0,
          class="\{abs_pos(sx0, cy - 0.5)} bg-[\{col}]",
          [],
        ),
      )
    } else {
      let col = if seg.kind == Hold { accent_amber } else { phosphor }
      kids.push(
        @UiNative.vstack(
          width=sw.max(4.0),
          height=6.0,
          class="\{abs_pos(sx0, cy - 3.0)} bg-[\{col}] rounded-[3px]",
          [],
        ),
      )
    }
  }

  // Takeover attempt markers (red up-triangle on row; ×N badge placed on card
  // canvas so it never needs negative top or risks row clipping).
  let attempts = tl.attempts_for(ch, entry.uid)
  for c in attempts {
    let ax = track_x0 + c.x
    kids.push(
      placed_box(
        ax - 6.0,
        cy - 6.0,
        12.0,
        12.0,
        justify=Center,
        testid="attempt-\{ch.key()}-\{entry.uid}",
        [ink_text("▲", 9.0, accent_red, weight=Medium)],
      ),
    )
  }

  // NOW-edge marker at x = track_x1 (190pt).
  if visual_blocked {
    kids.push(
      placed_box(
        track_x1 - 7.0,
        cy - 7.0,
        14.0,
        14.0,
        justify=Center,
        testid="marker-blocked-\{ch.key()}-\{entry.uid}",
        [ink_text("⊘", 11.0, ink_muted, weight=Regular)],
      ),
    )
  } else if is_live {
    let dot_hex = if is_held { accent_amber } else { phosphor }
    kids.push(
      @UiNative.vstack(
        width=10.0,
        height=10.0,
        class="\{abs_pos(track_x1 - 5.0, cy - 5.0)} bg-[\{dot_hex}] rounded-[5px]",
        testid="marker-live-\{ch.key()}-\{entry.uid}",
        [],
      ),
    )
  } else if is_next {
    kids.push(
      @UiNative.vstack(
        width=9.0,
        height=9.0,
        class="\{abs_pos(track_x1 - 4.5, cy - 4.5)} bg-[\{card_bg}] rounded-[4.5px] border-[1.3px] border-[\{phosphor_ring}]",
        testid="marker-next-\{ch.key()}-\{entry.uid}",
        [],
      ),
    )
  }

  // Device name (x = 206, 13pt Geist, weight 500 if live else 400).
  let name_ink = if visual_blocked {
    ink_tertiary
  } else if is_live {
    ink_primary
  } else if is_connected {
    ink_secondary
  } else {
    ink_muted
  }
  kids.push(
    placed_box(name_x, cy - 8.5, 128.0, 17.0, justify=Start, [
      ink_text(
        truncate_label(entry.name, 17),
        13.0,
        name_ink,
        weight=if is_live { Medium } else { Regular },
        testid="row-name-\{ch.key()}-\{entry.uid}",
      ),
    ]),
  )

  // Right-aligned muted rank number (ranked rows only).
  if !visual_blocked {
    kids.push(
      placed_box(rank_right_x - 22.0, cy - 6.5, 22.0, 13.0, justify=End, [
        mono_text(
          "\{rank_idx + 1}",
          9.0,
          Tertiary,
          weight=Medium,
          testid="row-rank-\{ch.key()}-\{entry.uid}",
        ),
      ]),
    )
  }

  let row_box = @UiNative.zstack(
    width=popover_width,
    height=hh,
    class=abs_pos(0.0, top),
    key="row-\{ch.key()}-\{entry.uid}",
    testid="row-\{ch.key()}-\{entry.uid}",
    kids,
  )
  let with_hover = @UiNative.on_hover(row_box, fn(entered) {
    if entered {
      SetHover(Some((ch, entry.uid)))
    } else {
      SetHover(None)
    }
  })
  let from_idx = match mode {
    Rank => rank_idx
    Block => 0
  }
  @UiNative.pan(
    with_hover,
    threshold=4.0,
    axis=Vertical,
    on_move=fn(g) {
      let py = row_top + cy + g.dy
      let (tz, ti) = drag_target_at_y(m.world, ch, mode, py)
      DragMove({
        channel: ch,
        uid: entry.uid,
        from_zone: mode,
        from_index: from_idx,
        pointer_y: py,
        target_zone: tz,
        target_index: ti,
      })
    },
    on_end=fn(_g) { DragEnd },
    on_cancel=fn(_g) { DragCancel },
  )
}

///|
pub fn popover_view(m : PopoverModel) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let w = m.world
  let lay = compute_layout(w, m.drag, committed=false)
  let tl = timeline_layout(
    w.history,
    m.now_ms,
    track_width,
    tz_offset_min=m.tz_offset_min,
  )

  let (in_ranked, in_blocked) = preview_lists(w, Input, m.drag)
  let (out_ranked, out_blocked) = preview_lists(w, Output, m.drag)
  let in_live = active_uid_for(w.input, in_ranked)
  let out_live = active_uid_for(w.output, out_ranked)
  let in_next = next_fallback_uid(w.input, in_ranked, in_live)
  let out_next = next_fallback_uid(w.output, out_ranked, out_live)

  let children : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []

  // Section headers + optional amber "Back to auto" pills.
  section_header_nodes(w, Input, lay.input, in_live, children)
  section_header_nodes(w, Output, lay.output, out_live, children)

  // Optional dashed "Drop to block" slots while dragging in a section with no blocked rows.
  if lay.input.drop_slot_y is Some(dy) {
    let active = match m.drag {
      Some(d) => d.channel == Input && d.target_zone == Block
      None => false
    }
    children.push(drop_to_block_slot(Input, dy, active))
  }
  if lay.output.drop_slot_y is Some(dy) {
    let active = match m.drag {
      Some(d) => d.channel == Output && d.target_zone == Block
      None => false
    }
    children.push(drop_to_block_slot(Output, dy, active))
  }

  // Empty-section placeholders if a channel has zero known devices.
  if in_ranked.is_empty() &&
    in_blocked.is_empty() &&
    lay.input.drop_slot_y is None {
    children.push(
      placed_box(name_x, lay.input.start_y + 6.0, 130.0, 16.0, justify=Start, [
        ink_text("No inputs", 12.0, ink_muted),
      ]),
    )
  }
  if out_ranked.is_empty() &&
    out_blocked.is_empty() &&
    lay.output.drop_slot_y is None {
    children.push(
      placed_box(name_x, lay.output.start_y + 6.0, 130.0, 16.0, justify=Start, [
        ink_text("No outputs", 12.0, ink_muted),
      ]),
    )
  }

  // Time axis row and footer status line.
  time_axis_nodes(tl, lay.axis_y, children)
  children.push(
    placed_box(
      16.0,
      lay.foot_y,
      popover_width - 32.0,
      16.0,
      justify=Start,
      key="footer-status",
      [
        @UiNative.label(
          truncate_label(footer_text(m), 52),
          font_size=11.5,
          weight=Regular,
          grow=true,
          class="text-[\{ink_tertiary}]",
          testid="footer-status",
        ),
      ],
    ),
  )

  // Device rows: render stationary rows first, dragged row last so it floats on top.
  let mut dragged_node : @Ui.ViewNode[PopoverMsg, @Ui.NoEnv]? = None
  let count_badges : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
  let push_rows = fn(
    ch : @core.Channel,
    sec : SectionLayout,
    ranked : Array[@core.RankedEntry],
    blocked : Array[@core.RankedEntry],
    live_uid : String?,
    next_uid : String?,
  ) {
    for i in 0..<ranked.length() {
      let entry = ranked[i]
      let rtop = sec.ranked_ys[i]
      let node = device_row_node(
        m,
        tl,
        ch,
        entry,
        rtop,
        Rank,
        i,
        live_uid,
        next_uid,
        lay.height,
      )
      match m.drag {
        Some(d) if d.channel == ch && d.uid == entry.uid =>
          dragged_node = Some(node)
        _ => {
          children.push(node)
          for c in tl.attempts_for(ch, entry.uid) {
            if c.count > 1 {
              let ax = track_x0 + c.x
              count_badges.push(
                placed_box(
                  ax - 16.0,
                  (rtop + ranked_row_h * 0.5 - 16.5).max(0.0),
                  32.0,
                  11.0,
                  justify=Center,
                  key="attempt-count-\{ch.key()}-\{entry.uid}-\{c.time_ms}",
                  testid="attempt-count-\{ch.key()}-\{entry.uid}",
                  [ink_text("×\{c.count}", 9.0, accent_red, weight=Medium)],
                ),
              )
            }
          }
        }
      }
    }
    for k in 0..<blocked.length() {
      let entry = blocked[k]
      let btop = sec.blocked_ys[k]
      let node = device_row_node(
        m,
        tl,
        ch,
        entry,
        btop,
        Block,
        k,
        live_uid,
        next_uid,
        lay.height,
      )
      match m.drag {
        Some(d) if d.channel == ch && d.uid == entry.uid =>
          dragged_node = Some(node)
        _ => {
          children.push(node)
          for c in tl.attempts_for(ch, entry.uid) {
            if c.count > 1 {
              let ax = track_x0 + c.x
              count_badges.push(
                placed_box(
                  ax - 16.0,
                  (btop + blocked_row_h * 0.5 - 16.5).max(0.0),
                  32.0,
                  11.0,
                  justify=Center,
                  key="attempt-count-\{ch.key()}-\{entry.uid}-\{c.time_ms}",
                  testid="attempt-count-\{ch.key()}-\{entry.uid}",
                  [ink_text("×\{c.count}", 9.0, accent_red, weight=Medium)],
                ),
              )
            }
          }
        }
      }
    }
  }

  push_rows(Input, lay.input, in_ranked, in_blocked, in_live, in_next)
  push_rows(Output, lay.output, out_ranked, out_blocked, out_live, out_next)
  for badge in count_badges {
    children.push(badge)
  }
  if dragged_node is Some(dn) {
    children.push(dn)
  }

  @UiNative.zstack(
    width=popover_width,
    height=lay.height,
    class="bg-[\{card_bg}]",
    testid="popover-root",
    children,
  )
}
