///|
/// Standalone smoke-test and offscreen Retina screenshot runner.

///|
struct MockHost {
  defaults_set : Array[(@core.Channel, UInt32)]
  volumes_set : Array[(@core.Channel, UInt32, Double)]
  saved_configs : Array[String]
  saved_histories : Array[String]
  login_changes : Array[Bool]
  mut renders : Int32
  mut quits : Int32
}

///|
fn MockHost::new() -> MockHost {
  {
    defaults_set: [],
    volumes_set: [],
    saved_configs: [],
    saved_histories: [],
    login_changes: [],
    renders: 0,
    quits: 0,
  }
}

///|
impl @host.Host for MockHost with fn set_system_default(self, ch, id) {
  self.defaults_set.push((ch, id))
}

///|
impl @host.Host for MockHost with fn set_device_volume(self, ch, id, volume) {
  self.volumes_set.push((ch, id, volume))
}

///|
impl @host.Host for MockHost with fn save_config(self, toml) {
  self.saved_configs.push(toml)
}

///|
impl @host.Host for MockHost with fn save_history(self, toml) {
  self.saved_histories.push(toml)
}

///|
impl @host.Host for MockHost with fn set_launch_at_login(self, on) {
  self.login_changes.push(on)
}

///|
impl @host.Host for MockHost with fn render(self, _world) {
  self.renders += 1
}

///|
impl @host.Host for MockHost with fn quit(self) {
  self.quits += 1
}

///|
fn run_bridge_check() -> Unit {
  guard @sys.bridge_check() else {
    @sys.eprintln("Bridge check failed: CoreAudio system object unreachable")
    @sys.exit_process(1)
  }
  let ins = @sys.audio_devices(@core.Input)
  let outs = @sys.audio_devices(@core.Output)
  println(
    "Bridge check ok: \{ins.length()} input(s), \{outs.length()} output(s)",
  )
}

///|
/// Read every real device's volume through the bridge (snapshot path and the
/// direct getter). Read-only: never writes a real device's volume.
fn check_real_volumes_read_only() -> Unit {
  let mut adjustable = 0
  let mut fixed = 0
  for ch in @core.Channel::all() {
    for d in @sys.audio_devices(ch) {
      match (d.volume, @sys.audio_device_volume(ch, d.id)) {
        (Some(v), Some(_)) if v >= 0.0 && v <= 1.0 => adjustable += 1
        (None, None) => {
          fixed += 1
          println("  no volume control: \{ch.label()} \{d.name}")
        }
        (snap, direct) => {
          @sys.eprintln(
            "Integration smoke failed: \{ch.label()} \{d.name} volume snapshot and direct read disagree (\{snap is Some(_)} vs \{direct is Some(_)})",
          )
          @sys.exit_process(1)
        }
      }
    }
  }
  println(
    "Volume read ok: \{adjustable} adjustable, \{fixed} without volume control",
  )
}

///|
fn run_integration_smoke() -> Unit {
  let tmp = @host.mkdtemp("macaudiofixer-smoke") catch {
    err => {
      @sys.eprintln("Integration smoke failed: \{err}")
      @sys.exit_process(1)
      ""
    }
  }
  let cfg_path = "\{tmp}/config.toml"
  let hist_path = @host.history_path_for(cfg_path)
  let mock = MockHost::new()
  let ctrl = @host.AppController::new(config_path=cfg_path, host=mock)
  let now = @sys.now_ms()

  ctrl.send(
    @core.HardwareSnapshot(
      channel=Input,
      devices=[
        {
          id: 10U,
          uid: "shure",
          name: "Shure MV7",
          transport: Usb,
          volume: Some(0.5),
        },
        {
          id: 20U,
          uid: "airpods",
          name: "AirPods Pro",
          transport: Bluetooth,
          volume: None,
        },
      ],
      default_id=10U,
      now_ms=now - 5000L,
      is_device_list_change=true,
    ),
  )
  // Bluetooth input is quarantined on discovery, without a manual block.
  ctrl.send(
    @core.HardwareSnapshot(
      channel=Input,
      devices=[
        {
          id: 10U,
          uid: "shure",
          name: "Shure MV7",
          transport: Usb,
          volume: Some(0.5),
        },
        {
          id: 20U,
          uid: "airpods",
          name: "AirPods Pro",
          transport: Bluetooth,
          volume: None,
        },
      ],
      default_id=20U,
      now_ms=now - 1000L,
      is_device_list_change=false,
    ),
  )

  // Slider writes go through the Host (the mock here), never real hardware.
  ctrl.send(@core.UserSetVolume(channel=Input, uid="shure", volume=0.25))
  guard mock.volumes_set == [(@core.Input, 10U, 0.25)] &&
    ctrl.world.input.connected_by_uid("shure").unwrap().volume == Some(0.25) else {
    @sys.eprintln("Integration smoke failed: UserSetVolume did not reach host")
    @sys.exit_process(1)
  }
  check_real_volumes_read_only()

  guard mock.defaults_set == [(@core.Input, 10U)] &&
    mock.renders >= 3 &&
    mock.quits == 0 &&
    !mock.saved_configs.is_empty() &&
    !mock.saved_histories.is_empty() else {
    @sys.eprintln(
      "Integration smoke failed: config/history not persisted or renders missing",
    )
    @sys.exit_process(1)
  }
  @host.write_text_atomic(
    cfg_path,
    mock.saved_configs[mock.saved_configs.length() - 1],
  ) catch {
    err => {
      @sys.eprintln("Integration smoke failed writing config: \{err}")
      @sys.exit_process(1)
    }
  }
  @host.write_text_atomic(
    hist_path,
    mock.saved_histories[mock.saved_histories.length() - 1],
  ) catch {
    err => {
      @sys.eprintln("Integration smoke failed writing history: \{err}")
      @sys.exit_process(1)
    }
  }
  let ctrl2 = @host.AppController::new(config_path=cfg_path, host=mock)
  ctrl2.load_config()
  ctrl2.load_history()
  guard ctrl2.world.input.ranked.length() == 1 &&
    ctrl2.world.input.blocked.length() == 1 &&
    ctrl2.world.input.blocked[0].uid == "airpods" &&
    ctrl2.world.history.iter().any(fn(e) { e.kind == TakeoverBlocked }) else {
    @sys.eprintln("Integration smoke failed: reloaded config/history mismatch")
    @sys.exit_process(1)
  }
  @host.rm_rf(tmp)
  println("Integration smoke ok")
}

///|
/// UTC timestamp on Saturday (day=0) or Sunday (day=1) matching `events.html`
/// (`2026-12-05` = Saturday, `2026-12-06` = Sunday).
fn at_utc(day : Int32, hour : Int32, min : Int32, sec~ : Int32 = 0) -> Int64 {
  let sat_day : Int64 = 20792L
  let total_sec = (sat_day + day.to_int64()) * 86_400L +
    hour.to_int64() * 3600L +
    min.to_int64() * 60L +
    sec.to_int64()
  total_sec * 1000L
}

///|
fn mk_ev(
  time_ms : Int64,
  channel : @core.Channel,
  kind : @core.RoutingEventKind,
  device_uid : String,
  device_name : String,
  in_live : String?,
  in_hold : String?,
  in_conn : Array[String],
  out_live : String?,
  out_hold : String?,
  out_conn : Array[String],
) -> @core.RoutingEvent {
  {
    time_ms,
    channel,
    kind,
    device_uid,
    device_name,
    input_snap: {
      live_uid: in_live,
      hold_uid: in_hold,
      connected_uids: in_conn,
    },
    output_snap: {
      live_uid: out_live,
      hold_uid: out_hold,
      connected_uids: out_conn,
    },
  }
}

///|
fn demo_world_busy_morning() -> (@core.World, Int64) {
  let shure : @core.ConnectedDevice = {
    id: 10U,
    uid: "shure",
    name: "Shure MV7",
    transport: Usb,
    volume: Some(0.72),
  }
  let mbmic : @core.ConnectedDevice = {
    id: 20U,
    uid: "mbmic",
    name: "MacBook Pro Mic",
    transport: BuiltIn,
    volume: Some(0.45),
  }
  let podsmic : @core.ConnectedDevice = {
    id: 30U,
    uid: "podsmic",
    name: "AirPods Pro",
    transport: Bluetooth,
    volume: Some(0.9),
  }
  let pods : @core.ConnectedDevice = {
    id: 40U,
    uid: "pods",
    name: "AirPods Pro",
    transport: Bluetooth,
    volume: Some(0.62),
  }
  let studio : @core.ConnectedDevice = {
    id: 50U,
    uid: "studio",
    name: "Studio Display",
    transport: Display,
    volume: None,
  }
  let spk : @core.ConnectedDevice = {
    id: 60U,
    uid: "spk",
    name: "MacBook Pro Speakers",
    transport: BuiltIn,
    volume: Some(0.35),
  }
  let history : Array[@core.RoutingEvent] = [
    mk_ev(
      at_utc(1, 7, 12),
      Input,
      Switched,
      "shure",
      "Shure MV7",
      Some("shure"),
      None,
      ["shure", "mbmic"],
      Some("studio"),
      None,
      ["studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 11),
      Input,
      Disconnected,
      "shure",
      "Shure MV7",
      Some("mbmic"),
      None,
      ["mbmic"],
      Some("studio"),
      None,
      ["studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 18),
      Input,
      Connected,
      "shure",
      "Shure MV7",
      Some("shure"),
      None,
      ["shure", "mbmic"],
      Some("studio"),
      None,
      ["studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 34),
      Input,
      TakeoverBlocked,
      "podsmic",
      "AirPods Pro",
      Some("shure"),
      None,
      ["shure", "mbmic", "podsmic"],
      Some("pods"),
      None,
      ["pods", "studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 46),
      Output,
      HoldStarted,
      "studio",
      "Studio Display",
      Some("shure"),
      None,
      ["shure", "mbmic", "podsmic"],
      Some("studio"),
      Some("studio"),
      ["pods", "studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 52),
      Output,
      HoldEnded,
      "studio",
      "Studio Display",
      Some("shure"),
      None,
      ["shure", "mbmic", "podsmic"],
      Some("pods"),
      None,
      ["pods", "studio", "spk"],
    ),
  ]
  let world : @core.World = {
    input: {
      ranked: [
        { uid: "shure", name: "Shure MV7", },
        { uid: "mbmic", name: "MacBook Pro Mic", },
        { uid: "yeti", name: "Blue Yeti Nano", },
      ],
      blocked: [{ uid: "podsmic", name: "AirPods Pro", }],
      connected: [shure, mbmic, podsmic],
      current_default_id: 10U,
      hold_uid: None,
      last_hardware_change_ms: at_utc(1, 9, 34),
      initialized: true,
    },
    output: {
      ranked: [
        { uid: "pods", name: "AirPods Pro", },
        { uid: "studio", name: "Studio Display", },
        { uid: "spk", name: "MacBook Pro Speakers", },
      ],
      blocked: [{ uid: "lg", name: "LG UltraFine", }],
      connected: [pods, studio, spk],
      current_default_id: 40U,
      hold_uid: None,
      last_hardware_change_ms: at_utc(1, 9, 34),
      initialized: true,
    },
    active_channel: Input,
    paused: false,
    launch_at_login: true,
    popover_open: true,
    blocked_expanded: false,
    status_notice: "",
    undo: None,
    history,
  }
  (world, at_utc(1, 10, 0))
}

///|
fn demo_world_held_output() -> (@core.World, Int64) {
  let (base, now) = demo_world_busy_morning()
  let (held, _) = @core.step(
    base,
    HoldDevice(channel=Output, uid="studio", now_ms=at_utc(1, 9, 55)),
  )
  (held, now)
}

///|
fn demo_world_drag_to_block() -> (@core.World, Int64, @ui.DragPreview) {
  let (base, now) = demo_world_busy_morning()
  // Remove Output's blocked device so the dashed "Drop to block" slot appears while dragging.
  let clean_out : @core.World = {
    ..base,
    output: { ..base.output, blocked: [], },
  }
  let sec = @ui.compute_layout(clean_out, None, committed=true).output
  let drag : @ui.DragPreview = {
    channel: Output,
    uid: "spk",
    from_zone: Rank,
    from_index: 2,
    pointer_y: sec.rank_end_y + 13.0,
    target_zone: Block,
    target_index: 0,
  }
  (clean_out, now, drag)
}

///|
/// Output's AirPods slider mid-drag at 80% (world already reflects the write).
fn demo_world_slider_drag() -> (@core.World, Int64) {
  let (base, now) = demo_world_busy_morning()
  let (w, _) = @core.step(
    base,
    UserSetVolume(channel=Output, uid="pods", volume=0.8),
  )
  (w, now)
}

///|
fn demo_world_takeover_burst() -> (@core.World, Int64) {
  let (base, now) = demo_world_busy_morning()
  let burst_history : Array[@core.RoutingEvent] = [
    mk_ev(
      at_utc(1, 7, 12),
      Input,
      Switched,
      "shure",
      "Shure MV7",
      Some("shure"),
      None,
      ["shure", "mbmic"],
      Some("studio"),
      None,
      ["studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 57, sec=0),
      Input,
      TakeoverBlocked,
      "podsmic",
      "AirPods Pro",
      Some("shure"),
      None,
      ["shure", "mbmic", "podsmic"],
      Some("pods"),
      None,
      ["pods", "studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 57, sec=15),
      Input,
      TakeoverBlocked,
      "podsmic",
      "AirPods Pro",
      Some("shure"),
      None,
      ["shure", "mbmic", "podsmic"],
      Some("pods"),
      None,
      ["pods", "studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 57, sec=30),
      Input,
      TakeoverBlocked,
      "podsmic",
      "AirPods Pro",
      Some("shure"),
      None,
      ["shure", "mbmic", "podsmic"],
      Some("pods"),
      None,
      ["pods", "studio", "spk"],
    ),
    mk_ev(
      at_utc(1, 9, 57, sec=45),
      Input,
      TakeoverBlocked,
      "podsmic",
      "AirPods Pro",
      Some("shure"),
      None,
      ["shure", "mbmic", "podsmic"],
      Some("pods"),
      None,
      ["pods", "studio", "spk"],
    ),
  ]
  ({ ..base, history: burst_history, }, now)
}

///|
fn run_ui_smoke(app : @AppKit.NSApplication, args : Array[String]) -> Unit {
  let mut shot_dir = ""
  let mut temporary_dir = false
  for i in 0..<args.length() {
    if args[i] == "--screenshot" && i + 1 < args.length() {
      shot_dir = args[i + 1]
      break
    }
  }
  if shot_dir.is_empty() {
    shot_dir = @host.mkdtemp("macaudiofixer-ui-shots") catch { _ => "/tmp" }
    temporary_dir = shot_dir != "/tmp"
  } else {
    @host.mkdir_p(shot_dir) catch {
      _ => ()
    }
  }

  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )

  let pop = @host.Popover::new(app, emit=fn(_out) { () }, offscreen=true)
  let timers = @host.Timers::new()

  timers.after(0.15, fn() {
    let cs = pop.surface()

    let expect = fn(ok : Bool, what : String) {
      if !ok {
        @sys.eprintln("UI smoke failed: \{what}")
        @sys.exit_process(1)
      }
    }

    // 1. Normal state: sliders at varied volumes, Studio Display has none.
    let (w_normal, now_normal) = demo_world_busy_morning()
    pop.render_at(w_normal, now_ms=now_normal, tz_offset_min=0)
    expect(
      cs.frame_by_testid("popover-root") is Some(_),
      "popover-root missing",
    )
    expect(
      cs.frame_by_testid("slider-fill-output-pods") is Some(_),
      "live output slider missing",
    )
    expect(
      cs.frame_by_testid("slider-fill-output-studio") is None,
      "slider drawn for a device without volume",
    )
    expect(
      cs.frame_by_testid("slider-fill-input-podsmic") is None,
      "slider drawn on a blocked row",
    )
    if !cs.capture_window_png("\{shot_dir}/popover-normal.png") {
      @sys.eprintln("UI smoke failed: capture popover-normal.png")
      @sys.exit_process(1)
    }

    for (theme, suffix) in [(@ui.Light, "light"), (@ui.Dark, "dark")] {
      pop.render_at(w_normal, now_ms=now_normal, tz_offset_min=0, theme~)
      expect(
        cs.capture_window_png("\{shot_dir}/popover-\{suffix}.png"),
        "capture \{suffix}",
      )
    }

    // An offline first preference, long device names and both slider endpoints.
    let mic = {
      ..w_normal.input.connected[1],
      name: "MacBook Pro Microphone",
      volume: Some(0.28),
    }
    let phone = {
      ..mic,
      uid: "phone",
      name: "iPhone Microphone",
      id: 21U,
      volume: None,
    }
    let headset = {
      ..w_normal.output.connected[0],
      name: "Rockerz 110",
      volume: Some(0.06),
    }
    let speakers = { ..w_normal.output.connected[2], volume: Some(1.0), }
    let desk = {
      ..w_normal,
      history: [],
      input: {
        ..w_normal.input,
        current_default_id: mic.id,
        connected: [mic, phone, headset],
        blocked: [{ uid: headset.uid, name: headset.name, }],
        ranked: [
          { uid: "usb", name: "FIFINE K690 Microphone", },
          { uid: mic.uid, name: mic.name, },
          { uid: phone.uid, name: phone.name, },
          { uid: "cam", name: "Brio 100", },
        ],
      },
      output: {
        ..w_normal.output,
        connected: [headset, speakers],
        blocked: [],
        ranked: [
          { uid: headset.uid, name: headset.name, },
          { uid: speakers.uid, name: speakers.name, },
          { uid: "usb", name: "Pebble V3", },
          { uid: "display", name: "VG280K", },
          { uid: "monitor", name: "FIFINE K690 Microphone", },
        ],
      },
    }
    for (theme, suffix) in [(@ui.Light, "light"), (@ui.Dark, "dark")] {
      pop.render_at(desk, now_ms=now_normal, tz_offset_min=0, theme~)
      expect(
        cs.capture_window_png("\{shot_dir}/desk-\{suffix}.png"),
        "capture desk \{suffix}",
      )
    }

    for
      (screen, name) in [
        (@ui.Quick(None), "quick"),
        (@ui.Quick(Some(Output)), "outputs"),
        (@ui.Quick(Some(Input)), "inputs"),
      ] {
      pop.render_at(
        desk,
        now_ms=now_normal,
        tz_offset_min=0,
        theme=Light,
        page=screen,
      )
      expect(cs.text_by_testid("current-input") == Some(mic.name), "active mic")
      expect(
        cs.frame_by_testid("choice-input-\{headset.uid}") is None,
        "headset offered as mic",
      )
      expect(
        cs.capture_window_png("\{shot_dir}/\{name}.png"),
        "capture \{name}",
      )
    }
    // 2. Held output (Studio Display held, Back to auto pill in Output header)
    let (w_held, now_held) = demo_world_held_output()
    pop.render_at(w_held, now_ms=now_held, tz_offset_min=0)
    if cs.frame_by_testid("back-to-auto-output") is None {
      @sys.eprintln("UI smoke failed: back-to-auto-output missing")
      @sys.exit_process(1)
    }
    if !cs.capture_window_png("\{shot_dir}/popover-held-output.png") {
      @sys.eprintln("UI smoke failed: capture popover-held-output.png")
      @sys.exit_process(1)
    }

    // 3. Dragging the AirPods output slider: footer reports the volume.
    let (w_slide, now_slide) = demo_world_slider_drag()
    pop.render_at(w_slide, now_ms=now_slide, tz_offset_min=0)
    pop.send_ui(@ui.VolumeDrag(Output, "pods", 0.8))
    expect(
      cs.text_by_testid("footer-status") == Some("AirPods Pro volume · 80%"),
      "slider drag footer: \{cs.text_by_testid("footer-status").unwrap_or("")}",
    )
    if !cs.capture_window_png("\{shot_dir}/popover-slider-drag.png") {
      @sys.eprintln("UI smoke failed: capture popover-slider-drag.png")
      @sys.exit_process(1)
    }
    pop.send_ui(@ui.VolumeDragEnd)
    pop.send_ui(@ui.SetHover(None))

    // 4. Dragging-to-block (Output has no blocked rows, dashed "Drop to block" slot active)
    let (w_drag, now_drag, drag) = demo_world_drag_to_block()
    pop.render_at(w_drag, now_ms=now_drag, tz_offset_min=0, drag=Some(drag))
    if cs.frame_by_testid("drop-to-block-output") is None {
      @sys.eprintln("UI smoke failed: drop-to-block-output missing")
      @sys.exit_process(1)
    }
    if !cs.capture_window_png("\{shot_dir}/popover-drag-block.png") {
      @sys.eprintln("UI smoke failed: capture popover-drag-block.png")
      @sys.exit_process(1)
    }

    // 5. Takeover burst: footer counts the 4 attempts.
    let (w_burst, now_burst) = demo_world_takeover_burst()
    pop.render_at(w_burst, now_ms=now_burst, tz_offset_min=0)
    expect(
      cs.text_by_testid("footer-status") ==
      Some("Kept AirPods Pro from taking the mic 4× · 9:57"),
      "burst footer: \{cs.text_by_testid("footer-status").unwrap_or("")}",
    )
    if !cs.capture_window_png("\{shot_dir}/popover-burst.png") {
      @sys.eprintln("UI smoke failed: capture popover-burst.png")
      @sys.exit_process(1)
    }

    if temporary_dir {
      @host.rm_rf(shot_dir)
    }
    pop.close()
    println("UI smoke ok")
    @sys.exit_process(0)
  })

  app.run()
}

///|
fn main {
  let raw_args = @Foundation.NSProcessInfo::process_info().arguments()
  let args : Array[String] = []
  for i in 0..<raw_args.len() {
    let s_opt : @Foundation.NSString? = raw_args.get_as(i)
    if s_opt is Some(s) {
      args.push(s.to_string())
    }
  }
  for arg in args {
    if arg == "--bridge-check" {
      run_bridge_check()
      return
    }
    if arg == "--integration-smoke" {
      run_integration_smoke()
      return
    }
    if arg == "--ui-smoke" {
      run_ui_smoke(@AppKit.ns_app(), args)
      return
    }
  }
  @sys.eprintln(
    "Usage: smoke [--bridge-check | --integration-smoke | --ui-smoke [--screenshot DIR]]",
  )
  @sys.exit_process(2)
}
