///|
/// Pure `UiNative` view for the single-card priority popover with per-device
/// volume sliders. Built exclusively from portable `UiNative`
/// primitives (`zstack`, `hstack`, `vstack`, `label`, `pressable`, `pan`,
/// `on_hover`) so `ui` remains `supported_targets = "native+js"`.

///|
fn entry_name(st : @core.ChannelState, uid : String) -> String {
  match find_entry(st, uid) {
    Some(e) => e.name
    None => uid
  }
}

///|
fn percentage(v : Double) -> String {
  let pct = (v * 100.0 + 0.5).floor().to_int()
  "\{pct}%"
}

///|
fn volume_text(name : String, v : Double) -> String {
  "\{name} volume · \{percentage(v)}"
}

///|
/// Footer status line: slider feedback, row hints, undo, pause, or the latest
/// blocked takeover.
pub fn footer_text(m : PopoverModel) -> String {
  if m.volume_drag is Some((ch, uid)) &&
    slider_volume(m.world, ch, uid) is Some(v) {
    return volume_text(entry_name(m.world.channel(ch), uid), v)
  }
  if m.drag is Some(d) {
    return match d.target_zone {
      Block if d.from_zone == Block => "Drag into the list to unblock"
      Block =>
        "Release to block \{entry_name(m.world.channel(d.channel), d.uid)}"
      Rank =>
        "Release to set \{d.channel.label()} priority to #\{d.target_index + 1}"
    }
  }
  if m.hovered is Some((ch, uid)) {
    let st = m.world.channel(ch)
    let name = entry_name(st, uid)
    if st.is_locked(ch, uid) {
      return "Bluetooth mics stay blocked to preserve playback quality"
    }
    if st.is_uid_blocked(uid) {
      return "Click to unblock \{name}"
    }
    if st.connected_by_uid(uid) is None {
      return "Press ⌫ to forget · Drag to reorder"
    }
    if m.hover_track {
      return match slider_volume(m.world, ch, uid) {
        Some(v) => volume_text(name, v)
        None => "\{name} has no adjustable volume"
      }
    }
    let live = active_uid_for(st, st.ranked)
    if live == Some(uid) && st.hold_uid == Some(uid) {
      return "Click to return to automatic switching"
    }
    if live == Some(uid) {
      return "Drag to reorder · Move below the list to block"
    }
    return "Click to use \{name} now · drag to reorder"
  }
  if m.world.undo is Some(u) && u.expires_at_ms > m.now_ms {
    return "\{u.label} · ⌘Z to undo"
  }
  if m.world.paused {
    return "Paused · right-click menu bar icon to resume"
  }
  match (m.world.input.hold_uid, m.world.output.hold_uid) {
    (Some(_), Some(_)) => return "Input and output held until disconnected"
    (Some(_), None) => return "Input held until disconnected"
    (None, Some(_)) => return "Output held until disconnected"
    _ => ()
  }
  match @core.latest_takeover_burst(m.world.history, m.now_ms) {
    Some((ev, count)) => {
      let target = match ev.channel {
        Input => "mic"
        Output => "output"
      }
      let when = format_clock_time(
        ev.time_ms,
        m.now_ms,
        tz_offset_min=m.tz_offset_min,
      )
      if count > 1 {
        "Kept \{ev.device_name} from taking the \{target} \{count}× · \{when}"
      } else {
        "Kept \{ev.device_name} from taking the \{target} at \{when}"
      }
    }
    None => "Auto · The first connected device in each list wins"
  }
}

///|
/// Dashed drop-to-block slot rendered using pure `UiNative` micro-rects inside
/// a `ZStack` (exact match to `stroke-dasharray="3 3"` without ObjC).
fn drop_to_block_slot(
  ch : @core.Channel,
  top_y : Double,
  active : Bool,
  ink : Palette,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let w = popover_width - 21.0
  let h = 20.0
  let dash_hex = if active { ink.danger } else { ink.groove }
  let text_hex = ink.muted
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

  // While a row hovers the slot, the red outline alone says "drop here";
  // text would sit under the dragged row and collide with it.
  if !active {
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
  ink : Palette,
  out : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]],
) -> Unit {
  let st = world.channel(ch)
  out.push(
    placed_box(
      16.0,
      sec.head_y + 7.0,
      100.0,
      16.0,
      justify=Start,
      key="head-\{ch.key()}",
      testid="section-header-\{ch.key()}",
      [ink_text(ch.label(), 14.0, ink.primary, weight=Semibold)],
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
          class="bg-[\{ink.held_bg}] rounded-[9.5px]",
          [ink_text("Back to auto", 11.0, ink.held, weight=Medium)],
        ),
      ],
    )
    out.push(
      @UiNative.hstack(
        width=84.0,
        height=19.0,
        align=Center,
        justify=Center,
        class=abs_pos(popover_width - 100.0, sec.head_y + 5.5),
        key="hold-pill-\{ch.key()}",
        [pill],
      ),
    )
  }
}

///|
fn device_symbol(
  ch : @core.Channel,
  name : String,
  device : @core.ConnectedDevice?,
) -> String {
  let label = name.to_lower()
  if label.contains("airpods pro") {
    return "airpodspro"
  }
  if label.contains("airpods") {
    return "airpods"
  }
  if label.contains("iphone") {
    return "iphone"
  }
  if label.contains("macbook") {
    return "laptopcomputer"
  }
  match device {
    Some(d) if d.transport == Display => "display"
    Some(d) if d.transport == Bluetooth => "headphones"
    Some(d) if d.transport == Virtual => "waveform"
    _ => if ch == Input { "mic.fill" } else { "speaker.wave.2.fill" }
  }
}

///|
fn device_row_node(
  m : PopoverModel,
  ch : @core.Channel,
  entry : @core.RankedEntry,
  row_top : Double,
  mode : RowZone,
  rank_idx : Int32,
  live_uid : String?,
  next_uid : String?,
  card_h : Double,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let ink = m.theme.palette()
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

  let device = st.connected_by_uid(entry.uid)
  let is_connected = device is Some(_)
  let is_live = !visual_blocked && live_uid == Some(entry.uid)
  let is_held = is_live && st.hold_uid == Some(entry.uid)
  let is_next = !visual_blocked && !is_live && next_uid == Some(entry.uid)

  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []

  // Row hover / drag highlight plate.
  if is_dragging || is_hovered || is_live {
    let bg = if is_dragging {
      ink.drag
    } else if is_hovered {
      ink.hover
    } else if is_held {
      ink.held_bg
    } else {
      ink.live_bg
    }
    kids.push(
      @UiNative.vstack(
        width=popover_width - 16.0,
        height=hh - 2.0,
        class="\{abs_pos(8.0, 1.0)} bg-[\{bg}] rounded-[7px]",
        [],
      ),
    )
  }

  let volume = if visual_blocked {
    None
  } else {
    slider_volume(m.world, ch, entry.uid)
  }
  if volume is Some(v) {
    kids.push(
      @UiNative.vstack(
        width=track_width,
        height=4.0,
        class="\{abs_pos(track_x0, cy - 2.0)} bg-[\{ink.groove}] rounded-[2px]",
        [],
      ),
    )
    let bar_h = 4.0
    let (bar_hex, knob_hex) = if is_held {
      (ink.held, ink.primary)
    } else if is_live {
      (ink.live, ink.primary)
    } else {
      (ink.idle, ink.muted)
    }
    if v > 0.0 {
      kids.push(
        @UiNative.vstack(
          width=(v * track_width).max(bar_h),
          height=bar_h,
          class="\{abs_pos(track_x0, cy - bar_h * 0.5)} bg-[\{bar_hex}] rounded-[\{px_str(bar_h * 0.5)}]",
          testid="slider-fill-\{ch.key()}-\{entry.uid}",
          [],
        ),
      )
    }
    // Drag handle at the current volume.
    let r = slider_knob_d * 0.5
    kids.push(
      @UiNative.vstack(
        width=slider_knob_d,
        height=slider_knob_d,
        class="\{abs_pos(track_x0 + v * track_width - r, cy - r)} bg-[\{knob_hex}] rounded-[\{px_str(r)}]",
        testid="slider-knob-\{ch.key()}-\{entry.uid}",
        [],
      ),
    )
  }
  let locked = st.is_locked(ch, entry.uid)
  let status = match volume {
    Some(v) => percentage(v)
    None if locked => "Output only"
    None if visual_blocked => "Blocked"
    None if !is_connected => "Offline"
    None => "Fixed volume"
  }
  let status_x = if volume is Some(_) { slider_hit_x1 } else { track_x0 }
  kids.push(
    placed_box(
      status_x,
      cy - 8.0,
      popover_width - status_x - 44.0,
      16.0,
      justify=End,
      [
        ink_text(
          status,
          11.0,
          if is_live {
            ink.primary
          } else {
            ink.muted
          },
          weight=if is_live { Medium } else { Regular },
          testid="row-status-\{ch.key()}-\{entry.uid}",
        ),
      ],
    ),
  )

  let action = if locked {
    "lock.fill"
  } else if visual_blocked {
    "plus.circle"
  } else {
    "minus.circle"
  }
  let tip = if locked {
    "Bluetooth microphones stay blocked"
  } else if visual_blocked {
    "Restore to priority list"
  } else {
    "Block device"
  }
  kids.push(
    placed_box(popover_width - 38.0, cy - 11.0, 24.0, 22.0, justify=Center, [
      @UiNative.icon(
        action,
        size=15.0,
        color=if locked {
          Secondary
        } else if visual_blocked {
          Blue
        } else {
          Secondary
        },
        tooltip=tip,
        testid="action-\{ch.key()}-\{entry.uid}",
      ),
    ]),
  )
  // One symbol per device. A ring identifies the next automatic choice.
  let state = if visual_blocked {
    "blocked"
  } else if is_live {
    "live"
  } else if is_next {
    "next"
  } else {
    "idle"
  }
  let tint : @UiNative.ColorToken = if is_held {
    Orange
  } else if is_live {
    Blue
  } else if !is_connected || visual_blocked {
    Tertiary
  } else {
    Secondary
  }
  let ring = if is_next {
    "rounded-[11px] border-[1px] border-[\{ink.groove}]"
  } else {
    ""
  }
  let symbol = if visual_blocked {
    "nosign"
  } else {
    device_symbol(ch, entry.name, device)
  }
  kids.push(
    placed_box(
      marker_x - 11.0,
      cy - 11.0,
      22.0,
      22.0,
      justify=Center,
      extra_class=ring,
      testid="marker-\{state}-\{ch.key()}-\{entry.uid}",
      [
        @UiNative.icon(
          symbol,
          size=16.0,
          color=tint,
          tooltip=if is_next { "Next in priority" } else { entry.name },
        ),
      ],
    ),
  )

  // Keep long device names out of the slider grab area.
  let name_ink = if is_live {
    ink.primary
  } else if is_connected && !visual_blocked {
    ink.secondary
  } else {
    ink.muted
  }
  kids.push(
    placed_box(name_x, cy - 8.5, name_width, 17.0, justify=Start, [
      ink_text(
        entry.name,
        12.5,
        name_ink,
        weight=if is_live { Semibold } else { Regular },
        wrap=NoWrap,
        max_width=name_width,
        testid="row-name-\{ch.key()}-\{entry.uid}",
      ),
    ]),
  )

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
  let ink = m.theme.palette()
  if m.page is Quick(expanded) {
    return quick_view(m, expanded)
  }
  let w = m.world
  let lay = compute_layout(w, m.drag, committed=false)

  let (in_ranked, in_blocked) = preview_lists(w, Input, m.drag)
  let (out_ranked, out_blocked) = preview_lists(w, Output, m.drag)
  let in_live = active_uid_for(w.input, in_ranked)
  let out_live = active_uid_for(w.output, out_ranked)
  let in_next = next_fallback_uid(w.input, in_ranked, in_live)
  let out_next = next_fallback_uid(w.output, out_ranked, out_live)

  let children : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []

  children.push(
    placed_box(14.0, 5.0, 220.0, 30.0, [
      @UiNative.icon("chevron.left", size=13.0, color=Blue),
      ink_text(" Quick controls", 12.5, ink.secondary, weight=Medium),
    ]),
  )
  children.push(
    placed_box(popover_width - 180.0, 5.0, 164.0, 30.0, justify=End, [
      ink_text("Drag to reorder", 11.5, ink.muted),
    ]),
  )
  // Section headers + optional amber "Back to auto" pills.
  section_header_nodes(w, Input, lay.input, in_live, ink, children)
  section_header_nodes(w, Output, lay.output, out_live, ink, children)

  // Optional dashed "Drop to block" slots while dragging in a section with no blocked rows.
  if lay.input.drop_slot_y is Some(dy) {
    let active = match m.drag {
      Some(d) => d.channel == Input && d.target_zone == Block
      None => false
    }
    children.push(drop_to_block_slot(Input, dy, active, ink))
  }
  if lay.output.drop_slot_y is Some(dy) {
    let active = match m.drag {
      Some(d) => d.channel == Output && d.target_zone == Block
      None => false
    }
    children.push(drop_to_block_slot(Output, dy, active, ink))
  }

  // Empty-section placeholders if a channel has zero known devices.
  if in_ranked.is_empty() &&
    in_blocked.is_empty() &&
    lay.input.drop_slot_y is None {
    children.push(
      placed_box(name_x, lay.input.start_y + 6.0, 130.0, 16.0, justify=Start, [
        ink_text("No inputs", 12.0, ink.muted),
      ]),
    )
  }
  if out_ranked.is_empty() &&
    out_blocked.is_empty() &&
    lay.output.drop_slot_y is None {
    children.push(
      placed_box(name_x, lay.output.start_y + 6.0, 130.0, 16.0, justify=Start, [
        ink_text("No outputs", 12.0, ink.muted),
      ]),
    )
  }

  for y in [lay.output.head_y - section_gap * 0.5, lay.foot_y - 9.0] {
    children.push(
      @UiNative.vstack(
        width=popover_width - 32.0,
        height=1.0,
        class="\{abs_pos(16.0, y)} bg-[\{ink.rule}]",
        [],
      ),
    )
  }
  // Footer status line.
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
          footer_text(m),
          wrap=NoWrap,
          max_width=popover_width - 32.0,
          font_size=11.5,
          weight=Regular,
          grow=true,
          class="text-[\{ink.muted}]",
          testid="footer-status",
        ),
      ],
    ),
  )

  // Device rows: render stationary rows first, dragged row last so it floats on top.
  let mut dragged_node : @Ui.ViewNode[PopoverMsg, @Ui.NoEnv]? = None
  let push_row = fn(
    ch : @core.Channel,
    entry : @core.RankedEntry,
    top : Double,
    zone : RowZone,
    idx : Int32,
    live_uid : String?,
    next_uid : String?,
  ) {
    let node = device_row_node(
      m,
      ch,
      entry,
      top,
      zone,
      idx,
      live_uid,
      next_uid,
      lay.height,
    )
    match m.drag {
      Some(d) if d.channel == ch && d.uid == entry.uid =>
        dragged_node = Some(node)
      _ => children.push(node)
    }
  }
  let push_rows = fn(
    ch : @core.Channel,
    sec : SectionLayout,
    ranked : Array[@core.RankedEntry],
    blocked : Array[@core.RankedEntry],
    live_uid : String?,
    next_uid : String?,
  ) {
    for i in 0..<ranked.length() {
      push_row(ch, ranked[i], sec.ranked_ys[i], Rank, i, live_uid, next_uid)
    }
    for k in 0..<blocked.length() {
      push_row(ch, blocked[k], sec.blocked_ys[k], Block, k, live_uid, next_uid)
    }
  }

  push_rows(Input, lay.input, in_ranked, in_blocked, in_live, in_next)
  push_rows(Output, lay.output, out_ranked, out_blocked, out_live, out_next)
  if dragged_node is Some(dn) {
    children.push(dn)
  }

  @UiNative.zstack(
    width=popover_width,
    height=lay.height,
    class="bg-[\{ink.surface}]",
    testid="popover-root",
    children,
  )
}
