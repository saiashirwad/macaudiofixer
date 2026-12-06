///|
/// Shared pixel-exact popover geometry used by both `ui/view.mbt` and
/// `macos/host/popover.mbt` for panel sizing, hover hit-testing, volume slider
/// dragging, and drag-and-drop targeting.

///|
pub let popover_width : Double = 400.0

///|
/// Inset section card horizontal bounds.
pub let card_x : Double = 12.0

///|
pub let card_w : Double = popover_width - card_x * 2.0

///|
pub let card_pad_y : Double = 4.0

///|
/// Center x of the left status indicator (live dot / fallback ring / blocked).
pub let marker_x : Double = 28.0

///|
/// Left edge of the device transport SF Symbol icon.
pub let icon_x : Double = 42.0

///|
/// Left edge of the device name column.
pub let name_x : Double = 64.0

///|
/// Left edge of the right-side per-row volume track (native slider).
pub let track_x0 : Double = 230.0

///|
/// Right edge of the volume track.
pub let track_x1 : Double = 336.0

///|
pub let track_width : Double = track_x1 - track_x0

///|
/// Diameter of the slider's drag handle, travelling strictly inside the track.
pub let slider_knob_d : Double = 12.0

///|
/// Left edge of the right-aligned volume percentage readout.
pub let pct_x : Double = 342.0

///|
/// Pointer slop around the track that still grabs the slider, clear of the
/// device name and marker columns.
pub let slider_hit_x0 : Double = track_x0 - 6.0

///|
pub let slider_hit_x1 : Double = track_x1 + 8.0

///|
pub let top_pad : Double = 12.0

///|
pub let section_header_h : Double = 28.0

///|
pub let ranked_row_h : Double = 34.0

///|
pub let blocked_row_h : Double = 28.0

///|
pub let blocked_sep_h : Double = 9.0

///|
pub let section_gap : Double = 16.0

///|
#derive(Eq, Debug)
pub(all) struct SectionLayout {
  head_y : Double
  card_y : Double
  start_y : Double
  ranked_ys : Array[Double]
  rank_end_y : Double
  divider_y : Double?
  blocked_ys : Array[Double]
  drop_slot_y : Double?
  end_y : Double
}

///|
#derive(Eq, Debug)
pub(all) struct CardLayout {
  input : SectionLayout
  output : SectionLayout
  foot_sep_y : Double
  foot_y : Double
  height : Double
}

///|
pub fn CardLayout::section(
  self : CardLayout,
  ch : @core.Channel,
) -> SectionLayout {
  match ch {
    Input => self.input
    Output => self.output
  }
}

///|
#derive(Eq, Debug)
pub(all) struct RowHit {
  channel : @core.Channel
  uid : String
  zone : RowZone
  index : Int32
  center_y : Double
}

///|
fn find_entry(st : @core.ChannelState, uid : String) -> @core.RankedEntry? {
  for r in st.ranked {
    if r.uid == uid {
      return Some(r)
    }
  }
  for b in st.blocked {
    if b.uid == uid {
      return Some(b)
    }
  }
  None
}

///|
/// Compute the live preview `(ranked, blocked)` lists for `ch` while dragging.
pub fn preview_lists(
  world : @core.World,
  ch : @core.Channel,
  drag : DragPreview?,
) -> (Array[@core.RankedEntry], Array[@core.RankedEntry]) {
  let st = world.channel(ch)
  guard drag is Some(d) && d.channel == ch else {
    return (st.ranked, st.blocked)
  }
  guard find_entry(st, d.uid) is Some(entry) else {
    return (st.ranked, st.blocked)
  }
  let pr : Array[@core.RankedEntry] = []
  for r in st.ranked {
    if r.uid != d.uid {
      pr.push(r)
    }
  }
  let pb : Array[@core.RankedEntry] = []
  for b in st.blocked {
    if b.uid != d.uid {
      pb.push(b)
    }
  }
  match d.target_zone {
    Rank => {
      let idx = d.target_index.max(0).min(pr.length())
      pr.insert(idx, entry)
      (pr, pb)
    }
    Block =>
      if d.from_zone == Block {
        (pr, st.blocked)
      } else {
        pb.push(entry)
        (pr, pb)
      }
  }
}

///|
/// Active connected device UID for `ch` under a (possibly previewed) ranked list.
pub fn active_uid_for(
  st : @core.ChannelState,
  ranked : Array[@core.RankedEntry],
) -> String? {
  if st.hold_uid is Some(h) && st.connected_by_uid(h) is Some(_) {
    for r in ranked {
      if r.uid == h {
        return Some(h)
      }
    }
  }
  for r in ranked {
    if st.connected_by_uid(r.uid) is Some(_) {
      return Some(r.uid)
    }
  }
  None
}

///|
/// Highest-ranked connected non-live device UID that would take over if the live
/// device disconnected.
pub fn next_fallback_uid(
  st : @core.ChannelState,
  ranked : Array[@core.RankedEntry],
  live_uid : String?,
) -> String? {
  guard live_uid is Some(live) else { return None }
  for r in ranked {
    if r.uid != live && st.connected_by_uid(r.uid) is Some(_) {
      return Some(r.uid)
    }
  }
  None
}

///|
fn build_section_layout(
  world : @core.World,
  ch : @core.Channel,
  drag : DragPreview?,
  committed : Bool,
  start_top : Double,
) -> (SectionLayout, Double) {
  let (ranked, blocked) = if committed {
    let st = world.channel(ch)
    (st.ranked, st.blocked)
  } else {
    preview_lists(world, ch, drag)
  }
  let head_y = start_top
  let card_y = head_y + section_header_h
  let mut y = card_y + card_pad_y
  let start_y = y
  let ranked_ys : Array[Double] = []
  for _ in ranked {
    ranked_ys.push(y)
    y += ranked_row_h
  }
  let rank_end_y = y
  let dragging_to_block = match drag {
    Some(d) => d.channel == ch && d.target_zone == Block
    None => false
  }
  let committed_st = world.channel(ch)
  let committed_no_blocked = committed_st.blocked.is_empty()
  let show_drop_slot = !committed && committed_no_blocked && dragging_to_block
  let blocked_ys : Array[Double] = []
  let mut divider_y : Double? = None
  let drop_slot_y : Double? = if show_drop_slot {
    // Keep the "Drop to block" slot anchored below the committed ranked list
    // so dragging into it doesn't shift the slot upward under the cursor.
    let committed_rank_end = start_y +
      committed_st.ranked.length().to_double() * ranked_row_h
    let base_end = if y > committed_rank_end { y } else { committed_rank_end }
    let slot_y = if !ranked.is_empty() || !committed_st.ranked.is_empty() {
      divider_y = Some(base_end + 4.0)
      base_end + blocked_sep_h
    } else {
      base_end
    }
    for _ in blocked {
      blocked_ys.push(slot_y)
    }
    y = slot_y + blocked_row_h
    Some(slot_y)
  } else {
    if !blocked.is_empty() && !ranked.is_empty() {
      divider_y = Some(y + 4.0)
      y += blocked_sep_h
    }
    for _ in blocked {
      blocked_ys.push(y)
      y += blocked_row_h
    }
    None
  }
  // Keep minimal height if both ranked and blocked are empty (fresh unpopulated state).
  if ranked.is_empty() && blocked.is_empty() && drop_slot_y is None {
    y += ranked_row_h
  }
  let end_y = y + card_pad_y
  let next_top = end_y + section_gap
  (
    {
      head_y,
      card_y,
      start_y,
      ranked_ys,
      rank_end_y,
      divider_y,
      blocked_ys,
      drop_slot_y,
      end_y,
    },
    next_top,
  )
}

///|
/// Compute vertical coordinates for both sections and the footer status bar.
pub fn compute_layout(
  world : @core.World,
  drag : DragPreview?,
  committed~ : Bool = false,
) -> CardLayout {
  let (input, y1) = build_section_layout(world, Input, drag, committed, top_pad)
  let (output, _y2) = build_section_layout(world, Output, drag, committed, y1)
  let foot_sep_y = output.end_y + 12.0
  let foot_y = foot_sep_y + 10.0
  let height = (foot_y + 28.0).max(160.0).min(720.0)
  { input, output, foot_sep_y, foot_y, height, }
}

///|
/// Total height of the popover card for the current world & optional drag state.
pub fn popover_height(
  world : @core.World,
  drag~ : DragPreview? = None,
) -> Double {
  compute_layout(world, drag, committed=false).height
}

///|
/// Hit-test a Y coordinate (measured from the top of the popover) against all
/// committed Input and Output rows.
pub fn row_hit_at_y(world : @core.World, y_from_top : Double) -> RowHit? {
  let lay = compute_layout(world, None, committed=true)
  for ch in @core.Channel::all() {
    let st = world.channel(ch)
    let sec = lay.section(ch)
    for i in 0..<sec.ranked_ys.length() {
      let ry = sec.ranked_ys[i]
      if y_from_top >= ry && y_from_top < ry + ranked_row_h {
        return Some({
          channel: ch,
          uid: st.ranked[i].uid,
          zone: Rank,
          index: i,
          center_y: ry + ranked_row_h * 0.5,
        })
      }
    }
    for k in 0..<sec.blocked_ys.length() {
      let by = sec.blocked_ys[k]
      if y_from_top >= by && y_from_top < by + blocked_row_h {
        return Some({
          channel: ch,
          uid: st.blocked[k].uid,
          zone: Block,
          index: k,
          center_y: by + blocked_row_h * 0.5,
        })
      }
    }
  }
  None
}

///|
/// Map a pointer Y offset while dragging a row in `ch` to its `(zone, index)`
/// target.
pub fn drag_target_at_y(
  world : @core.World,
  ch : @core.Channel,
  from_zone : RowZone,
  y_from_top : Double,
) -> (RowZone, Int32) {
  let sec = compute_layout(world, None, committed=true).section(ch)
  if y_from_top > sec.rank_end_y + 4.0 {
    return (Block, 0)
  }
  let st = world.channel(ch)
  let max_idx = (st.ranked.length() - (if from_zone == Rank { 1 } else { 0 })).max(
    0,
  )
  let raw_idx = ((y_from_top - sec.start_y) / ranked_row_h).floor().to_int()
  (Rank, raw_idx.max(0).min(max_idx))
}

///|
/// Volume shown by `uid`'s slider in `ch`: only connected, non-blocked devices
/// with an adjustable volume have one.
pub fn slider_volume(
  world : @core.World,
  ch : @core.Channel,
  uid : String,
) -> Double? {
  let st = world.channel(ch)
  if st.is_uid_blocked(uid) {
    return None
  }
  match st.connected_by_uid(uid) {
    Some(d) => d.volume
    None => None
  }
}

///|
/// Whether pointer `x` falls in the slider's grab range.
pub fn in_slider_x(x : Double) -> Bool {
  x >= slider_hit_x0 && x <= slider_hit_x1
}

///|
/// Volume for a pointer at `x`, clamped to 0–1 across the track.
pub fn volume_at_x(x : Double) -> Double {
  ((x - track_x0) / track_width).max(0.0).min(1.0)
}
