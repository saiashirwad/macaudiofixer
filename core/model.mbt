///|
/// Pure domain model for MacAudioFixer's audio-priority state machine.

///|
/// Window (ms) after a hardware connect/disconnect during which macOS default
/// switches are treated as hardware/Bluetooth hijacks rather than manual picks.
pub let hijack_settle_ms : Int64 = 2500L

///|
/// Lifetime (ms) of the non-blocking inline Undo toast in the popover footer.
pub let undo_ttl_ms : Int64 = 6000L

///|
#derive(Eq, Debug)
pub(all) enum Channel {
  Input
  Output
}

///|
pub fn Channel::all() -> Array[Channel] {
  [Input, Output]
}

///|
pub fn Channel::label(self : Channel) -> String {
  match self {
    Input => "Input"
    Output => "Output"
  }
}

///|
pub fn Channel::short_label(self : Channel) -> String {
  match self {
    Input => "Mic"
    Output => "Out"
  }
}

///|
pub fn Channel::other(self : Channel) -> Channel {
  match self {
    Input => Output
    Output => Input
  }
}

///|
pub fn Channel::key(self : Channel) -> String {
  match self {
    Input => "input"
    Output => "output"
  }
}

///|
#derive(Eq, Debug)
pub(all) enum Transport {
  BuiltIn
  Bluetooth
  Usb
  Display
  Virtual
  Other
}

///|
pub fn Transport::from_code(code : Int32) -> Transport {
  match code {
    1 => BuiltIn
    2 => Bluetooth
    3 => Usb
    4 => Display
    5 => Virtual
    _ => Other
  }
}

///|
pub fn Transport::label(self : Transport) -> String {
  match self {
    BuiltIn => "Built-in"
    Bluetooth => "Bluetooth"
    Usb => "USB"
    Display => "Display"
    Virtual => "Virtual"
    Other => ""
  }
}

///|
#derive(Eq, Debug)
pub(all) struct ConnectedDevice {
  id : UInt32
  uid : String
  name : String
  transport : Transport
}

///|
#derive(Eq, Debug)
pub(all) struct RankedEntry {
  uid : String
  name : String
}

///|
#derive(Eq, Debug)
pub(all) struct ChannelState {
  /// Priority ladder of eligible devices: index 0 is highest priority (#1).
  ranked : Array[RankedEntry]
  /// Quarantined devices that are never auto-selected.
  blocked : Array[RankedEntry]
  /// Live connected devices reported by CoreAudio.
  connected : Array[ConnectedDevice]
  /// Current macOS default AudioDeviceID for this channel (0 if unknown).
  current_default_id : UInt32
  /// Optional temporary session hold (clears automatically on disconnect).
  hold_uid : String?
  /// Timestamp (ms) of the last hardware device-list change for hijack detection.
  last_hardware_change_ms : Int64
  /// Whether we have received at least one hardware snapshot.
  initialized : Bool
}

///|
pub fn ChannelState::empty() -> ChannelState {
  {
    ranked: [],
    blocked: [],
    connected: [],
    current_default_id: 0U,
    hold_uid: None,
    last_hardware_change_ms: 0L,
    initialized: false,
  }
}

///|
pub fn ChannelState::connected_by_uid(
  self : ChannelState,
  uid : String,
) -> ConnectedDevice? {
  for d in self.connected {
    if d.uid == uid {
      return Some(d)
    }
  }
  None
}

///|
pub fn ChannelState::connected_by_id(
  self : ChannelState,
  id : UInt32,
) -> ConnectedDevice? {
  for d in self.connected {
    if d.id == id {
      return Some(d)
    }
  }
  None
}

///|
pub fn ChannelState::best_connected(self : ChannelState) -> ConnectedDevice? {
  for r in self.ranked {
    if self.connected_by_uid(r.uid) is Some(d) {
      return Some(d)
    }
  }
  None
}

///|
pub fn ChannelState::active_device(self : ChannelState) -> ConnectedDevice? {
  if self.current_default_id != 0U {
    if self.connected_by_id(self.current_default_id) is Some(d) {
      return Some(d)
    }
  }
  self.best_connected()
}

///|
pub fn ChannelState::active_device_name(self : ChannelState) -> String {
  match self.active_device() {
    Some(d) => d.name
    None => if self.connected.is_empty() { "None" } else { "All blocked" }
  }
}

///|
pub fn ChannelState::is_all_connected_blocked(self : ChannelState) -> Bool {
  !self.connected.is_empty() && self.best_connected() is None
}

///|
pub fn ChannelState::is_uid_blocked(self : ChannelState, uid : String) -> Bool {
  for b in self.blocked {
    if b.uid == uid {
      return true
    }
  }
  false
}

///|
pub fn ChannelState::rank_index(self : ChannelState, uid : String) -> Int32? {
  for i in 0..<self.ranked.length() {
    if self.ranked[i].uid == uid {
      return Some(i)
    }
  }
  None
}

///|
pub fn ChannelState::hold_device_name(self : ChannelState) -> String? {
  guard self.hold_uid is Some(h) else { return None }
  match self.connected_by_uid(h) {
    Some(d) => Some(d.name)
    None => None
  }
}

///|
#derive(Eq, Debug)
pub(all) struct UndoEntry {
  label : String
  channel : Channel
  prev_ranked : Array[RankedEntry]
  prev_blocked : Array[RankedEntry]
  prev_hold : String?
  expires_at_ms : Int64
}

///|
#derive(Eq, Debug)
pub(all) struct World {
  input : ChannelState
  output : ChannelState
  active_channel : Channel
  paused : Bool
  launch_at_login : Bool
  popover_open : Bool
  blocked_expanded : Bool
  status_notice : String
  undo : UndoEntry?
}

///|
pub fn World::default() -> World {
  {
    input: ChannelState::empty(),
    output: ChannelState::empty(),
    active_channel: Input,
    paused: false,
    launch_at_login: false,
    popover_open: false,
    blocked_expanded: false,
    status_notice: "",
    undo: None,
  }
}

///|
pub fn World::channel(self : World, ch : Channel) -> ChannelState {
  match ch {
    Input => self.input
    Output => self.output
  }
}

///|
pub fn World::with_channel(
  self : World,
  ch : Channel,
  st : ChannelState,
) -> World {
  match ch {
    Input => { ..self, input: st, }
    Output => { ..self, output: st, }
  }
}

///|
pub fn World::active_state(self : World) -> ChannelState {
  self.channel(self.active_channel)
}

///|
pub fn World::has_any_hold(self : World) -> Bool {
  self.input.hold_uid is Some(_) || self.output.hold_uid is Some(_)
}

///|
#derive(Eq, Debug)
pub(all) enum Event {
  HardwareSnapshot(
    channel~ : Channel,
    devices~ : Array[ConnectedDevice],
    default_id~ : UInt32,
    now_ms~ : Int64,
    is_device_list_change~ : Bool,
  )
  MoveToTop(channel~ : Channel, uid~ : String, now_ms~ : Int64)
  MoveUp(channel~ : Channel, uid~ : String, now_ms~ : Int64)
  MoveDown(channel~ : Channel, uid~ : String, now_ms~ : Int64)
  MoveToIndex(
    channel~ : Channel,
    uid~ : String,
    index~ : Int32,
    now_ms~ : Int64,
  )
  BlockDevice(channel~ : Channel, uid~ : String, now_ms~ : Int64)
  UnblockDevice(channel~ : Channel, uid~ : String, now_ms~ : Int64)
  ForgetDevice(channel~ : Channel, uid~ : String, now_ms~ : Int64)
  HoldDevice(channel~ : Channel, uid~ : String)
  ClearHold(channel~ : Channel)
  SelectChannel(Channel)
  ToggleBlockedTray
  TogglePaused
  SetLaunchAtLogin(Bool)
  SyncLaunchAtLogin(Bool)
  SetPopoverOpen(Bool)
  Undo
  Tick(now_ms~ : Int64)
}

///|
#derive(Eq, Debug)
pub(all) enum Effect {
  SetSystemDefault(channel~ : Channel, device_id~ : UInt32)
  PersistConfig
  ApplyLaunchAtLogin(Bool)
}
