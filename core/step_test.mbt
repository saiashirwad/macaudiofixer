///|
/// Pure unit tests for MacAudioFixer's priority ladder, hijack defense,
/// temporary hold, drag-and-drop moves, blocking, offline forget, undo,
/// and TOML config round-trip.

///|
fn dev(
  id : UInt32,
  uid : String,
  name : String,
  transport~ : @core.Transport = BuiltIn,
) -> @core.ConnectedDevice {
  { id, uid, name, transport, }
}

///|
test "first launch preserves current macOS default at #1" {
  let w0 = @core.World::default()
  let devices = [
    dev(10U, "mac-mic", "MacBook Pro Mic", transport=BuiltIn),
    dev(20U, "shure", "Shure MV7", transport=Usb),
  ]
  let (w1, eff) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Input,
      devices~,
      default_id=20U,
      now_ms=1000L,
      is_device_list_change=true,
    ),
  )
  assert_eq(w1.input.ranked.length(), 2)
  assert_eq(w1.input.ranked[0].uid, "shure")
  assert_eq(w1.input.ranked[1].uid, "mac-mic")
  assert_eq(eff, [PersistConfig])
}

///|
test "bluetooth mic hijack during settle window snaps back to #1" {
  let w0 = @core.World::default()
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Input,
      devices=[dev(10U, "shure", "Shure MV7", transport=Usb)],
      default_id=10U,
      now_ms=1000L,
      is_device_list_change=true,
    ),
  )
  let (w2, eff2) = @core.step(
    w1,
    HardwareSnapshot(
      channel=Input,
      devices=[
        dev(10U, "shure", "Shure MV7", transport=Usb),
        dev(30U, "airpods", "AirPods Pro", transport=Bluetooth),
      ],
      default_id=30U,
      now_ms=5000L,
      is_device_list_change=true,
    ),
  )
  assert_eq(w2.input.ranked[0].uid, "shure")
  assert_eq(w2.input.ranked[1].uid, "airpods")
  assert_eq(w2.input.current_default_id, 10U)
  assert_eq(eff2, [
    PersistConfig,
    SetSystemDefault(channel=Input, device_id=10U),
  ])

  let (w3, eff3) = @core.step(
    w2,
    HardwareSnapshot(
      channel=Input,
      devices=w2.input.connected,
      default_id=30U,
      now_ms=6200L,
      is_device_list_change=false,
    ),
  )
  assert_eq(w3.input.current_default_id, 10U)
  assert_eq(eff3, [SetSystemDefault(channel=Input, device_id=10U)])
}

///|
test "quiet external switch after settle window adopts Temporary Hold instead of fighting" {
  let w0 = @core.World::default()
  let devices = [
    dev(10U, "shure", "Shure MV7", transport=Usb),
    dev(20U, "mac-mic", "MacBook Pro Mic", transport=BuiltIn),
  ]
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Input,
      devices~,
      default_id=10U,
      now_ms=1000L,
      is_device_list_change=true,
    ),
  )
  let (w2, eff2) = @core.step(
    w1,
    HardwareSnapshot(
      channel=Input,
      devices~,
      default_id=20U,
      now_ms=11000L,
      is_device_list_change=false,
    ),
  )
  assert_eq(eff2, [])
  assert_eq(w2.input.hold_uid, Some("mac-mic"))
  assert_eq(w2.input.ranked[0].uid, "shure")

  let (w3, eff3) = @core.step(
    w2,
    HardwareSnapshot(
      channel=Input,
      devices=[dev(10U, "shure", "Shure MV7", transport=Usb)],
      default_id=10U,
      now_ms=20000L,
      is_device_list_change=true,
    ),
  )
  assert_eq(w3.input.hold_uid, None)
  assert_eq(eff3, [])
}

///|
test "blocked device is quarantined out of ladder and always rejected even after settle" {
  let w0 = @core.World::default()
  let devices = [
    dev(10U, "shure", "Shure MV7", transport=Usb),
    dev(30U, "airpods", "AirPods Pro", transport=Bluetooth),
  ]
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Input,
      devices~,
      default_id=10U,
      now_ms=1000L,
      is_device_list_change=true,
    ),
  )
  let (w2, eff2) = @core.step(
    w1,
    BlockDevice(channel=Input, uid="airpods", now_ms=2000L),
  )
  assert_eq(w2.input.ranked.length(), 1)
  assert_eq(w2.input.blocked.length(), 1)
  assert_eq(w2.input.blocked[0].uid, "airpods")
  assert_eq(eff2, [PersistConfig])

  let (w3, eff3) = @core.step(
    w2,
    HardwareSnapshot(
      channel=Input,
      devices~,
      default_id=30U,
      now_ms=32000L,
      is_device_list_change=false,
    ),
  )
  assert_eq(w3.input.current_default_id, 10U)
  assert_eq(eff3, [SetSystemDefault(channel=Input, device_id=10U)])

  let (w4, _) = @core.step(
    w3,
    UnblockDevice(channel=Input, uid="airpods", now_ms=33000L),
  )
  assert_eq(w4.input.blocked.length(), 0)
  assert_eq(w4.input.ranked.length(), 2)
  assert_eq(w4.input.ranked[1].uid, "airpods")
}

///|
test "move up, move down, move to top, drag to index, and undo" {
  let w0 = @core.World::default()
  let devices = [
    dev(1U, "a", "Alpha"),
    dev(2U, "b", "Beta"),
    dev(3U, "c", "Gamma"),
  ]
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Output,
      devices~,
      default_id=1U,
      now_ms=100L,
      is_device_list_change=true,
    ),
  )
  let (w2, _) = @core.step(w1, MoveUp(channel=Output, uid="c", now_ms=200L))
  assert_eq(w2.output.ranked.map(fn(e) { e.uid }), ["a", "c", "b"])

  let (w3, eff3) = @core.step(
    w2,
    MoveToTop(channel=Output, uid="b", now_ms=300L),
  )
  assert_eq(w3.output.ranked.map(fn(e) { e.uid }), ["b", "a", "c"])
  assert_eq(eff3, [
    PersistConfig,
    SetSystemDefault(channel=Output, device_id=2U),
  ])

  let (w4, eff4) = @core.step(
    w3,
    MoveToIndex(channel=Output, uid="b", index=2, now_ms=400L),
  )
  assert_eq(w4.output.ranked.map(fn(e) { e.uid }), ["a", "c", "b"])
  assert_eq(eff4, [
    PersistConfig,
    SetSystemDefault(channel=Output, device_id=1U),
  ])

  let (w5, eff5) = @core.step(w4, Undo)
  assert_eq(w5.output.ranked.map(fn(e) { e.uid }), ["b", "a", "c"])
  assert_eq(eff5, [
    PersistConfig,
    SetSystemDefault(channel=Output, device_id=2U),
  ])
  assert_eq(w5.undo, None)
}

///|
test "forget removes offline device only and supports undo" {
  let w0 = @core.World::default()
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Output,
      devices=[dev(1U, "a", "Desk Speakers"), dev(2U, "b", "Hotel TV")],
      default_id=1U,
      now_ms=100L,
      is_device_list_change=true,
    ),
  )
  let (w_no, eff_no) = @core.step(
    w1,
    ForgetDevice(channel=Output, uid="b", now_ms=200L),
  )
  assert_eq(eff_no, [])
  assert_eq(w_no.output.ranked.length(), 2)

  let (w2, _) = @core.step(
    w1,
    HardwareSnapshot(
      channel=Output,
      devices=[dev(1U, "a", "Desk Speakers")],
      default_id=1U,
      now_ms=300L,
      is_device_list_change=true,
    ),
  )
  let (w3, eff3) = @core.step(
    w2,
    ForgetDevice(channel=Output, uid="b", now_ms=400L),
  )
  assert_eq(eff3, [PersistConfig])
  assert_eq(w3.output.ranked.length(), 1)
  assert_true(w3.undo is Some(_))

  let (w4, _) = @core.step(w3, Undo)
  assert_eq(w4.output.ranked.length(), 2)
  assert_eq(w4.output.ranked[1].uid, "b")
}

///|
test "all connected devices blocked leaves current default untouched" {
  let w0 = @core.World::default()
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Input,
      devices=[dev(1U, "airpods", "AirPods Pro", transport=Bluetooth)],
      default_id=1U,
      now_ms=100L,
      is_device_list_change=true,
    ),
  )
  let (w2, eff2) = @core.step(
    w1,
    BlockDevice(channel=Input, uid="airpods", now_ms=200L),
  )
  assert_true(w2.input.is_all_connected_blocked())
  assert_eq(eff2, [PersistConfig])
}

///|
test "config TOML round-trip preserves ranked, blocked, escaping, and paused" {
  let cfg : @core.SavedConfig = {
    input_ranked: [{ uid: "usb:1", name: "Shure \"MV7\" Mic", }],
    input_blocked: [{ uid: "bt:2", name: "AirPods\\Pro", }],
    output_ranked: [
      { uid: "disp:1", name: "Studio Display", },
      { uid: "bt:2", name: "AirPods Pro", },
    ],
    output_blocked: [],
    paused: true,
  }
  let text = @core.serialize_config(cfg)
  let parsed = @core.parse_config(text)
  assert_eq(parsed, cfg)
}
