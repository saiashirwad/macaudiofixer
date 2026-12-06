///|
/// Pure-MoonBit macOS system layer over `opraying/objc2` (`CoreAudio`,
/// `AppKit::SystemTrayItem`, `CoreText`, `Foundation`) — zero C/ObjC stubs.

///|
pub(all) enum NativeEvent {
  AudioDevicesChanged
  DefaultInputChanged
  DefaultOutputChanged
  /// A watched device's VolumeScalar changed (volume keys, System Settings, us).
  VolumeChanged(@core.Channel, UInt32)
  TrayClick
  TrayOptionClick
  TrayPause
  TrayLogin
  TrayQuit
}

///|
let pending_events : Array[NativeEvent] = []

///|
let audio_subs : Array[@Objc2Runtime.Subscription] = []

///|
/// Volume listeners per watched device, keyed by `"<channel>:<device id>"`.
let volume_subs : Map[String, Array[@Objc2Runtime.Subscription]] = Map([])

///|
/// Cached settable volume elements per `"<channel>:<device id>"` so continuous
/// slider drags avoid repeating 3–6 CoreAudio property-info IPC calls per event.
let volume_elem_cache : Map[String, Array[UInt32]] = Map([])

///|
let tray_item : Ref[@AppKit.SystemTrayItem?] = { val: None, }

///|
let tray_mode : Ref[Int32] = { val: -1, }

///|
let tray_login_enabled : Ref[Bool] = { val: false, }

///|
let tray_last_tooltip : Ref[String] = { val: "", }

///|
let fonts_registered : Ref[Bool] = { val: false, }

///|
fn push_event(ev : NativeEvent) -> Unit {
  pending_events.push(ev)
  @Foundation.NSNotificationCenter::default_center().post_notification_name(
    "MacAudioFixerBridgeEventsReady",
  )
}

///|
/// Register bundled fonts from `<bundle>/Contents/Resources/Fonts` and
/// `./Resources/Fonts` via `CoreText::ct_register_fonts_in_dir`.
pub fn register_bundled_fonts() -> Unit {
  if fonts_registered.val {
    return
  }
  fonts_registered.val = true
  if @Foundation.NSBundle::main_bundle().resource_path() is Some(res) {
    ignore(@CoreText.ct_register_fonts_in_dir("\{res}/Fonts"))
  }
  ignore(@CoreText.ct_register_fonts_in_dir("./Resources/Fonts"))
}

///|
pub fn bridge_check() -> Bool {
  try {
    let _ = @CoreAudio.audio_hardware_get_property_info(
      @CoreAudio.kAudioHardwarePropertyDevices,
    )
    true
  } catch {
    _ => false
  }
}

///|
pub fn now_ms() -> Int64 {
  (@Foundation.NSDate::date().time_interval_since1970() * 1000.0).to_int64()
}

///|
pub fn exit_process(code : Int32) -> Unit {
  @env.exit(code)
}

///|
pub fn eprintln(msg : String) -> Unit {
  let data = @Foundation.NSData::from_bytes(@utf8.encode("\{msg}\n"))
  @Foundation.NSFileHandle::file_handle_with_standard_error().write_data(data)
}

///|
pub fn drain_events() -> Array[NativeEvent] {
  let out = pending_events.copy()
  pending_events.clear()
  out
}

///|
pub fn audio_install() -> Unit {
  if !audio_subs.is_empty() {
    return
  }
  audio_subs.push(
    @CoreAudio.on_audio_property_changed(
      @CoreAudio.K_AUDIO_OBJECT_SYSTEM_OBJECT,
      @CoreAudio.AudioObjectPropertyAddress::new(
        @CoreAudio.K_AUDIO_HARDWARE_PROPERTY_DEVICES,
      ),
      fn(_) { push_event(AudioDevicesChanged) },
      on_main=true,
    ),
  )
  audio_subs.push(
    @CoreAudio.on_audio_property_changed(
      @CoreAudio.K_AUDIO_OBJECT_SYSTEM_OBJECT,
      @CoreAudio.AudioObjectPropertyAddress::new(
        @CoreAudio.K_AUDIO_HARDWARE_PROPERTY_DEFAULT_INPUT_DEVICE,
      ),
      fn(_) { push_event(DefaultInputChanged) },
      on_main=true,
    ),
  )
  audio_subs.push(
    @CoreAudio.on_audio_property_changed(
      @CoreAudio.K_AUDIO_OBJECT_SYSTEM_OBJECT,
      @CoreAudio.AudioObjectPropertyAddress::new(
        @CoreAudio.K_AUDIO_HARDWARE_PROPERTY_DEFAULT_OUTPUT_DEVICE,
      ),
      fn(_) { push_event(DefaultOutputChanged) },
      on_main=true,
    ),
  )
}

///|
fn transport_from_fourcc(raw : UInt32) -> @core.Transport {
  if raw == @CoreAudio.kAudioDeviceTransportTypeBuiltIn {
    BuiltIn
  } else if raw == @CoreAudio.kAudioDeviceTransportTypeBluetooth ||
    raw == @CoreAudio.kAudioDeviceTransportTypeBluetoothLE {
    Bluetooth
  } else if raw == @CoreAudio.kAudioDeviceTransportTypeUSB {
    Usb
  } else if raw == @CoreAudio.kAudioDeviceTransportTypeDisplayPort ||
    raw == @CoreAudio.kAudioDeviceTransportTypeHDMI ||
    raw == @CoreAudio.kAudioDeviceTransportTypeThunderbolt {
    Display
  } else if raw == @CoreAudio.kAudioDeviceTransportTypeVirtual ||
    raw == @CoreAudio.kAudioDeviceTransportTypeAggregate ||
    raw == @CoreAudio.kAudioDeviceTransportTypeAutoAggregate {
    Virtual
  } else {
    @core.Transport::from_code(0)
  }
}

///|
pub fn audio_devices(ch : @core.Channel) -> Array[@core.ConnectedDevice] {
  let is_input = ch == Input
  let ids = @CoreAudio.audio_device_ids()
  let out : Array[@core.ConnectedDevice] = []
  for id in ids {
    if @CoreAudio.audio_device_channel_count(id, input=is_input) <= 0 {
      continue
    }
    if !@CoreAudio.audio_device_can_be_default(id, input=is_input) {
      continue
    }
    guard @CoreAudio.audio_device_uid(id) is Some(uid) && !uid.is_empty() else {
      continue
    }
    let name = match @CoreAudio.audio_device_name(id) {
      Some(n) if !n.is_empty() => n
      _ => uid
    }
    let transport = match @CoreAudio.audio_device_transport_type(id) {
      Some(raw) => transport_from_fourcc(raw)
      None => @core.Transport::from_code(0)
    }
    let volume = audio_device_volume(ch, id)
    out.push({ id, uid, name, transport, volume, })
  }
  out
}

///|
/// Volume is a control property: reading, writing, or listening to it never
/// starts device IO, so it can't flip a Bluetooth headset into HFP mode.
fn volume_address(
  ch : @core.Channel,
  element : UInt32,
) -> @CoreAudio.AudioObjectPropertyAddress {
  let scope = match ch {
    Input => @CoreAudio.kAudioObjectPropertyScopeInput
    Output => @CoreAudio.kAudioObjectPropertyScopeOutput
  }
  @CoreAudio.AudioObjectPropertyAddress::new(
    @CoreAudio.kAudioDevicePropertyVolumeScalar,
    scope~,
    element~,
  )
}

///|
fn volume_settable(id : UInt32, ch : @core.Channel, element : UInt32) -> Bool {
  let a = volume_address(ch, element)
  let addr = (a.selector, a.scope, a.element)
  let has = @CoreAudio.audio_object_has_property(id, addr) catch { _ => false }
  has &&
  (@CoreAudio.audio_object_is_property_settable(id, addr) catch { _ => false })
}

///|
/// Elements carrying the device's adjustable volume: the main element when it
/// is settable, otherwise whichever of channels 1 and 2 are; empty if none.
fn volume_elements(id : UInt32, ch : @core.Channel) -> Array[UInt32] {
  let key = "\{ch.key()}:\{id}"
  if volume_elem_cache.get(key) is Some(cached) {
    return cached
  }
  let elems = if volume_settable(id, ch, 0U) {
    [0U]
  } else {
    [1U, 2U].filter(fn(e) { volume_settable(id, ch, e) })
  }
  volume_elem_cache.set(key, elems)
  elems
}

///|
/// Read a device's volume scalar (0.0–1.0) in the channel's scope, averaging
/// channel elements when there's no main element. `None` = not adjustable.
pub fn audio_device_volume(ch : @core.Channel, id : UInt32) -> Double? {
  let elements = volume_elements(id, ch)
  let mut sum = 0.0
  let mut n = 0
  for e in elements {
    // `VolumeScalar` is a Float32; the u32 accessor reads the same 4 bytes.
    if @CoreAudio.audio_get_property_u32(id, volume_address(ch, e))
      is Some(bits) {
      sum += Float::reinterpret_from_uint(bits).to_double()
      n += 1
    }
  }
  if n == 0 {
    None
  } else {
    Some((sum / n.to_double()).max(0.0).min(1.0))
  }
}

///|
/// Set a device's volume scalar on every element that carries it via the
/// coalesced background CoreAudio serial queue so slow USB devices (e.g.
/// 75ms+ USB Audio Control transfers) never block the main UI thread.
pub fn audio_set_device_volume(
  ch : @core.Channel,
  id : UInt32,
  volume : Double,
) -> Bool {
  let bits = Float::from_double(volume.max(0.0).min(1.0)).reinterpret_as_uint()
  let elements = volume_elements(id, ch)
  if elements.is_empty() {
    return false
  }
  for e in elements {
    @CoreAudio.audio_set_property_u32_async(id, volume_address(ch, e), bits)
  }
  true
}

///|
/// Keep exactly one set of VolumeScalar listeners per device in `ids` for `ch`:
/// listeners for devices no longer present are removed, new ones added.
pub fn audio_watch_volumes(ch : @core.Channel, ids : Array[UInt32]) -> Unit {
  let prefix = "\{ch.key()}:"
  let keep = ids.map(fn(id) { "\{prefix}\{id}" })
  let stale = volume_subs
    .keys()
    .filter(fn(k) { k.has_prefix(prefix) && !keep.contains(k) })
    .collect()
  for k in stale {
    if volume_subs.get(k) is Some(subs) {
      for sub in subs {
        sub.cancel()
      }
    }
    volume_subs.remove(k)
    volume_elem_cache.remove(k)
  }
  for i in 0..<ids.length() {
    let id = ids[i]
    if volume_subs.contains(keep[i]) {
      continue
    }
    let subs = volume_elements(id, ch).map(fn(e) {
      @CoreAudio.on_audio_property_changed(
        id,
        volume_address(ch, e),
        fn(_) { push_event(VolumeChanged(ch, id)) },
        on_main=true,
      )
    })
    volume_subs.set(keep[i], subs)
  }
}

///|
pub fn audio_default_device(ch : @core.Channel) -> UInt32 {
  let opt = match ch {
    Input => @CoreAudio.audio_default_input_device()
    Output => @CoreAudio.audio_default_output_device()
  }
  opt.unwrap_or(0U)
}

///|
pub fn audio_set_default_device(ch : @core.Channel, id : UInt32) -> Bool {
  match ch {
    Input => @CoreAudio.audio_set_default_input_device(id)
    Output => @CoreAudio.audio_set_default_output_device(id)
  }
}

///|
fn apply_tray_icon(tray : @AppKit.SystemTrayItem, mode : Int32) -> Unit {
  let symbol = if mode == 2 {
    "mic.slash"
  } else if mode == 1 {
    "mic.circle.fill"
  } else {
    "mic.fill"
  }
  if tray.set_sf_symbol(
      symbol,
      accessibility_description="MacAudioFixer",
      template=true,
    ) {
    tray.set_title("")
  } else {
    tray.set_title(if mode == 2 { "⊘" } else { "🎙" })
  }
  tray.set_appears_disabled(mode == 2)
}

///|
fn show_tray_context_menu(tray : @AppKit.SystemTrayItem) -> Unit {
  let menu = @AppKit.NSMenu::new_popup(title="MacAudioFixer")
  let subs : Array[@Objc2Runtime.Subscription] = []
  let pause_item = @AppKit.NSMenuItem::alloc().init_with_title(
    if tray_mode.val == 2 {
      "Resume"
    } else {
      "Pause"
    },
    action=None,
    key_equivalent="",
  )
  subs.push(pause_item.on_action(fn(_) { push_event(TrayPause) }))
  menu.add_item(pause_item)

  let login_item = @AppKit.NSMenuItem::alloc().init_with_title(
    "Launch at Login",
    action=None,
    key_equivalent="",
  )
  login_item.set_state(if tray_login_enabled.val { 1L } else { 0L })
  subs.push(login_item.on_action(fn(_) { push_event(TrayLogin) }))
  menu.add_item(login_item)

  menu.add_separator()

  let quit_item = @AppKit.NSMenuItem::alloc().init_with_title(
    "Quit MacAudioFixer",
    action=None,
    key_equivalent="q",
  )
  subs.push(quit_item.on_action(fn(_) { push_event(TrayQuit) }))
  menu.add_item(quit_item)

  tray.popup_menu(menu)
  for sub in subs {
    sub.cancel()
  }
}

///|
pub fn status_install() -> Unit {
  register_bundled_fonts()
  if tray_item.val is Some(_) {
    return
  }
  let tray = @AppKit.SystemTrayItem::new()
  apply_tray_icon(tray, 0)
  ignore(
    tray.on_click_event(fn(ev) {
      if ev.is_right_click {
        show_tray_context_menu(tray)
      } else if ev.option_pressed {
        push_event(TrayOptionClick)
      } else {
        push_event(TrayClick)
      }
    }),
  )
  tray_item.val = Some(tray)
}

///|
pub fn status_set_state(
  mode : Int32,
  login_enabled : Bool,
  tooltip : String,
) -> Unit {
  let mode_changed = tray_mode.val != mode
  let tip_changed = tray_last_tooltip.val != tooltip
  tray_mode.val = mode
  tray_login_enabled.val = login_enabled
  tray_last_tooltip.val = tooltip
  if !mode_changed && !tip_changed {
    return
  }
  match tray_item.val {
    Some(tray) => {
      if mode_changed {
        apply_tray_icon(tray, mode)
      }
      if tip_changed {
        tray.set_tooltip(Some(tooltip))
      }
    }
    None => ()
  }
}

///|
pub fn status_anchor_rect() -> (Double, Double, Double, Double)? {
  match tray_item.val {
    Some(tray) =>
      match tray.anchor_rect() {
        Some(r) => Some((r.origin.x, r.origin.y, r.size.width, r.size.height))
        None => None
      }
    None => None
  }
}

///|
fn launch_agent_path() -> String {
  let home = @Foundation.ns_home_directory()
  "\{home}/Library/LaunchAgents/app.macaudiofixer.plist"
}

///|
fn launch_executable_path() -> String {
  let fm = @Foundation.NSFileManager::default_manager()
  let installed = "/Applications/MacAudioFixer.app/Contents/MacOS/MacAudioFixer"
  if fm.is_executable_file_at_path(installed) {
    return installed
  }
  match @Foundation.NSBundle::main_bundle().executable_path() {
    Some(p) if !p.is_empty() => p
    _ => installed
  }
}

///|
fn run_launchctl(args : Array[String]) -> Unit {
  let task = @Foundation.NSTask::new()
  task.set_executable_url(Some(@Foundation.NSURL::file_path("/bin/launchctl")))
  task.set_arguments(
    Some(
      @Foundation.NSArrayOf::from_array(
        args.map(fn(a) { @Foundation.NSString::from_view(a) }),
      ),
    ),
  )
  task.launch_and_return_error() catch {
    _ => return
  }
  task.wait_until_exit()
}

///|
pub fn login_is_enabled() -> Bool {
  @Foundation.NSFileManager::default_manager().file_exists_at_path(
    launch_agent_path(),
  )
}

///|
fn xml_escape(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    match ch {
      '&' => buf.write_string("&amp;")
      '<' => buf.write_string("&lt;")
      '>' => buf.write_string("&gt;")
      '"' => buf.write_string("&quot;")
      '\'' => buf.write_string("&apos;")
      _ => buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
pub fn login_set_enabled(on : Bool) -> Bool {
  let path = launch_agent_path()
  let fm = @Foundation.NSFileManager::default_manager()
  if !on {
    run_launchctl(["unload", path])
    fm.remove_item_at_path(path) catch {
      _ => ()
    }
    return true
  }
  let dir = "\{@Foundation.ns_home_directory()}/Library/LaunchAgents"
  fm.create_directory_at_path_with_intermediate_directories(dir, true) catch {
    _ => ()
  }
  let exe = xml_escape(launch_executable_path())
  let plist =
    $|<?xml version="1.0" encoding="UTF-8"?>
    $|<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    $|<plist version="1.0">
    $|<dict>
    $|  <key>Label</key>
    $|  <string>app.macaudiofixer</string>
    $|  <key>ProgramArguments</key>
    $|  <array>
    $|    <string>\{exe}</string>
    $|  </array>
    $|  <key>RunAtLoad</key>
    $|  <true/>
    $|</dict>
    $|</plist>
    $|
  let data = @Foundation.NSData::from_bytes(@utf8.encode(plist))
  if !data.write_to_file(path) {
    return false
  }
  run_launchctl(["load", "-w", path])
  true
}
