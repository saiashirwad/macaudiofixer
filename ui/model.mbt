///|
/// UI state, messages, and host outputs for the anchored Audio Priority Popover.

///|
#derive(Eq, Debug)
pub(all) enum Out {
  CoreEvent(@core.Event)
  QuitApp
}

///|
#derive(Eq, Debug)
pub(all) enum PopoverMsg {
  SyncWorld(@core.World)
  SelectChannel(@core.Channel)
  MoveToTop(@core.Channel, String)
  MoveUp(@core.Channel, String)
  MoveDown(@core.Channel, String)
  MoveToIndex(@core.Channel, String, Int32)
  BlockDevice(@core.Channel, String)
  UnblockDevice(@core.Channel, String)
  ForgetDevice(@core.Channel, String)
  HoldDevice(@core.Channel, String)
  ClearHold(@core.Channel)
  ToggleBlockedTray
  TogglePaused
  ToggleLaunchAtLogin
  Undo
  Quit
  SetHover(String?)
  SetSelectedIndex(Int32)
  DragUpdate(uid~ : String?, drop_slot~ : Int32?)
}

///|
pub(all) struct PopoverModel {
  world : @core.World
  hovered_uid : String?
  selected_index : Int32
  drag_uid : String?
  drag_drop_slot : Int32?
}

///|
pub fn PopoverModel::new(world : @core.World) -> PopoverModel {
  {
    world,
    hovered_uid: None,
    selected_index: 0,
    drag_uid: None,
    drag_drop_slot: None,
  }
}

///|
pub fn update_model(
  m : PopoverModel,
  msg : PopoverMsg,
) -> (PopoverModel, Array[Out]) {
  match msg {
    SyncWorld(w) => {
      let max_idx = (w.active_state().ranked.length() - 1).max(0)
      let sel = m.selected_index.max(0).min(max_idx)
      ({ ..m, world: w, selected_index: sel, }, [])
    }
    SelectChannel(ch) =>
      (
        { ..m, drag_uid: None, drag_drop_slot: None, selected_index: 0, },
        [CoreEvent(SelectChannel(ch))],
      )
    MoveToTop(ch, uid) =>
      (m, [CoreEvent(MoveToTop(channel=ch, uid~, now_ms=0L))])
    MoveUp(ch, uid) => (m, [CoreEvent(MoveUp(channel=ch, uid~, now_ms=0L))])
    MoveDown(ch, uid) => (m, [CoreEvent(MoveDown(channel=ch, uid~, now_ms=0L))])
    MoveToIndex(ch, uid, index) =>
      (
        { ..m, drag_uid: None, drag_drop_slot: None, },
        [CoreEvent(MoveToIndex(channel=ch, uid~, index~, now_ms=0L))],
      )
    BlockDevice(ch, uid) =>
      (m, [CoreEvent(BlockDevice(channel=ch, uid~, now_ms=0L))])
    UnblockDevice(ch, uid) =>
      (m, [CoreEvent(UnblockDevice(channel=ch, uid~, now_ms=0L))])
    ForgetDevice(ch, uid) =>
      (m, [CoreEvent(ForgetDevice(channel=ch, uid~, now_ms=0L))])
    HoldDevice(ch, uid) => (m, [CoreEvent(HoldDevice(channel=ch, uid~))])
    ClearHold(ch) => (m, [CoreEvent(ClearHold(channel=ch))])
    ToggleBlockedTray => (m, [CoreEvent(ToggleBlockedTray)])
    TogglePaused => (m, [CoreEvent(TogglePaused)])
    ToggleLaunchAtLogin =>
      (m, [CoreEvent(SetLaunchAtLogin(!m.world.launch_at_login))])
    Undo => (m, [CoreEvent(Undo)])
    Quit => (m, [QuitApp])
    SetHover(uid) =>
      if uid == m.hovered_uid {
        (m, [])
      } else {
        ({ ..m, hovered_uid: uid, }, [])
      }
    SetSelectedIndex(idx) => {
      let max_idx = (m.world.active_state().ranked.length() - 1).max(0)
      let clamped = idx.max(0).min(max_idx)
      ({ ..m, selected_index: clamped, }, [])
    }
    DragUpdate(uid~, drop_slot~) =>
      ({ ..m, drag_uid: uid, drag_drop_slot: drop_slot, }, [])
  }
}
