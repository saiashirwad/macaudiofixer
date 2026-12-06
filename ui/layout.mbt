///|
/// Shared pixel-exact popover geometry used by both `ui/view.mbt` and
/// `macos/host/popover.mbt` for panel sizing and drag-and-drop hit-testing.

///|
pub let popover_width : Double = 372.0

///|
pub let outer_pad_top : Double = 12.0

///|
pub let outer_pad_bottom : Double = 10.0

///|
pub let outer_pad_x : Double = 12.0

///|
/// Recessed VFD glass readout at the top of the faceplate.
pub let readout_height : Double = 60.0

///|
pub let readout_gap : Double = 8.0

///|
/// INPUT / OUTPUT hardware channel keys.
pub let selector_height : Double = 30.0

///|
pub let selector_gap : Double = 10.0

///|
pub let banner_height : Double = 34.0

///|
pub let banner_gap : Double = 10.0

///|
pub let section_header_height : Double = 18.0

///|
pub let section_header_gap : Double = 4.0

///|
pub let drop_slot_height : Double = 4.0

///|
pub let row_height : Double = 44.0

///|
pub let row_stride : Double = 48.0 // row_height + drop_slot_height

///|
pub let empty_ladder_height : Double = 56.0

///|
pub let blocked_header_height : Double = 30.0

///|
pub let blocked_row_height : Double = 34.0

///|
pub let blocked_row_gap : Double = 4.0

///|
pub let footer_height : Double = 34.0

///|
/// Right-side action buttons zone width inside each row; mouse clicks in the
/// left portion trigger drag-or-hold while clicks on the right hit inline buttons.
pub let row_actions_zone_width : Double = 114.0

///|
pub fn has_status_banner(world : @core.World) -> Bool {
  let st = world.active_state()
  st.is_all_connected_blocked() || st.hold_device_name() is Some(_)
}

///|
/// Y coordinate (measured from the top of the popover) where the first drop slot
/// of the Priority Ladder begins.
pub fn ladder_top_y(world : @core.World) -> Double {
  let mut y = outer_pad_top +
    readout_height +
    readout_gap +
    selector_height +
    selector_gap
  if has_status_banner(world) {
    y += banner_height + banner_gap
  }
  y += section_header_height + section_header_gap
  y
}

///|
/// Exact height of the Priority Ladder block.
pub fn ladder_height(world : @core.World) -> Double {
  let n = world.active_state().ranked.length()
  if n == 0 {
    empty_ladder_height
  } else {
    drop_slot_height + n.to_double() * row_stride
  }
}

///|
/// Total height of the popover for the current world state.
pub fn popover_height(world : @core.World) -> Double {
  let st = world.active_state()
  let mut h = ladder_top_y(world) + ladder_height(world)
  if !st.blocked.is_empty() {
    h += 6.0 + 1.0 + 4.0 + blocked_header_height
    if world.blocked_expanded {
      let bn = st.blocked.length()
      h += 4.0 +
        bn.to_double() * blocked_row_height +
        (bn - 1).max(0).to_double() * blocked_row_gap +
        4.0
    }
  }
  h += 8.0 + 1.0 + 4.0 + footer_height + outer_pad_bottom
  h.max(180.0).min(640.0)
}

///|
/// Map a Y offset from the top of the popover to a ranked row index, if the
/// point falls inside the Priority Ladder rows.
pub fn row_index_at_y(world : @core.World, y_from_top : Double) -> Int32? {
  let n = world.active_state().ranked.length()
  guard n > 0 else { return None }
  let top = ladder_top_y(world)
  let rel = y_from_top - (top + drop_slot_height)
  if rel < 0.0 {
    return None
  }
  let idx = (rel / row_stride).to_int()
  if idx >= 0 && idx < n {
    let within = rel - idx.to_double() * row_stride
    if within <= row_height {
      return Some(idx)
    }
  }
  None
}

///|
/// Map a Y offset from the top of the popover to a drop slot in `0..=count`.
pub fn drop_slot_at_y(world : @core.World, y_from_top : Double) -> Int32 {
  let n = world.active_state().ranked.length()
  guard n > 0 else { return 0 }
  let top = ladder_top_y(world)
  let rel = y_from_top - top
  if rel <= row_stride * 0.5 {
    return 0
  }
  let slot = ((rel + row_stride * 0.5) / row_stride).to_int()
  slot.max(0).min(n)
}

///|
/// Convert a `(from_idx, drop_slot)` pair into the post-removal insertion index
/// for `@core.MoveToIndex`, or `None` if dropping there is a no-op.
pub fn drag_target_index(
  from_idx : Int32,
  drop_slot : Int32,
  count : Int32,
) -> Int32? {
  guard count > 1 && from_idx >= 0 && from_idx < count else { return None }
  let clamped = drop_slot.max(0).min(count)
  if clamped == from_idx || clamped == from_idx + 1 {
    return None
  }
  let target = if clamped > from_idx { clamped - 1 } else { clamped }
  Some(target.max(0).min(count - 1))
}
