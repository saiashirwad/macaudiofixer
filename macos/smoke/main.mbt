///|
/// Standalone smoke-test and offscreen Retina screenshot runner.

///|
struct MockHost {
  defaults_set : Array[(@core.Channel, UInt32)]
  saved : Array[String]
  login_changes : Array[Bool]
  mut renders : Int32
  mut quits : Int32
}

///|
fn MockHost::new() -> MockHost {
  { defaults_set: [], saved: [], login_changes: [], renders: 0, quits: 0, }
}

///|
impl @host.Host for MockHost with fn set_system_default(self, ch, id) {
  self.defaults_set.push((ch, id))
}

///|
impl @host.Host for MockHost with fn save_config(self, toml) {
  self.saved.push(toml)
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
fn run_integration_smoke() -> Unit {
  let tmp = @host.mkdtemp("macaudiofixer-smoke") catch {
    err => {
      @sys.eprintln("Integration smoke failed: \{err}")
      @sys.exit_process(1)
      ""
    }
  }
  let cfg_path = "\{tmp}/config.toml"
  let mock = MockHost::new()
  let ctrl = @host.AppController::new(config_path=cfg_path, host=mock)

  ctrl.send(
    @core.HardwareSnapshot(
      channel=Input,
      devices=[
        { id: 10U, uid: "shure", name: "Shure MV7", transport: Usb, },
        { id: 20U, uid: "airpods", name: "AirPods Pro", transport: Bluetooth, },
      ],
      default_id=10U,
      now_ms=1000L,
      is_device_list_change=true,
    ),
  )
  ctrl.send(@core.BlockDevice(channel=Input, uid="airpods", now_ms=2000L))
  ctrl.send(@core.MoveToTop(channel=Input, uid="shure", now_ms=3000L))

  // Simulate persisted config reload in a fresh controller.
  guard mock.renders >= 3 && mock.quits == 0 && !mock.saved.is_empty() else {
    @sys.eprintln(
      "Integration smoke failed: config not persisted or renders missing",
    )
    @sys.exit_process(1)
  }
  @host.write_text_atomic(cfg_path, mock.saved[mock.saved.length() - 1]) catch {
    err => {
      @sys.eprintln("Integration smoke failed writing config: \{err}")
      @sys.exit_process(1)
    }
  }
  let ctrl2 = @host.AppController::new(config_path=cfg_path, host=mock)
  ctrl2.load_config()
  guard ctrl2.world.input.ranked.length() == 1 &&
    ctrl2.world.input.blocked.length() == 1 &&
    ctrl2.world.input.blocked[0].uid == "airpods" else {
    @sys.eprintln("Integration smoke failed: reloaded config mismatch")
    @sys.exit_process(1)
  }
  @host.rm_rf(tmp)
  println("Integration smoke ok")
}

///|
fn demo_world_base() -> @core.World {
  let w0 = @core.World::default()
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Input,
      devices=[
        { id: 10U, uid: "shure", name: "Shure MV7", transport: Usb, },
        {
          id: 20U,
          uid: "mac-mic",
          name: "MacBook Pro Mic",
          transport: BuiltIn,
        },
        { id: 25U, uid: "yeti", name: "Blue Yeti Nano", transport: Usb, },
        {
          id: 30U,
          uid: "airpods-in",
          name: "AirPods Pro",
          transport: Bluetooth,
        },
      ],
      default_id=10U,
      now_ms=100L,
      is_device_list_change=true,
    ),
  )
  // Disconnect Yeti so we show an offline device cleanly.
  let (w2, _) = @core.step(
    w1,
    HardwareSnapshot(
      channel=Input,
      devices=[
        { id: 10U, uid: "shure", name: "Shure MV7", transport: Usb, },
        {
          id: 20U,
          uid: "mac-mic",
          name: "MacBook Pro Mic",
          transport: BuiltIn,
        },
        {
          id: 30U,
          uid: "airpods-in",
          name: "AirPods Pro",
          transport: Bluetooth,
        },
      ],
      default_id=10U,
      now_ms=200L,
      is_device_list_change=true,
    ),
  )
  let (w3, _) = @core.step(
    w2,
    BlockDevice(channel=Input, uid="airpods-in", now_ms=300L),
  )
  let (w4, _) = @core.step(
    w3,
    HardwareSnapshot(
      channel=Output,
      devices=[
        {
          id: 40U,
          uid: "airpods-out",
          name: "AirPods Pro",
          transport: Bluetooth,
        },
        { id: 50U, uid: "studio", name: "Studio Display", transport: Display, },
        {
          id: 60U,
          uid: "mac-out",
          name: "MacBook Pro Speakers",
          transport: BuiltIn,
        },
      ],
      default_id=40U,
      now_ms=400L,
      is_device_list_change=true,
    ),
  )
  {
    ..w4,
    launch_at_login: true,
    popover_open: true,
    undo: None,
    status_notice: "Blocked hijack: AirPods Pro",
  }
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
    let base = demo_world_base()

    // 1. Default Input view with live active mic, offline fallback, and collapsed Blocked tray
    pop.render(base)
    let cs = pop.surface()
    if cs.frame_by_testid("popover-root") is None {
      @sys.eprintln("UI smoke failed: popover-root missing")
      @sys.exit_process(1)
    }
    if !cs.capture_window_png("\{shot_dir}/popover-input.png") {
      @sys.eprintln("UI smoke failed: capture popover-input.png")
      @sys.exit_process(1)
    }

    // 2. Dragging in progress with drop-slot indicator + expanded Blocked tray
    let w_expanded = { ..base, blocked_expanded: true, }
    pop.render(w_expanded)
    pop.send_ui(@ui.DragUpdate(uid=Some("mac-mic"), drop_slot=Some(0)))
    if !cs.capture_window_png("\{shot_dir}/popover-dragging-blocked.png") {
      @sys.eprintln("UI smoke failed: capture popover-dragging-blocked.png")
      @sys.exit_process(1)
    }
    pop.send_ui(@ui.DragUpdate(uid=None, drop_slot=None))

    // 3. Output tab with active Temporary Hold banner + Undo footer
    let (w_out, _) = @core.step(base, SelectChannel(Output))
    let (w_hold, _) = @core.step(
      w_out,
      HoldDevice(channel=Output, uid="studio"),
    )
    let w_undo : @core.World = {
      ..w_hold,
      undo: Some({
        label: "Forgot FIFINE K690 Microphone",
        channel: Input,
        prev_ranked: w_hold.input.ranked,
        prev_blocked: w_hold.input.blocked,
        prev_hold: None,
        expires_at_ms: 999999999L,
      }),
    }
    pop.render(w_undo)
    if !cs.capture_window_png("\{shot_dir}/popover-output-hold.png") {
      @sys.eprintln("UI smoke failed: capture popover-output-hold.png")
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
