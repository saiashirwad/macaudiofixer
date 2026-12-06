///|
/// Pure `UiNative` view for the native macOS audio-priority popover with
/// grouped section cards, SF Symbol transport icons, per-device capsule volume
/// sliders + percentage readouts, and an inset footer status bar. Built
/// exclusively from portable `UiNative` primitives so `ui` remains
/// `supported_targets = "native+js"`.

///|
fn entry_name(st : @core.ChannelState, uid : String) -> String {
  match find_entry(st, uid) {
    Some(e) => e.name
    None => uid
  }
}

///|
fn volume_pct(v : Double) -> Int32 {
  (v * 100.0 + 0.5).floor().to_int()
}

///|
fn volume_text(name : String, v : Double) -> String {
  "\{name} volume · \{volume_pct(v)}%"
}

///|
fn transport_symbol(ch : @core.Channel, dev : @core.ConnectedDevice?) -> String {
  match (ch, dev) {
    (Input, Some(d)) =>
      match d.transport {
        Usb => "mic.fill"
        Bluetooth => "headphones"
        Display => "display"
        Virtual => "waveform"
        BuiltIn | Other => "mic"
      }
    (Output, Some(d)) =>
      match d.transport {
        Bluetooth => "headphones"
        Display => "display"
        Usb => "hifispeaker"
        Virtual => "waveform"
        BuiltIn | Other => "speaker.wave.2"
      }
    (Input, None) => "mic"
    (Output, None) => "speaker.wave.2"
  }
}

///|
fn section_symbol(ch : @core.Channel) -> String {
  match ch {
    Input => "mic"
    Output => "speaker.wave.2"
  }
}

///|
fn section_heading(ch : @core.Channel) -> String {
  match ch {
    Input => "INPUT"
    Output => "OUTPUT"
  }
}

///|
/// Footer status line: slider feedback, row hints, undo, pause, or the latest
/// blocked takeover.
pub fn footer_text(m : PopoverModel) -> String {
  if m.drag is Some(d) {
    let name = entry_name(m.world.channel(d.channel), d.uid)
    return match d.target_zone {
      Block => "Release to block \{name}"
      Rank =>
        "Release to place \{name} at #\{d.target_index + 1} · drag below to block"
    }
  }
  if m.volume_drag is Some((ch, uid)) &&
    slider_volume(m.world, ch, uid) is Some(v) {
    return volume_text(entry_name(m.world.channel(ch), uid), v)
  }
  if m.hovered is Some((ch, uid)) {
    let st = m.world.channel(ch)
    let name = entry_name(st, uid)
    if st.is_uid_blocked(uid) {
      return "Click to unblock \{name}"
    }
    if st.connected_by_uid(uid) is None {
      return "\{name} is offline · ⌫ to forget · drag to reorder"
    }
    if m.hover_track {
      return match slider_volume(m.world, ch, uid) {
        Some(v) => volume_text(name, v)
        None => "\{name} has no adjustable volume"
      }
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
  if m.world.undo is Some(u) && u.expires_at_ms > m.now_ms {
    return "\{u.label} · ⌘Z to undo"
  }
  if m.world.paused {
    return "Paused · right-click menu bar icon to resume"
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
    None => "Everything is on auto"
  }
}

///|
fn footer_dot_hex(m : PopoverModel) -> String {
  if m.world.paused || m.world.has_any_hold() {
    accent_amber
  } else if m.world.undo is Some(u) && u.expires_at_ms > m.now_ms {
    phosphor
  } else {
    footer_dot_auto
  }
}

///|
/// Clean rounded drop-to-block slot shown inside a section card while dragging
/// when the section currently has no blocked rows.
fn drop_to_block_slot(
  ch : @core.Channel,
  top_y : Double,
  active : Bool,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let w = card_w - 8.0
  let h = blocked_row_h - 4.0
  let bg = if active { accent_red_bg } else { drop_slot_idle_bg }
  let border = if active { accent_red_border } else { drop_border_idle }
  let text_hex = if active { accent_red } else { ink_muted }
  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
  if !active {
    kids.push(
      @UiNative.hstack(
        width=w,
        height=h,
        spacing=5.0,
        align=Center,
        justify=Center,
        [
          @UiNative.icon("nosign", size=10.5, color=Tertiary),
          ink_text("Drop to block", 11.0, text_hex, weight=Medium),
        ],
      ),
    )
  }
  @UiNative.zstack(
    width=w,
    height=h,
    class="\{abs_pos(card_x + 4.0, top_y + 2.0)} bg-[\{bg}] border-[1px] border-[\{border}] rounded-[7px]",
    key="drop-slot-\{ch.key()}",
    testid="drop-to-block-\{ch.key()}",
    kids,
  )
}

///|
fn section_chrome_nodes(
  world : @core.World,
  ch : @core.Channel,
  sec : SectionLayout,
  active_uid : String?,
  out : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]],
) -> Unit {
  let st = world.channel(ch)

  // Left-aligned section header with clear SF Symbol icon.
  out.push(
    @UiNative.hstack(
      width=156.0,
      height=22.0,
      spacing=6.0,
      align=Center,
      justify=Start,
      class=abs_pos(card_x + 6.0, sec.head_y + 3.0),
      key="head-\{ch.key()}",
      testid="section-header-\{ch.key()}",
      [
        @UiNative.icon(section_symbol(ch), size=14.0, color=Secondary),
        ink_text(
          section_heading(ch),
          11.5,
          section_heading_ink,
          weight=Semibold,
        ),
      ],
    ),
  )

  // Right-aligned amber "Back to auto" pill when holding a non-#1 device.
  let is_held = match (st.hold_uid, active_uid) {
    (Some(h), Some(a)) => h == a
    _ => false
  }
  if is_held {
    let pill_w = 88.0
    let pill_h = 20.0
    let pill = @UiNative.pressable(
      on_press=ClearHold(ch),
      width=pill_w,
      height=pill_h,
      testid="back-to-auto-\{ch.key()}",
      [
        @UiNative.hstack(
          width=pill_w,
          height=pill_h,
          align=Center,
          justify=Center,
          class="bg-[\{amber_pill_bg}] border-[1px] border-[\{amber_pill_border}] rounded-[10px]",
          [ink_text("Back to auto", 11.0, accent_amber, weight=Medium)],
        ),
      ],
    )
    out.push(
      @UiNative.hstack(
        width=pill_w,
        height=pill_h,
        align=Center,
        justify=Center,
        class=abs_pos(card_x + card_w - pill_w, sec.head_y + 4.0),
        key="hold-pill-\{ch.key()}",
        [pill],
      ),
    )
  }

  // Grouped inset card container behind the section's device rows.
  let card_h = (sec.end_y - sec.card_y).max(20.0)
  out.push(
    @UiNative.vstack(
      width=card_w,
      height=card_h,
      class="\{abs_pos(card_x, sec.card_y)} bg-[\{section_card_bg}] border-[1px] border-[\{section_card_border}] rounded-[10px]",
      key="card-\{ch.key()}",
      [],
    ),
  )

  // Subtle hairline separating ranked devices from blocked devices inside the card.
  if sec.divider_y is Some(div_y) {
    out.push(
      @UiNative.vstack(
        width=card_w - 20.0,
        height=1.0,
        class="\{abs_pos(card_x + 10.0, div_y)} bg-[\{divider_hairline}]",
        key="div-\{ch.key()}",
        [],
      ),
    )
  }
}

///|
fn device_row_node(
  m : PopoverModel,
  ch : @core.Channel,
  entry : @core.RankedEntry,
  row_top : Double,
  mode : RowZone,
  live_uid : String?,
  next_uid : String?,
  card_h : Double,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let st = m.world.channel(ch)
  let is_dragging = match m.drag {
    Some(d) => d.channel == ch && d.uid == entry.uid
    None => false
  }
  let is_hovered = m.drag is None && m.hovered == Some((ch, entry.uid))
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

  let conn = st.connected_by_uid(entry.uid)
  let is_connected = conn is Some(_)
  let is_live = !visual_blocked && live_uid == Some(entry.uid)
  let is_held = is_live && st.hold_uid == Some(entry.uid)
  let is_next = !visual_blocked && !is_live && next_uid == Some(entry.uid)

  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []

  // Row surface plate is ALWAYS mounted at index 0 (transparent when idle)
  // so hovering never inserts/removes children or triggers any layout shift.
  let plate_x = card_x + 3.0
  let plate_w = card_w - 6.0
  let plate_cls = if is_dragging {
    let (bg, border) = if visual_blocked {
      (row_drag_block_bg, row_drag_block_border)
    } else {
      (row_drag_bg, row_drag_border)
    }
    "\{abs_pos(plate_x, 2.0)} bg-[\{bg}] border-[1px] border-[\{border}] rounded-[7px]"
  } else if is_live {
    let bg = if is_held {
      if is_hovered {
        amber_row_hover_bg
      } else {
        amber_row_bg
      }
    } else if is_hovered {
      phosphor_row_hover_bg
    } else {
      phosphor_row_bg
    }
    "\{abs_pos(plate_x, 2.0)} bg-[\{bg}] rounded-[7px]"
  } else if is_hovered {
    "\{abs_pos(plate_x, 2.0)} bg-[\{row_hover_bg}] rounded-[7px]"
  } else {
    "\{abs_pos(plate_x, 2.0)} bg-[\{transparent_bg}] rounded-[7px]"
  }
  kids.push(
    @UiNative.vstack(
      width=plate_w,
      height=hh - 4.0,
      class=plate_cls,
      key="plate",
      [],
    ),
  )

  // Left status marker (x = 28).
  if visual_blocked {
    kids.push(
      placed_box(
        marker_x - 7.0,
        cy - 7.0,
        14.0,
        14.0,
        justify=Center,
        key="marker-blocked",
        testid="marker-blocked-\{ch.key()}-\{entry.uid}",
        [@UiNative.icon("nosign", size=11.0, color=Tertiary)],
      ),
    )
  } else if is_live {
    let (dot_hex, halo_hex) = if is_held {
      (accent_amber, accent_amber_halo)
    } else {
      (phosphor, phosphor_halo)
    }
    kids.push(
      @UiNative.vstack(
        width=14.0,
        height=14.0,
        class="\{abs_pos(marker_x - 7.0, cy - 7.0)} bg-[\{halo_hex}] rounded-[7px]",
        key="halo",
        [],
      ),
    )
    kids.push(
      @UiNative.vstack(
        width=7.0,
        height=7.0,
        class="\{abs_pos(marker_x - 3.5, cy - 3.5)} bg-[\{dot_hex}] rounded-[3.5px]",
        key="marker-live",
        testid="marker-live-\{ch.key()}-\{entry.uid}",
        [],
      ),
    )
  } else if is_next {
    kids.push(
      @UiNative.vstack(
        width=8.0,
        height=8.0,
        class="\{abs_pos(marker_x - 4.0, cy - 4.0)} rounded-[4px] border-[1.5px] border-[\{phosphor_ring}]",
        key="marker-next",
        testid="marker-next-\{ch.key()}-\{entry.uid}",
        [],
      ),
    )
  } else if is_connected {
    kids.push(
      @UiNative.vstack(
        width=5.0,
        height=5.0,
        class="\{abs_pos(marker_x - 2.5, cy - 2.5)} bg-[#FFFFFF28] rounded-[2.5px]",
        key="marker-conn",
        [],
      ),
    )
  } else {
    kids.push(
      @UiNative.vstack(
        width=4.0,
        height=4.0,
        class="\{abs_pos(marker_x - 2.0, cy - 2.0)} bg-[#FFFFFF16] rounded-[2px]",
        key="marker-off",
        [],
      ),
    )
  }

  // Device transport SF Symbol icon (x = 42).
  let sym_color : @UiNative.ColorToken = if is_live {
    Primary
  } else if is_connected && !visual_blocked {
    Secondary
  } else {
    Tertiary
  }
  let sym_node = @UiNative.icon(
    transport_symbol(ch, conn),
    size=13.0,
    color=sym_color,
  )
  let styled_sym = if !is_connected || visual_blocked {
    @UiNative.with_opacity(sym_node, 0.55)
  } else {
    sym_node
  }
  kids.push(
    placed_box(icon_x, cy - 7.5, 16.0, 15.0, justify=Center, key="icon", [
      styled_sym,
    ]),
  )

  // Volume state decides right-column content and available width for the name.
  let volume = if visual_blocked {
    None
  } else {
    slider_volume(m.world, ch, entry.uid)
  }
  let name_max_w = if volume is Some(_) {
    track_x0 - 10.0 - name_x
  } else {
    312.0 - name_x
  }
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
    placed_box(name_x, cy - 9.0, name_max_w, 18.0, justify=Start, key="name", [
      ink_text(
        truncate_label(entry.name, 32),
        12.5,
        name_ink,
        weight=if is_live { Medium } else { Regular },
        wrap=NoWrap,
        max_width=name_max_w,
        testid="row-name-\{ch.key()}-\{entry.uid}",
      ),
    ]),
  )

  // Right column: native system `NSSlider` + %, OR clean status tag (Blocked / Offline / Fixed).
  if volume is Some(v) {
    let clamped_v = v.max(0.0).min(1.0)
    let (bar_hex, pct_ink) = if is_held {
      (accent_amber, ink_secondary)
    } else if is_live {
      (phosphor, ink_secondary)
    } else {
      (slider_idle, ink_tertiary)
    }
    kids.push(
      @UiNative.slider(
        value=clamped_v,
        min=0.0,
        max=1.0,
        width=track_width,
        on_change=fn(next_v) { VolumeDrag(ch, entry.uid, next_v) },
        class="\{abs_pos(track_x0, cy - 10.0)} appearance-auto h-[20px] bg-[\{bar_hex}]",
        key="slider",
        testid="slider-\{ch.key()}-\{entry.uid}",
      ),
    )
    kids.push(
      placed_box(
        pct_x,
        cy - 8.0,
        card_x + card_w - 10.0 - pct_x,
        16.0,
        justify=End,
        key="pct",
        testid="pct-\{ch.key()}-\{entry.uid}",
        [ink_text("\{volume_pct(clamped_v)}%", 11.0, pct_ink, align=End)],
      ),
    )
  } else if visual_blocked {
    kids.push(
      placed_box(
        card_x + card_w - 64.0,
        cy - 9.0,
        54.0,
        18.0,
        justify=Center,
        extra_class="bg-[\{pill_muted_bg}] rounded-[9px]",
        key="tag-blocked",
        testid="tag-blocked-\{ch.key()}-\{entry.uid}",
        [ink_text("Blocked", 10.5, blocked_pill_ink, align=Center)],
      ),
    )
  } else if !is_connected {
    kids.push(
      placed_box(
        card_x + card_w - 64.0,
        cy - 8.0,
        54.0,
        16.0,
        justify=End,
        key="tag-offline",
        testid="tag-offline-\{ch.key()}-\{entry.uid}",
        [ink_text("Offline", 11.0, ink_muted, align=End)],
      ),
    )
  } else {
    kids.push(
      placed_box(
        card_x + card_w - 64.0,
        cy - 8.0,
        54.0,
        16.0,
        justify=End,
        key="tag-fixed",
        testid="tag-fixed-\{ch.key()}-\{entry.uid}",
        [ink_text("Fixed", 11.0, ink_muted, align=End)],
      ),
    )
  }

  @UiNative.zstack(
    width=popover_width,
    height=hh,
    class=abs_pos(0.0, top),
    key="row-\{ch.key()}-\{entry.uid}",
    testid="row-\{ch.key()}-\{entry.uid}",
    kids,
  )
}

///|
pub fn popover_view(m : PopoverModel) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let w = m.world
  let lay = compute_layout(w, m.drag, committed=false)

  let (in_ranked, in_blocked) = preview_lists(w, Input, m.drag)
  let (out_ranked, out_blocked) = preview_lists(w, Output, m.drag)
  // Keep live/next badges on the committed devices while dragging so colors
  // and row highlights don't flash mid-drag before the user releases.
  let in_live = active_uid_for(w.input, w.input.ranked)
  let out_live = active_uid_for(w.output, w.output.ranked)
  let in_next = next_fallback_uid(w.input, w.input.ranked, in_live)
  let out_next = next_fallback_uid(w.output, w.output.ranked, out_live)

  let children : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []

  // Section headers, optional amber "Back to auto" pills, and inset group cards.
  section_chrome_nodes(w, Input, lay.input, in_live, children)
  section_chrome_nodes(w, Output, lay.output, out_live, children)

  // Optional "Drop to block" slots while dragging in a section with no blocked rows.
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
      placed_box(
        card_x + 14.0,
        lay.input.start_y + 8.0,
        200.0,
        18.0,
        justify=Start,
        key="empty-input",
        [ink_text("No input devices", 12.0, ink_muted)],
      ),
    )
  }
  if out_ranked.is_empty() &&
    out_blocked.is_empty() &&
    lay.output.drop_slot_y is None {
    children.push(
      placed_box(
        card_x + 14.0,
        lay.output.start_y + 8.0,
        200.0,
        18.0,
        justify=Start,
        key="empty-output",
        [ink_text("No output devices", 12.0, ink_muted)],
      ),
    )
  }

  // Footer hairline divider and status bar.
  children.push(
    @UiNative.vstack(
      width=card_w,
      height=1.0,
      class="\{abs_pos(card_x, lay.foot_sep_y)} bg-[\{divider_hairline}]",
      key="footer-sep",
      [],
    ),
  )
  children.push(
    @UiNative.vstack(
      width=6.0,
      height=6.0,
      class="\{abs_pos(card_x + 4.0, lay.foot_y + 6.0)} bg-[\{footer_dot_hex(m)}] rounded-[3px]",
      key="footer-dot",
      [],
    ),
  )
  let foot_x = card_x + 16.0
  let foot_w = popover_width - foot_x - card_x
  children.push(
    placed_box(
      foot_x,
      lay.foot_y,
      foot_w,
      18.0,
      justify=Start,
      key="footer-status",
      [
        @UiNative.label(
          footer_text(m),
          font_size=11.5,
          weight=Regular,
          wrap=NoWrap,
          max_width=foot_w,
          grow=true,
          class="text-[\{ink_tertiary}]",
          testid="footer-status",
        ),
      ],
    ),
  )

  // Device rows: emit stationary rows in stable `(channel, uid)` order so
  // swapping two rows NEVER detaches/re-inserts their NSViews (only their
  // `top` frame animates smoothly); keep the single dragged row last on top.
  let stationary_rows : Array[(String, @Ui.ViewNode[PopoverMsg, @Ui.NoEnv])] = []
  let mut dragged_node : @Ui.ViewNode[PopoverMsg, @Ui.NoEnv]? = None
  let push_row = fn(
    ch : @core.Channel,
    entry : @core.RankedEntry,
    top : Double,
    zone : RowZone,
    live_uid : String?,
    next_uid : String?,
  ) {
    let node = device_row_node(
      m,
      ch,
      entry,
      top,
      zone,
      live_uid,
      next_uid,
      lay.height,
    )
    match m.drag {
      Some(d) if d.channel == ch && d.uid == entry.uid =>
        dragged_node = Some(node)
      _ => stationary_rows.push(("\{ch.key()}:\{entry.uid}", node))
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
      push_row(ch, ranked[i], sec.ranked_ys[i], Rank, live_uid, next_uid)
    }
    for k in 0..<blocked.length() {
      push_row(ch, blocked[k], sec.blocked_ys[k], Block, live_uid, next_uid)
    }
  }

  push_rows(Input, lay.input, in_ranked, in_blocked, in_live, in_next)
  push_rows(Output, lay.output, out_ranked, out_blocked, out_live, out_next)
  stationary_rows.sort_by(fn(a, b) { a.0.compare(b.0) })
  for item in stationary_rows {
    children.push(item.1)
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
