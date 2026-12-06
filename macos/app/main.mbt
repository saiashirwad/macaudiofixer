///|
/// Production entry point for MacAudioFixer.app (menu-bar accessory app).

///|
fn main {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )

  let config_path = @host.default_config_path()
  let live = @host.LiveHost::new(app, config_path~)
  let ctrl = @host.AppController::new(config_path~, host=live)
  let popover = @host.Popover::new(app, emit=fn(out) { ctrl.handle_ui_out(out) })
  live.set_popover(popover)

  let subs : Array[@Objc2Runtime.Subscription] = []
  subs.push(
    @Foundation.NSNotificationCenter::default_center().on_notification(
      "MacAudioFixerBridgeEventsReady",
      fn(_note) {
        for ev in @sys.drain_events() {
          match ev {
            AudioDevicesChanged =>
              ctrl.sync_all_hardware(is_device_list_change=true)
            DefaultInputChanged =>
              ctrl.sync_hardware(@core.Input, is_device_list_change=false)
            DefaultOutputChanged =>
              ctrl.sync_hardware(@core.Output, is_device_list_change=false)
            VolumeChanged(ch, id) => ctrl.refresh_volume(ch, id)
            TrayClick => ctrl.toggle_popover()
            TrayOptionClick | TrayPause =>
              ctrl.send(@core.TogglePaused(now_ms=0L))
            TrayLogin =>
              ctrl.send(@core.SetLaunchAtLogin(!ctrl.world.launch_at_login))
            TrayQuit => app.terminate()
          }
        }
      },
    ),
  )

  @sys.status_install()
  @sys.audio_install()
  ctrl.load_config()
  ctrl.load_history()
  ctrl.send(@core.SyncLaunchAtLogin(@sys.login_is_enabled()))
  ctrl.sync_all_hardware(is_device_list_change=true)

  let timers = @host.Timers::new()
  let tick_count : Ref[Int32] = { val: 0, }
  ignore(
    timers.every(1.0, fn(_t) {
      tick_count.val += 1
      if ctrl.world.undo is Some(_) {
        ctrl.send(@core.Tick(now_ms=@sys.now_ms()))
      } else if ctrl.world.popover_open && tick_count.val % 30 == 0 {
        popover.render(ctrl.world)
      }
    }),
  )

  app.run()
  ignore(subs)
  timers.invalidate_all()
}
