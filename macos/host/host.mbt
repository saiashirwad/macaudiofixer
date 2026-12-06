///|
/// Host trait abstracting side effects (CoreAudio, config I/O, Login Item, UI)
/// so `AppController` can be exercised cleanly in integration smoke tests.

///|
pub(open) trait Host {
  fn set_system_default(Self, @core.Channel, UInt32) -> Unit
  fn set_device_volume(Self, @core.Channel, UInt32, Double) -> Unit
  fn save_config(Self, String) -> Unit
  fn save_history(Self, String) -> Unit
  fn set_launch_at_login(Self, Bool) -> Unit
  fn render(Self, @core.World) -> Unit
  fn quit(Self) -> Unit
}

///|
pub struct LiveHost {
  priv config_path : String
  priv history_path : String
  priv app : @AppKit.NSApplication
  priv mut popover : Popover?
}

///|
pub fn LiveHost::new(
  app : @AppKit.NSApplication,
  config_path~ : String,
) -> LiveHost {
  {
    config_path,
    history_path: history_path_for(config_path),
    app,
    popover: None,
  }
}

///|
pub fn LiveHost::set_popover(self : LiveHost, pop : Popover) -> Unit {
  self.popover = Some(pop)
}

///|
fn status_mode_for(world : @core.World) -> Int32 {
  if world.paused {
    2
  } else if world.has_any_hold() {
    1
  } else {
    0
  }
}

///|
fn status_tooltip_for(world : @core.World) -> String {
  let state_tag = if world.paused {
    " (Paused)"
  } else if world.has_any_hold() {
    " (Holding)"
  } else {
    ""
  }
  "MacAudioFixer\{state_tag}\nInput: \{world.input.active_device_name()}\nOutput: \{world.output.active_device_name()}"
}

///|
pub impl Host for LiveHost with fn set_system_default(_self, ch, id) {
  ignore(@sys.audio_set_default_device(ch, id))
}

///|
pub impl Host for LiveHost with fn set_device_volume(_self, ch, id, volume) {
  ignore(@sys.audio_set_device_volume(ch, id, volume))
}

///|
pub impl Host for LiveHost with fn save_config(self, toml) {
  write_text_atomic(self.config_path, toml) catch {
    err => @sys.eprintln("macaudiofixer: failed to save config: \{err}")
  }
}

///|
pub impl Host for LiveHost with fn save_history(self, toml) {
  write_text_atomic(self.history_path, toml) catch {
    err => @sys.eprintln("macaudiofixer: failed to save history: \{err}")
  }
}

///|
pub impl Host for LiveHost with fn set_launch_at_login(_self, on) {
  ignore(@sys.login_set_enabled(on))
}

///|
pub impl Host for LiveHost with fn render(self, world) {
  @sys.status_set_state(
    status_mode_for(world),
    world.launch_at_login,
    status_tooltip_for(world),
  )
  if self.popover is Some(pop) {
    pop.render(world)
  }
}

///|
pub impl Host for LiveHost with fn quit(self) {
  self.app.terminate()
}
