///|
/// Stateful coordinator wiring pure `@core.step` to `Host` side effects.

///|
pub struct AppController {
  mut world : @core.World
  priv config_path : String
  priv history_path : String
  priv host : &Host
}

///|
pub fn AppController::new(
  config_path~ : String,
  host~ : &Host,
) -> AppController {
  {
    world: @core.World::default(),
    config_path,
    history_path: history_path_for(config_path),
    host,
  }
}

///|
pub fn AppController::load_config(self : AppController) -> Unit {
  if read_text_file(self.config_path) is Some(src) {
    let cfg = @core.parse_config(src)
    self.world = @core.apply_saved_config(self.world, cfg)
  }
}

///|
pub fn AppController::load_history(self : AppController) -> Unit {
  if read_text_file(self.history_path) is Some(src) {
    let events = @core.parse_history(src)
    self.world = @core.apply_saved_history(self.world, events, @sys.now_ms())
  }
}

///|
fn stamp_now(ev : @core.Event, now_ms : Int64) -> @core.Event {
  match ev {
    MoveToTop(channel~, uid~, now_ms=0L) => MoveToTop(channel~, uid~, now_ms~)
    MoveUp(channel~, uid~, now_ms=0L) => MoveUp(channel~, uid~, now_ms~)
    MoveDown(channel~, uid~, now_ms=0L) => MoveDown(channel~, uid~, now_ms~)
    MoveToIndex(channel~, uid~, index~, now_ms=0L) =>
      MoveToIndex(channel~, uid~, index~, now_ms~)
    BlockDevice(channel~, uid~, now_ms=0L) =>
      BlockDevice(channel~, uid~, now_ms~)
    UnblockDevice(channel~, uid~, now_ms=0L) =>
      UnblockDevice(channel~, uid~, now_ms~)
    UnblockToIndex(channel~, uid~, index~, now_ms=0L) =>
      UnblockToIndex(channel~, uid~, index~, now_ms~)
    ForgetDevice(channel~, uid~, now_ms=0L) =>
      ForgetDevice(channel~, uid~, now_ms~)
    HoldDevice(channel~, uid~, now_ms=0L) => HoldDevice(channel~, uid~, now_ms~)
    ClearHold(channel~, now_ms=0L) => ClearHold(channel~, now_ms~)
    TogglePaused(now_ms=0L) => TogglePaused(now_ms~)
    Undo(now_ms=0L) => Undo(now_ms~)
    other => other
  }
}

///|
pub fn AppController::send(self : AppController, raw_ev : @core.Event) -> Unit {
  let ev = stamp_now(raw_ev, @sys.now_ms())
  let (next_w, effects) = @core.step(self.world, ev)
  self.world = next_w
  // Correct the route before any synchronous config or history writes.
  for eff in effects {
    if eff is SetSystemDefault(channel~, device_id~) {
      self.host.set_system_default(channel, device_id)
    }
  }
  for eff in effects {
    match eff {
      SetSystemDefault(..) => ()
      SetDeviceVolume(channel~, device_id~, volume~) =>
        self.host.set_device_volume(channel, device_id, volume)
      PersistConfig => {
        let cfg = @core.SavedConfig::from_world(self.world)
        self.host.save_config(@core.serialize_config(cfg))
      }
      PersistHistory =>
        self.host.save_history(@core.serialize_history(self.world.history))
      ApplyLaunchAtLogin(on) => self.host.set_launch_at_login(on)
    }
  }
  self.host.render(self.world)
}

///|
pub fn AppController::handle_ui_out(
  self : AppController,
  out : @ui.Out,
) -> Unit {
  match out {
    CoreEvent(ev) => self.send(ev)
    QuitApp => self.host.quit()
  }
}

///|
pub fn AppController::sync_hardware(
  self : AppController,
  ch : @core.Channel,
  is_device_list_change~ : Bool,
) -> Unit {
  let devices = @sys.audio_devices(ch)
  let default_id = @sys.audio_default_device(ch)
  let st = self.world.channel(ch)
  if !is_device_list_change &&
    st.initialized &&
    default_id == st.current_default_id &&
    devices == st.connected {
    return
  }
  @sys.audio_watch_volumes(ch, devices.map(fn(d) { d.id }))
  self.send(
    HardwareSnapshot(
      channel=ch,
      devices~,
      default_id~,
      now_ms=@sys.now_ms(),
      is_device_list_change~,
    ),
  )
}

///|
/// Re-read one device's volume after CoreAudio reported a change.
pub fn AppController::refresh_volume(
  self : AppController,
  ch : @core.Channel,
  id : UInt32,
) -> Unit {
  guard self.world.channel(ch).connected_by_id(id) is Some(d) else { return }
  let volume = @sys.audio_device_volume(ch, id)
  if volume != d.volume {
    self.send(VolumeObserved(channel=ch, uid=d.uid, volume~))
  }
}

///|
pub fn AppController::sync_all_hardware(
  self : AppController,
  is_device_list_change~ : Bool,
) -> Unit {
  self.sync_hardware(Input, is_device_list_change~)
  self.sync_hardware(Output, is_device_list_change~)
}

///|
pub fn AppController::toggle_popover(self : AppController) -> Unit {
  let next_open = !self.world.popover_open
  if next_open {
    // Refresh device snapshots right as the user opens the popover.
    self.sync_all_hardware(is_device_list_change=false)
  }
  self.send(SetPopoverOpen(next_open))
}
