///|
/// Stateful coordinator wiring pure `@core.step` to `Host` side effects.

///|
pub struct AppController {
  mut world : @core.World
  priv config_path : String
  priv history_path : String
  priv host : &Host
  priv last_user_vol_ms : Map[String, Int64]
  priv last_hw_vol_ms : Map[String, Int64]
  priv pending_hw_vol : Map[String, (@core.Channel, UInt32, Double)]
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
    last_user_vol_ms: Map([]),
    last_hw_vol_ms: Map([]),
    pending_hw_vol: Map([]),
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
  let now = @sys.now_ms()
  if raw_ev is UserSetVolume(channel~, uid~, volume~) {
    ignore(volume)
    self.last_user_vol_ms.set("\{channel.key()}:\{uid}", now)
  }
  let ev = stamp_now(raw_ev, now)
  let (next_w, effects) = @core.step(self.world, ev)
  self.world = next_w
  for eff in effects {
    match eff {
      SetSystemDefault(channel~, device_id~) =>
        self.host.set_system_default(channel, device_id)
      SetDeviceVolume(channel~, device_id~, volume~) => {
        let hw_key = "\{channel.key()}:\{device_id}"
        let last = self.last_hw_vol_ms.get(hw_key).unwrap_or(0L)
        if now - last >= 40L {
          self.host.set_device_volume(channel, device_id, volume)
          self.last_hw_vol_ms.set(hw_key, now)
          self.pending_hw_vol.remove(hw_key)
        } else {
          self.pending_hw_vol.set(hw_key, (channel, device_id, volume))
        }
      }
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
/// Flush any throttled hardware volume writes immediately (e.g. on slider release).
pub fn AppController::flush_pending_volumes(self : AppController) -> Unit {
  if self.pending_hw_vol.is_empty() {
    return
  }
  let now = @sys.now_ms()
  let entries : Array[(String, (@core.Channel, UInt32, Double))] = []
  for k, v in self.pending_hw_vol {
    entries.push((k, v))
  }
  self.pending_hw_vol.clear()
  for entry in entries {
    let (hw_key, (ch, id, vol)) = entry
    self.host.set_device_volume(ch, id, vol)
    self.last_hw_vol_ms.set(hw_key, now)
    if self.world.channel(ch).connected_by_id(id) is Some(d) {
      self.last_user_vol_ms.set("\{ch.key()}:\{d.uid}", now)
    }
  }
}

///|
pub fn AppController::handle_ui_out(
  self : AppController,
  out : @ui.Out,
) -> Unit {
  match out {
    CoreEvent(ev) => self.send(ev)
    FlushVolume => self.flush_pending_volumes()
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
  // Suppress CoreAudio echo notifications for 350ms after a user drag on this
  // device so discrete USB hardware dB steps never snap the slider backwards.
  let user_key = "\{ch.key()}:\{d.uid}"
  if @sys.now_ms() - self.last_user_vol_ms.get(user_key).unwrap_or(0L) < 350L {
    return
  }
  let volume = @sys.audio_device_volume(ch, id)
  let changed = match (volume, d.volume) {
    (Some(a), Some(b)) => (a - b).abs() > 0.002
    (None, None) => false
    _ => true
  }
  if changed {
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
