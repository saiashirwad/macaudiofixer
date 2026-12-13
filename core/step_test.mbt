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
  volume~ : Double? = None,
) -> @core.ConnectedDevice {
  { id, uid, name, transport, volume, }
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
  assert_eq(eff, [PersistConfig, PersistHistory])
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
  assert_eq(w2.input.blocked[0].uid, "airpods")
  assert_eq(w2.input.current_default_id, 10U)
  assert_eq(eff2, [
    PersistConfig,
    SetSystemDefault(channel=Input, device_id=10U),
    PersistHistory,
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
  assert_eq(eff3, [
    SetSystemDefault(channel=Input, device_id=10U),
    PersistHistory,
  ])
}

///|
test "quiet external output switch after settle window adopts Temporary Hold instead of fighting" {
  let w0 = @core.World::default()
  let devices = [
    dev(10U, "shure", "Shure MV7", transport=Usb),
    dev(20U, "mac-mic", "MacBook Pro Mic", transport=BuiltIn),
  ]
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Output,
      devices~,
      default_id=10U,
      now_ms=1000L,
      is_device_list_change=true,
    ),
  )
  let (w2, eff2) = @core.step(
    w1,
    HardwareSnapshot(
      channel=Output,
      devices~,
      default_id=20U,
      now_ms=11000L,
      is_device_list_change=false,
    ),
  )
  assert_eq(eff2, [PersistHistory])
  assert_eq(w2.output.hold_uid, Some("mac-mic"))
  assert_eq(w2.output.ranked[0].uid, "shure")

  let (w3, eff3) = @core.step(
    w2,
    HardwareSnapshot(
      channel=Output,
      devices=[dev(10U, "shure", "Shure MV7", transport=Usb)],
      default_id=10U,
      now_ms=20000L,
      is_device_list_change=true,
    ),
  )
  assert_eq(w3.output.hold_uid, None)
  assert_eq(eff3, [PersistHistory])
}

///|
test "blocked device is quarantined out of ladder and always rejected even after settle" {
  let w0 = @core.World::default()
  let devices = [
    dev(10U, "shure", "Shure MV7", transport=Usb),
    dev(30U, "camera", "USB Camera", transport=Usb),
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
    BlockDevice(channel=Input, uid="camera", now_ms=2000L),
  )
  assert_eq(w2.input.ranked.length(), 1)
  assert_eq(w2.input.blocked.length(), 1)
  assert_eq(w2.input.blocked[0].uid, "camera")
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
  assert_eq(eff3, [
    SetSystemDefault(channel=Input, device_id=10U),
    PersistHistory,
  ])

  let (w4, _) = @core.step(
    w3,
    UnblockDevice(channel=Input, uid="camera", now_ms=33000L),
  )
  assert_eq(w4.input.blocked.length(), 0)
  assert_eq(w4.input.ranked.length(), 2)
  assert_eq(w4.input.ranked[1].uid, "camera")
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
    PersistHistory,
  ])

  let (w4, eff4) = @core.step(
    w3,
    MoveToIndex(channel=Output, uid="b", index=2, now_ms=400L),
  )
  assert_eq(w4.output.ranked.map(fn(e) { e.uid }), ["a", "c", "b"])
  assert_eq(eff4, [
    PersistConfig,
    SetSystemDefault(channel=Output, device_id=1U),
    PersistHistory,
  ])

  let (w5, eff5) = @core.step(w4, Undo(now_ms=500L))
  assert_eq(w5.output.ranked.map(fn(e) { e.uid }), ["b", "a", "c"])
  assert_eq(eff5, [
    PersistConfig,
    SetSystemDefault(channel=Output, device_id=2U),
    PersistHistory,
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

  let (w4, _) = @core.step(w3, Undo(now_ms=500L))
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
      devices=[dev(1U, "airpods", "USB Camera", transport=Usb)],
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

///|
test "step emits RoutingEvent for connected, disconnected, switched, takeover_blocked, hold_started, hold_ended" {
  let w0 = @core.World::default()
  let shure = dev(10U, "shure", "Shure MV7", transport=Usb)
  let mic = dev(20U, "mac-mic", "MacBook Pro Mic", transport=BuiltIn)
  let pods = dev(30U, "airpods", "AirPods Pro", transport=Bluetooth)

  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Input,
      devices=[shure, mic],
      default_id=10U,
      now_ms=1_000_000L,
      is_device_list_change=true,
    ),
  )
  assert_eq(w1.history.length(), 1)
  assert_eq(w1.history[0].kind, Switched)
  assert_eq(w1.history[0].device_uid, "shure")
  assert_eq(w1.history[0].input_snap.live_uid, Some("shure"))

  // Unplug shure -> Disconnected(shure) + Switched(mac-mic)
  let (w2, _) = @core.step(
    w1,
    HardwareSnapshot(
      channel=Input,
      devices=[mic],
      default_id=20U,
      now_ms=1_060_000L,
      is_device_list_change=true,
    ),
  )
  assert_true(
    w2.history
    .iter()
    .any(fn(e) {
      e.time_ms == 1_060_000L &&
      e.kind == Disconnected &&
      e.device_uid == "shure"
    }),
  )
  assert_true(
    w2.history
    .iter()
    .any(fn(e) {
      e.time_ms == 1_060_000L &&
      e.kind == Switched &&
      e.device_uid == "mac-mic" &&
      e.input_snap.live_uid == Some("mac-mic")
    }),
  )

  // Reconnect shure + airpods hijack -> Connected + TakeoverBlocked(airpods)
  let (w3, _) = @core.step(
    w2,
    HardwareSnapshot(
      channel=Input,
      devices=[shure, mic, pods],
      default_id=30U,
      now_ms=1_120_000L,
      is_device_list_change=true,
    ),
  )
  assert_true(
    w3.history
    .iter()
    .any(fn(e) {
      e.time_ms == 1_120_000L && e.kind == Connected && e.device_uid == "shure"
    }),
  )
  assert_true(
    w3.history
    .iter()
    .any(fn(e) {
      e.time_ms == 1_120_000L &&
      e.kind == TakeoverBlocked &&
      e.device_uid == "airpods" &&
      e.input_snap.live_uid == Some("shure")
    }),
  )

  // Hold mac-mic -> HoldStarted, ClearHold -> HoldEnded
  let (w4, eff4) = @core.step(
    w3,
    HoldDevice(channel=Input, uid="mac-mic", now_ms=1_180_000L),
  )
  assert_true(eff4.contains(PersistHistory))
  let h_start = w4.history[w4.history.length() - 1]
  assert_eq(h_start.kind, HoldStarted)
  assert_eq(h_start.device_uid, "mac-mic")
  assert_eq(h_start.input_snap.hold_uid, Some("mac-mic"))
  assert_eq(h_start.input_snap.live_uid, Some("mac-mic"))

  let (w5, eff5) = @core.step(w4, ClearHold(channel=Input, now_ms=1_240_000L))
  assert_true(eff5.contains(PersistHistory))
  let h_end = w5.history[w5.history.length() - 1]
  assert_eq(h_end.kind, HoldEnded)
  assert_eq(h_end.device_uid, "mac-mic")
  assert_eq(h_end.input_snap.hold_uid, None)
  assert_eq(h_end.input_snap.live_uid, Some("shure"))
}

///|
test "prune_history keeps 24h window plus one baseline anchor and caps at 200" {
  let snap : @core.ChannelSnapshot = {
    live_uid: Some("shure"),
    hold_uid: None,
    connected_uids: ["shure"],
  }
  let mk = fn(t : Int64) -> @core.RoutingEvent {
    {
      time_ms: t,
      channel: Input,
      kind: Switched,
      device_uid: "shure",
      device_name: "Shure MV7",
      input_snap: snap,
      output_snap: @core.ChannelSnapshot::empty(),
    }
  }
  let now = 200_000_000L
  let old1 = mk(now - @core.history_window_ms - 7_200_000L)
  let old2 = mk(now - @core.history_window_ms - 3_600_000L)
  let recent = mk(now - 60_000L)
  let pruned = @core.prune_history([old1, old2, recent], now)
  // Keeps only the latest pre-24h baseline (old2) plus recent.
  assert_eq(pruned, [old2, recent])

  // Cap at history_max_events (200) keeping the newest events.
  let many : Array[@core.RoutingEvent] = []
  for i in 0..<250 {
    many.push(mk(now - 1_000_000L + i.to_int64() * 1000L))
  }
  let capped = @core.prune_history(many, now)
  assert_eq(capped.length(), @core.history_max_events)
  assert_eq(capped[0].time_ms, many[50].time_ms)
  assert_eq(capped[capped.length() - 1].time_ms, many[249].time_ms)
}

///|
test "history TOML round-trip preserves events, snapshots, and escaped strings" {
  let events : Array[@core.RoutingEvent] = [
    {
      time_ms: 1765000000000L,
      channel: Input,
      kind: TakeoverBlocked,
      device_uid: "bt:\"pods\"",
      device_name: "AirPods\\Pro",
      input_snap: {
        live_uid: Some("usb:shure"),
        hold_uid: None,
        connected_uids: ["usb:shure", "bt:\"pods\""],
      },
      output_snap: {
        live_uid: Some("disp:studio"),
        hold_uid: Some("disp:studio"),
        connected_uids: ["disp:studio", "builtin:spk"],
      },
    },
  ]
  let text = @core.serialize_history(events)
  let parsed = @core.parse_history(text)
  assert_eq(parsed, events)
}

///|
fn volume_world() -> @core.World {
  let (w, _) = @core.step(
    @core.World::default(),
    HardwareSnapshot(
      channel=Output,
      devices=[
        dev(40U, "pods", "AirPods Pro", transport=Bluetooth, volume=Some(0.5)),
        dev(50U, "hdmi", "LG TV", transport=Display),
      ],
      default_id=40U,
      now_ms=1000L,
      is_device_list_change=true,
    ),
  )
  w
}

///|
test "hardware snapshot carries per-device volume" {
  let w = volume_world()
  assert_eq(w.output.connected_by_uid("pods").unwrap().volume, Some(0.5))
  assert_eq(w.output.connected_by_uid("hdmi").unwrap().volume, None)
}

///|
test "volume observed updates the device without side effects" {
  let w = volume_world()
  let (w1, eff) = @core.step(
    w,
    VolumeObserved(channel=Output, uid="pods", volume=Some(0.8)),
  )
  assert_eq(eff, [])
  assert_eq(w1.output.connected_by_uid("pods").unwrap().volume, Some(0.8))
  // Out-of-range values clamp; unknown devices are ignored.
  let (w2, _) = @core.step(
    w1,
    VolumeObserved(channel=Output, uid="pods", volume=Some(1.4)),
  )
  assert_eq(w2.output.connected_by_uid("pods").unwrap().volume, Some(1.0))
  let (w3, eff3) = @core.step(
    w2,
    VolumeObserved(channel=Output, uid="ghost", volume=Some(0.1)),
  )
  assert_eq(w3, w2)
  assert_eq(eff3, [])
}

///|
test "user set volume clamps, updates, and asks the host to apply it" {
  let w = volume_world()
  let (w1, eff) = @core.step(
    w,
    UserSetVolume(channel=Output, uid="pods", volume=0.62),
  )
  assert_eq(eff, [SetDeviceVolume(channel=Output, device_id=40U, volume=0.62)])
  assert_eq(w1.output.connected_by_uid("pods").unwrap().volume, Some(0.62))
  let (w2, eff2) = @core.step(
    w1,
    UserSetVolume(channel=Output, uid="pods", volume=-3.0),
  )
  assert_eq(eff2, [SetDeviceVolume(channel=Output, device_id=40U, volume=0.0)])
  assert_eq(w2.output.connected_by_uid("pods").unwrap().volume, Some(0.0))
  // Same value again is a no-op.
  let (_, eff3) = @core.step(
    w2,
    UserSetVolume(channel=Output, uid="pods", volume=0.0),
  )
  assert_eq(eff3, [])
}

///|
test "user set volume ignores devices without volume, offline, or blocked" {
  let w = volume_world()
  let (w1, eff1) = @core.step(
    w,
    UserSetVolume(channel=Output, uid="hdmi", volume=0.3),
  )
  assert_eq(eff1, [])
  assert_eq(w1, w)
  let (_, eff2) = @core.step(
    w,
    UserSetVolume(channel=Output, uid="ghost", volume=0.3),
  )
  assert_eq(eff2, [])
  let (wb, _) = @core.step(
    w,
    BlockDevice(channel=Output, uid="pods", now_ms=2000L),
  )
  let (_, eff3) = @core.step(
    wb,
    UserSetVolume(channel=Output, uid="pods", volume=0.3),
  )
  assert_eq(eff3, [])
}

///|
test "latest_takeover_burst counts same-device attempts within 90s" {
  let mk = fn(t : Int64, uid : String) -> @core.RoutingEvent {
    {
      time_ms: t,
      channel: Input,
      kind: TakeoverBlocked,
      device_uid: uid,
      device_name: uid,
      input_snap: @core.ChannelSnapshot::empty(),
      output_snap: @core.ChannelSnapshot::empty(),
    }
  }
  let now = 10_000_000L
  let events = [
    mk(now - 600_000L, "rockerz"),
    mk(now - 100_000L, "rockerz"),
    mk(now - 60_000L, "pods"),
    mk(now - 40_000L, "rockerz"),
    mk(now - 20_000L, "rockerz"),
  ]
  let (last, count) = @core.latest_takeover_burst(events, now).unwrap()
  assert_eq(last.time_ms, now - 20_000L)
  assert_eq(count, 3)
  assert_eq(@core.latest_takeover_burst([], now), None)
}

///|
test "Bluetooth input never wins at launch, after settling, on reconnect, or via UI edits" {
  let headset = dev(30U, "headset", "Rockerz 110", transport=Bluetooth)
  let usb = dev(10U, "usb", "FIFINE", transport=Usb)
  let mac = dev(20U, "mac", "MacBook")
  let snapshot = fn(
    w : @core.World,
    ds : Array[@core.ConnectedDevice],
    id : UInt32,
    t : Int64,
  ) {
    @core.step(
      w,
      HardwareSnapshot(
        channel=Input,
        devices=ds,
        default_id=id,
        now_ms=t,
        is_device_list_change=false,
      ),
    )
  }
  let (first, effects) = snapshot(
    @core.World::default(),
    [headset, usb, mac],
    30U,
    1000L,
  )
  assert_eq(first.input.ranked.map(fn(r) { r.uid }), ["usb", "mac"])
  assert_true(effects.contains(SetSystemDefault(channel=Input, device_id=10U)))
  let (late, retry) = snapshot(first, [headset, usb, mac], 30U, 60000L)
  assert_eq(late.input.hold_uid, None)
  assert_true(retry.contains(SetSystemDefault(channel=Input, device_id=10U)))
  for
    ev in [
      @core.UnblockDevice(channel=Input, uid="headset", now_ms=61000L),
      UnblockToIndex(channel=Input, uid="headset", index=0, now_ms=61000L),
      HoldDevice(channel=Input, uid="headset", now_ms=61000L),
    ] {
    let (same, eff) = @core.step(late, ev)
    assert_eq(same, late)
    assert_eq(eff, [])
  }
  let (fallback, _) = snapshot(late, [mac, headset], 30U, 62000L)
  assert_eq(fallback.input.current_default_id, 20U)
  let (restored, _) = snapshot(fallback, [headset, mac, usb], 20U, 63000L)
  assert_eq(restored.input.current_default_id, 10U)
  let (only, eff) = snapshot(restored, [headset], 30U, 64000L)
  assert_true(only.input.best_connected() is None)
  assert_false(eff.contains(SetSystemDefault(channel=Input, device_id=30U)))
  let (back, _) = snapshot(only, [headset, mac], 30U, 65000L)
  assert_eq(back.input.current_default_id, 20U)
  let (out, _) = @core.step(
    back,
    HardwareSnapshot(
      channel=Output,
      devices=[headset],
      default_id=30U,
      now_ms=66000L,
      is_device_list_change=true,
    ),
  )
  assert_eq(out.output.best_connected(), Some(headset))
}

///|
test "reclassified Bluetooth devices lose old ranks and holds even after undo" {
  let old = dev(30U, "headset", "Headset", transport=Other)
  let mic = dev(20U, "mac", "MacBook")
  let (w, _) = @core.step(
    @core.World::default(),
    HardwareSnapshot(
      channel=Input,
      devices=[mic, old],
      default_id=20U,
      now_ms=1L,
      is_device_list_change=true,
    ),
  )
  let (held, _) = @core.step(
    w,
    HoldDevice(channel=Input, uid="headset", now_ms=2L),
  )
  let (moved, _) = @core.step(
    held,
    MoveToTop(channel=Input, uid="headset", now_ms=3L),
  )
  let (fresh, _) = @core.step(
    moved,
    HardwareSnapshot(
      channel=Input,
      devices=[mic, { ..old, transport: Bluetooth, }],
      default_id=30U,
      now_ms=4L,
      is_device_list_change=false,
    ),
  )
  let (undone, effects) = @core.step(fresh, Undo(now_ms=5L))
  assert_eq(undone.input.hold_uid, None)
  assert_true(undone.input.is_uid_blocked("headset"))
  assert_eq(undone.input.current_default_id, 20U)
  assert_false(effects.contains(SetSystemDefault(channel=Input, device_id=30U)))
}
