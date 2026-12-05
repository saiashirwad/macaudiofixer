///|
/// Low-level FFI wrappers around CoreAudio, NSStatusItem, LaunchAgents,
/// and the native MPSC event queue.

///|
pub(all) enum NativeEvent {
  AudioDevicesChanged
  DefaultInputChanged
  DefaultOutputChanged
  TrayClick
  TrayOptionClick
  TrayPause
  TrayLogin
  TrayQuit
}

///|
fn cstr_bytes(s : String) -> Bytes {
  @utf8.encode("\{s}\u{00}")
}

///|
extern "C" fn cc_ma_bridge_check() -> Int32 = "mbt_ma_bridge_check"

///|
extern "C" fn cc_ma_pop_event() -> Int32 = "mbt_ma_pop_event"

///|
extern "C" fn cc_ma_now_ms() -> Int64 = "mbt_ma_now_ms"

///|
extern "C" fn cc_ma_exit(code : Int32) -> Unit = "mbt_ma_exit"

///|
#borrow(msg)
extern "C" fn cc_ma_eprintln(msg : Bytes) -> Unit = "mbt_ma_eprintln"

///|
extern "C" fn cc_ma_audio_install() -> Unit = "mbt_ma_audio_install"

///|
extern "C" fn cc_ma_audio_snapshot(kind : Int32) -> Int32 = "mbt_ma_audio_snapshot"

///|
extern "C" fn cc_ma_audio_item_id(idx : Int32) -> UInt32 = "mbt_ma_audio_item_id"

///|
extern "C" fn cc_ma_audio_item_transport(idx : Int32) -> Int32 = "mbt_ma_audio_item_transport"

///|
extern "C" fn cc_ma_audio_item_uid(idx : Int32) -> Bytes = "mbt_ma_audio_item_uid"

///|
extern "C" fn cc_ma_audio_item_name(idx : Int32) -> Bytes = "mbt_ma_audio_item_name"

///|
extern "C" fn cc_ma_audio_default_device(kind : Int32) -> UInt32 = "mbt_ma_audio_default_device"

///|
extern "C" fn cc_ma_audio_set_default_device(
  kind : Int32,
  dev_id : UInt32,
) -> Int32 = "mbt_ma_audio_set_default_device"

///|
extern "C" fn cc_ma_status_install() -> Unit = "mbt_ma_status_install"

///|
#borrow(tooltip)
extern "C" fn cc_ma_status_set_state(
  mode : Int32,
  login_enabled : Int32,
  tooltip : Bytes,
) -> Unit = "mbt_ma_status_set_state"

///|
#borrow(out)
extern "C" fn cc_ma_status_anchor_rect(out : FixedArray[Double]) -> Int32 = "mbt_ma_status_anchor_rect"

///|
extern "C" fn cc_ma_login_is_enabled() -> Int32 = "mbt_ma_login_is_enabled"

///|
extern "C" fn cc_ma_login_set_enabled(on : Int32) -> Int32 = "mbt_ma_login_set_enabled"

///|
fn channel_code(ch : @core.Channel) -> Int32 {
  match ch {
    Input => 0
    Output => 1
  }
}

///|
pub fn bridge_check() -> Bool {
  cc_ma_bridge_check() != 0
}

///|
pub fn now_ms() -> Int64 {
  cc_ma_now_ms()
}

///|
pub fn exit_process(code : Int32) -> Unit {
  cc_ma_exit(code)
}

///|
pub fn eprintln(msg : String) -> Unit {
  cc_ma_eprintln(cstr_bytes(msg))
}

///|
pub fn drain_events() -> Array[NativeEvent] {
  let out : Array[NativeEvent] = []
  while true {
    let kind = cc_ma_pop_event()
    guard kind != 0 else { break }
    match kind {
      1 => out.push(AudioDevicesChanged)
      2 => out.push(DefaultInputChanged)
      3 => out.push(DefaultOutputChanged)
      4 => out.push(TrayClick)
      5 => out.push(TrayOptionClick)
      6 => out.push(TrayPause)
      7 => out.push(TrayLogin)
      8 => out.push(TrayQuit)
      _ => ()
    }
  }
  out
}

///|
pub fn audio_install() -> Unit {
  cc_ma_audio_install()
}

///|
pub fn audio_devices(ch : @core.Channel) -> Array[@core.ConnectedDevice] {
  let count = cc_ma_audio_snapshot(channel_code(ch))
  let out : Array[@core.ConnectedDevice] = []
  for i in 0..<count {
    let id = cc_ma_audio_item_id(i)
    let transport = @core.Transport::from_code(cc_ma_audio_item_transport(i))
    let uid = @utf8.decode_lossy(cc_ma_audio_item_uid(i)[:])
    let name = @utf8.decode_lossy(cc_ma_audio_item_name(i)[:])
    out.push({ id, uid, name, transport, })
  }
  out
}

///|
pub fn audio_default_device(ch : @core.Channel) -> UInt32 {
  cc_ma_audio_default_device(channel_code(ch))
}

///|
pub fn audio_set_default_device(ch : @core.Channel, id : UInt32) -> Bool {
  cc_ma_audio_set_default_device(channel_code(ch), id) != 0
}

///|
pub fn status_install() -> Unit {
  cc_ma_status_install()
}

///|
pub fn status_set_state(
  mode : Int32,
  login_enabled : Bool,
  tooltip : String,
) -> Unit {
  cc_ma_status_set_state(
    mode,
    if login_enabled {
      1
    } else {
      0
    },
    cstr_bytes(tooltip),
  )
}

///|
pub fn status_anchor_rect() -> (Double, Double, Double, Double)? {
  let buf : FixedArray[Double] = [0.0, 0.0, 0.0, 0.0]
  if cc_ma_status_anchor_rect(buf) != 0 {
    Some((buf[0], buf[1], buf[2], buf[3]))
  } else {
    None
  }
}

///|
pub fn login_is_enabled() -> Bool {
  cc_ma_login_is_enabled() != 0
}

///|
pub fn login_set_enabled(on : Bool) -> Bool {
  cc_ma_login_set_enabled(if on { 1 } else { 0 }) != 0
}
