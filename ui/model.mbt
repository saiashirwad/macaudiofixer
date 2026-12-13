///|
/// UI state, messages, drag preview model, and host outputs for the
/// single-card priority popover.

///|
#derive(Eq, Debug)
pub(all) enum Out {
  CoreEvent(@core.Event)
  QuitApp
}

///|
#derive(Eq, Debug)
pub(all) enum RowZone {
  Rank
  Block
}

///|
#derive(Eq, Debug)
pub(all) struct DragPreview {
  channel : @core.Channel
  uid : String
  from_zone : RowZone
  from_index : Int32
  pointer_y : Double
  target_zone : RowZone
  target_index : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum PopoverMsg {
  Navigate(Page)
  SetTheme(Theme)
  SyncWorld(@core.World, now_ms~ : Int64, tz_offset_min~ : Int32)
  ClickRow(@core.Channel, String)
  ClearHold(@core.Channel)
  ForgetDevice(@core.Channel, String)
  Undo
  SetHover((@core.Channel, String)?)
  /// Pointer is over a row's volume track (or left it with `None`).
  SetTrackHover((@core.Channel, String)?)
  /// Pointer pressed/dragged on a slider: set that device's volume.
  VolumeDrag(@core.Channel, String, Double)
  VolumeDragEnd
  DragMove(DragPreview)
  DragEnd
  DragCancel
}

///|
#derive(Eq, Debug)
pub(all) struct PopoverModel {
  page : Page
  theme : Theme
  world : @core.World
  now_ms : Int64
  tz_offset_min : Int32
  hovered : (@core.Channel, String)?
  /// `hovered` is over the row's volume track rather than its name/marker.
  hover_track : Bool
  drag : DragPreview?
  /// Row whose volume slider is being dragged.
  volume_drag : (@core.Channel, String)?
}

///|
pub fn PopoverModel::new(
  world : @core.World,
  now_ms~ : Int64 = 0L,
  tz_offset_min~ : Int32 = 0,
) -> PopoverModel {
  {
    page: Quick(None),
    theme: Dark,
    world,
    now_ms,
    tz_offset_min,
    hovered: None,
    hover_track: false,
    drag: None,
    volume_drag: None,
  }
}

///|
fn same_entry_uids(
  a : Array[@core.RankedEntry],
  b : Array[@core.RankedEntry],
) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if a[i].uid != b[i].uid {
      return false
    }
  }
  true
}

///|
fn order_changed(a : @core.World, b : @core.World) -> Bool {
  !same_entry_uids(a.input.ranked, b.input.ranked) ||
  !same_entry_uids(a.input.blocked, b.input.blocked) ||
  !same_entry_uids(a.output.ranked, b.output.ranked) ||
  !same_entry_uids(a.output.blocked, b.output.blocked)
}

///|
/// Pure UI state transition returning `(next_model, host_outputs, should_spring_layout)`.
pub fn update_model(
  m : PopoverModel,
  msg : PopoverMsg,
) -> (PopoverModel, Array[Out], Bool) {
  match msg {
    Navigate(page) =>
      (
        {
          ..m,
          page,
          hovered: None,
          hover_track: false,
          drag: None,
          volume_drag: None,
        },
        [],
        false,
      )
    SetTheme(theme) => ({ ..m, theme, }, [], false)
    SyncWorld(w, now_ms~, tz_offset_min~) => {
      let was_initialized = m.world.input.initialized ||
        m.world.output.initialized
      let anim = was_initialized && order_changed(m.world, w)
      ({ ..m, world: w, now_ms, tz_offset_min, }, [], anim)
    }
    ClickRow(ch, uid) => {
      let st = m.world.channel(ch)
      if st.is_locked(ch, uid) {
        return (m, [], false)
      }
      if st.is_uid_blocked(uid) {
        return (
          m,
          [CoreEvent(UnblockDevice(channel=ch, uid~, now_ms=0L))],
          true,
        )
      }
      if st.connected_by_uid(uid) is None {
        return (m, [], false)
      }
      if st.hold_uid == Some(uid) {
        return (m, [CoreEvent(ClearHold(channel=ch, now_ms=0L))], false)
      }
      (m, [CoreEvent(HoldDevice(channel=ch, uid~, now_ms=0L))], false)
    }
    ClearHold(ch) => (m, [CoreEvent(ClearHold(channel=ch, now_ms=0L))], false)
    ForgetDevice(ch, uid) =>
      (m, [CoreEvent(ForgetDevice(channel=ch, uid~, now_ms=0L))], true)
    Undo => (m, [CoreEvent(Undo(now_ms=0L))], true)
    SetHover(h) =>
      if h == m.hovered && !m.hover_track {
        (m, [], false)
      } else {
        ({ ..m, hovered: h, hover_track: false, }, [], false)
      }
    SetTrackHover(h) => {
      let on_track = h is Some(_)
      if h == m.hovered && on_track == m.hover_track {
        (m, [], false)
      } else {
        ({ ..m, hovered: h, hover_track: on_track, }, [], false)
      }
    }
    VolumeDrag(ch, uid, v) => {
      let next = {
        ..m,
        hovered: Some((ch, uid)),
        hover_track: true,
        volume_drag: Some((ch, uid)),
      }
      let vol = v.max(0.0).min(1.0)
      match slider_volume(m.world, ch, uid) {
        Some(cur) if cur != vol =>
          (
            next,
            [CoreEvent(UserSetVolume(channel=ch, uid~, volume=vol))],
            false,
          )
        _ => (next, [], false)
      }
    }
    VolumeDragEnd =>
      if m.volume_drag is None {
        (m, [], false)
      } else {
        ({ ..m, volume_drag: None, }, [], false)
      }
    DragMove(preview) => {
      if m.world
        .channel(preview.channel)
        .is_locked(preview.channel, preview.uid) {
        return (m, [], false)
      }
      let slot_changed = match m.drag {
        Some(prev) =>
          prev.channel != preview.channel ||
          prev.uid != preview.uid ||
          prev.target_zone != preview.target_zone ||
          prev.target_index != preview.target_index
        None => true
      }
      ({ ..m, drag: Some(preview), }, [], slot_changed)
    }
    DragEnd =>
      match m.drag {
        None => (m, [], false)
        Some(d) => {
          let outs : Array[Out] = []
          match (d.from_zone, d.target_zone) {
            (Rank, Rank) =>
              if d.target_index != d.from_index {
                outs.push(
                  CoreEvent(
                    MoveToIndex(
                      channel=d.channel,
                      uid=d.uid,
                      index=d.target_index,
                      now_ms=0L,
                    ),
                  ),
                )
              }
            (Rank, Block) =>
              outs.push(
                CoreEvent(BlockDevice(channel=d.channel, uid=d.uid, now_ms=0L)),
              )
            (Block, Rank) =>
              outs.push(
                CoreEvent(
                  UnblockToIndex(
                    channel=d.channel,
                    uid=d.uid,
                    index=d.target_index,
                    now_ms=0L,
                  ),
                ),
              )
            (Block, Block) => ()
          }
          ({ ..m, drag: None, }, outs, true)
        }
      }
    DragCancel =>
      match m.drag {
        None => (m, [], false)
        Some(_) => ({ ..m, drag: None, }, [], true)
      }
  }
}
