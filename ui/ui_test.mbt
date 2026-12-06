///|
/// Pure unit tests for `timeline_layout` (busy morning, quiet day, takeover
/// burst, overnight) and the redesigned single-card popover UI & interactions.

///|
/// Helper: UTC timestamp on Saturday (day=0) or Sunday (day=1) matching
/// `events.html` (`2026-12-05` = Saturday, `2026-12-06` = Sunday).
/// `2026-12-05 00:00:00 UTC` = day 20792 since 1970-01-01 ((20792 + 4) % 7 == 6 -> Sat).
fn at_utc(day : Int32, hour : Int32, min : Int32, sec~ : Int32 = 0) -> Int64 {
  let sat_day : Int64 = 20792L
  let total_sec = (sat_day + day.to_int64()) * 86_400L +
    hour.to_int64() * 3600L +
    min.to_int64() * 60L +
    sec.to_int64()
  total_sec * 1000L
}

///|
fn mk_event(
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
test "timeline_layout: busy morning (6 events, 2h break, split bars, hold, takeover)" {
  let events : Array[@core.RoutingEvent] = [
    mk_event(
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
    mk_event(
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
    mk_event(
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
    mk_event(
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
    mk_event(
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
    mk_event(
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
  let now = at_utc(1, 10, 0)
  let tl = @ui.timeline_layout(events, now, @ui.track_width)

  assert_false(tl.steady)
  // 7:12 -> 9:11 is 119 min (> 90 min) => 1 break labeled "2h".
  assert_eq(tl.breaks.length(), 1)
  assert_eq(tl.breaks[0].label, "2h")

  // Shure was live 7:12..9:11 (split across the 2h break -> 2 pieces) and 9:18..10:00 (1 piece).
  let shure_live = tl
    .segments_for(Input, "shure")
    .filter(fn(s) { s.kind == @ui.SegmentKind::Live })
  assert_eq(shure_live.length(), 3)

  // MacBook Pro Mic was live briefly 9:11..9:18.
  let mic_live = tl
    .segments_for(Input, "mbmic")
    .filter(fn(s) { s.kind == @ui.SegmentKind::Live })
  assert_eq(mic_live.length(), 1)

  // Studio Display had a Hold segment 9:46..9:52.
  let studio_hold = tl
    .segments_for(Output, "studio")
    .filter(fn(s) { s.kind == @ui.SegmentKind::Hold })
  assert_eq(studio_hold.length(), 1)

  // Single blocked takeover attempt on AirPods Pro mic at 9:34.
  assert_eq(tl.attempt_clusters.length(), 1)
  assert_eq(tl.attempt_clusters[0].device_uid, "podsmic")
  assert_eq(tl.attempt_clusters[0].count, 1)

  // Labels should be collision-free (>= 38pt apart, >= 24pt from break).
  assert_true(!tl.labels.is_empty())
  for i in 0..<tl.labels.length() {
    let li = tl.labels[i]
    assert_true((li.x - tl.breaks[0].x).abs() >= 24.0)
    for j in (i + 1)..<tl.labels.length() {
      assert_true((li.x - tl.labels[j].x).abs() >= 38.0)
    }
  }
}

///|
test "timeline_layout: quiet day renders steady bar and 'Steady since' label" {
  let events : Array[@core.RoutingEvent] = [
    mk_event(
      at_utc(0, 8, 5),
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
  ]
  let now = at_utc(1, 10, 0)
  let tl = @ui.timeline_layout(events, now, @ui.track_width)

  assert_true(tl.steady)
  assert_eq(tl.breaks.length(), 0)
  assert_eq(tl.labels.length(), 1)
  assert_eq(tl.labels[0].text, "Steady since Sat 8:05")
  assert_eq(tl.labels[0].anchor, @ui.LabelAnchor::Start)

  let shure_segs = tl.segments_for(Input, "shure")
  assert_eq(shure_segs.length(), 1)
  assert_eq(shure_segs[0].kind, @ui.SegmentKind::Live)
  assert_eq(shure_segs[0].x0, 0.0)
  assert_eq(shure_segs[0].x1, @ui.track_width)
}

///|
test "timeline_layout: takeover burst (4 attempts in <1 min after 3h gap -> one x4 cluster, one break)" {
  let events : Array[@core.RoutingEvent] = [
    mk_event(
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
    mk_event(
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
    mk_event(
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
    mk_event(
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
    mk_event(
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
  let now = at_utc(1, 10, 0)
  let tl = @ui.timeline_layout(events, now, @ui.track_width)

  assert_false(tl.steady)
  // 7:12 -> 9:57 is 165 min => 1 break labeled "3h".
  assert_eq(tl.breaks.length(), 1)
  assert_eq(tl.breaks[0].label, "3h")
  // All 4 attempts within 45s merge into one ×4 cluster.
  assert_eq(tl.attempt_clusters.length(), 1)
  assert_eq(tl.attempt_clusters[0].count, 4)
  assert_eq(tl.attempt_clusters[0].device_uid, "podsmic")
}

///|
test "timeline_layout: overnight shows 13h break and weekday-prefixed evening label" {
  let events : Array[@core.RoutingEvent] = [
    mk_event(
      at_utc(0, 18, 10),
      Input,
      Switched,
      "mbmic",
      "MacBook Pro Mic",
      Some("mbmic"),
      None,
      ["mbmic"],
      Some("studio"),
      None,
      ["studio", "spk"],
    ),
    mk_event(
      at_utc(0, 18, 40),
      Input,
      TakeoverBlocked,
      "podsmic",
      "AirPods Pro",
      Some("mbmic"),
      None,
      ["mbmic", "podsmic"],
      Some("pods"),
      None,
      ["pods", "studio", "spk"],
    ),
    mk_event(
      at_utc(0, 19, 30),
      Input,
      Disconnected,
      "podsmic",
      "AirPods Pro",
      Some("mbmic"),
      None,
      ["mbmic"],
      Some("studio"),
      None,
      ["studio", "spk"],
    ),
    mk_event(
      at_utc(1, 8, 55),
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
    mk_event(
      at_utc(1, 9, 40),
      Input,
      HoldStarted,
      "mbmic",
      "MacBook Pro Mic",
      Some("mbmic"),
      Some("mbmic"),
      ["shure", "mbmic"],
      Some("studio"),
      None,
      ["studio", "spk"],
    ),
  ]
  let now = at_utc(1, 10, 0)
  let tl = @ui.timeline_layout(events, now, @ui.track_width)

  assert_false(tl.steady)
  // Sat 19:30 -> Sun 8:55 is 805 min (13.4h) => 1 break labeled "13h".
  assert_eq(tl.breaks.length(), 1)
  assert_eq(tl.breaks[0].label, "13h")
  // At least one label carries the "Sat " weekday prefix.
  assert_true(tl.labels.iter().any(fn(l) { l.text.has_prefix("Sat ") }))
  // Evening takeover attempt is still visible.
  assert_eq(tl.attempt_clusters.length(), 1)
  assert_eq(tl.attempt_clusters[0].device_uid, "podsmic")
}

///|
fn sample_world() -> (@core.World, Int64) {
  let t0 = at_utc(1, 7, 12)
  let t1 = at_utc(1, 9, 34)
  let now = at_utc(1, 10, 0)
  let w0 = @core.World::default()
  let (w1, _) = @core.step(
    w0,
    HardwareSnapshot(
      channel=Input,
      devices=[
        { id: 10U, uid: "shure", name: "Shure MV7", transport: Usb, },
        { id: 20U, uid: "mbmic", name: "MacBook Pro Mic", transport: BuiltIn, },
        { id: 30U, uid: "podsmic", name: "AirPods Pro", transport: Bluetooth, },
      ],
      default_id=10U,
      now_ms=t0,
      is_device_list_change=true,
    ),
  )
  let (w2, _) = @core.step(
    w1,
    BlockDevice(channel=Input, uid="podsmic", now_ms=t0 + 1000L),
  )
  let (w3, _) = @core.step(
    w2,
    HardwareSnapshot(
      channel=Output,
      devices=[
        { id: 40U, uid: "pods", name: "AirPods Pro", transport: Bluetooth, },
        { id: 50U, uid: "studio", name: "Studio Display", transport: Display, },
      ],
      default_id=40U,
      now_ms=t0 + 2000L,
      is_device_list_change=true,
    ),
  )
  // Trigger a blocked takeover on Input at 9:34.
  let (w4, _) = @core.step(
    w3,
    HardwareSnapshot(
      channel=Input,
      devices=w3.input.connected,
      default_id=30U,
      now_ms=t1,
      is_device_list_change=false,
    ),
  )
  (w4, now)
}

///|
test "popover_app renders both Input and Output stacked, hover footText, click actions, and drag-to-block" {
  let (w, now) = sample_world()
  let outs : Array[@ui.Out] = []
  let host = @UiNativeTesting.MockNativeHost::new()
  host.set_viewport(@ui.popover_width, @ui.popover_height(w))
  let root = @UiNativeReconciler.mount_root(
    host.host_ops(),
    @ui.popover_app(emit=fn(o) { outs.push(o) }),
    (),
  )
  root.send(@ui.PopoverMsg::SyncWorld(w, now_ms=now, tz_offset_min=0))
  root.flush()

  // Both Input and Output sections rendered together in one card.
  assert_true(host.node_by_testid("section-header-input") is Some(_))
  assert_true(host.node_by_testid("section-header-output") is Some(_))
  assert_true(host.node_by_testid("axis-now") is Some(_))
  assert_true(host.node_by_testid("marker-live-input-shure") is Some(_))
  assert_true(host.node_by_testid("marker-next-input-mbmic") is Some(_))
  assert_true(host.node_by_testid("marker-blocked-input-podsmic") is Some(_))
  assert_true(host.node_by_testid("attempt-input-podsmic") is Some(_))

  // Default footer text reports latest takeover.
  assert_eq(
    host.text_of(host.node_by_testid("footer-status").unwrap()),
    "Kept AirPods Pro from taking the mic at 9:34",
  )

  // Verify Taffy's laid-out row frames match our pure `row_hit_at_y` math.
  let row_shure = host.node_by_testid("row-input-shure").unwrap()
  let row_studio = host.node_by_testid("row-output-studio").unwrap()
  let fs = host.frame_of(row_shure).unwrap()
  let fo = host.frame_of(row_studio).unwrap()
  assert_eq(
    @ui.row_hit_at_y(w, fs.y + fs.h * 0.5).map(fn(h) { (h.channel, h.uid) }),
    Some((@core.Channel::Input, "shure")),
  )
  assert_eq(
    @ui.row_hit_at_y(w, fo.y + fo.h * 0.5).map(fn(h) { (h.channel, h.uid) }),
    Some((@core.Channel::Output, "studio")),
  )

  // Hovering a connected non-live row updates footer copy.
  root.send(@ui.PopoverMsg::SetHover(Some((Output, "studio"))))
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("footer-status").unwrap()),
    "Click to use Studio Display now · drag to reorder",
  )

  // Hovering a blocked row explains click to unblock.
  root.send(@ui.PopoverMsg::SetHover(Some((Input, "podsmic"))))
  root.flush()
  assert_eq(
    host.text_of(host.node_by_testid("footer-status").unwrap()),
    "Click to unblock AirPods Pro",
  )

  // Clicking a connected non-live row emits HoldDevice.
  root.send(@ui.PopoverMsg::ClickRow(Output, "studio"))
  root.flush()
  assert_eq(
    outs[0],
    @ui.CoreEvent(HoldDevice(channel=Output, uid="studio", now_ms=0L)),
  )

  // Dragging in Output (which has 0 blocked rows) reveals "Drop to block" slot and commits BlockDevice.
  let out_sec = @ui.compute_layout(w, None, committed=true).output
  let drag : @ui.DragPreview = {
    channel: Output,
    uid: "studio",
    from_zone: Rank,
    from_index: 1,
    pointer_y: out_sec.rank_end_y + 12.0,
    target_zone: Block,
    target_index: 0,
  }
  host.set_viewport(@ui.popover_width, @ui.popover_height(w, drag=Some(drag)))
  root.send(@ui.PopoverMsg::DragMove(drag))
  root.flush()
  assert_true(host.node_by_testid("drop-to-block-output") is Some(_))

  root.send(@ui.PopoverMsg::DragEnd)
  root.flush()
  assert_eq(
    outs[1],
    @ui.CoreEvent(BlockDevice(channel=Output, uid="studio", now_ms=0L)),
  )
}

///|
test "held output shows Back to auto pill and clicking it emits ClearHold" {
  let (w0, now) = sample_world()
  let (w1, _) = @core.step(
    w0,
    HoldDevice(channel=Output, uid="studio", now_ms=now - 60_000L),
  )
  let outs : Array[@ui.Out] = []
  let host = @UiNativeTesting.MockNativeHost::new()
  host.set_viewport(@ui.popover_width, @ui.popover_height(w1))
  let root = @UiNativeReconciler.mount_root(
    host.host_ops(),
    @ui.popover_app(emit=fn(o) { outs.push(o) }),
    (),
  )
  root.send(@ui.PopoverMsg::SyncWorld(w1, now_ms=now, tz_offset_min=0))
  root.flush()

  let pill = host.node_by_testid("back-to-auto-output").unwrap()
  host.click(pill)
  root.flush()
  assert_eq(outs, [@ui.CoreEvent(ClearHold(channel=Output, now_ms=0L))])
}

///|
test "footer surfaces forget and undo shortcuts" {
  let (w, now) = sample_world()
  // Take MacBook Pro Mic offline so it can be forgotten.
  let (w1, _) = @core.step(
    w,
    HardwareSnapshot(
      channel=Input,
      devices=w.input.connected.filter(fn(d) { d.uid != "mbmic" }),
      default_id=10U,
      now_ms=now,
      is_device_list_change=true,
    ),
  )
  let hovering = {
    ..@ui.PopoverModel::new(w1, now_ms=now),
    hovered: Some((@core.Channel::Input, "mbmic")),
  }
  assert_eq(
    @ui.footer_text(hovering),
    "MacBook Pro Mic is offline · ⌫ to forget · drag to reorder",
  )
  let (w2, _) = @core.step(
    w1,
    ForgetDevice(channel=Input, uid="mbmic", now_ms=now + 1000L),
  )
  assert_eq(
    @ui.footer_text(@ui.PopoverModel::new(w2, now_ms=now + 2000L)),
    "Forgot MacBook Pro Mic · ⌘Z to undo",
  )
  // After the undo window the footer falls back to the latest takeover.
  assert_eq(
    @ui.footer_text(
      @ui.PopoverModel::new(w2, now_ms=now + 1000L + @core.undo_ttl_ms + 1L),
    ),
    "Kept AirPods Pro from taking the mic at 9:34",
  )
}

///|
test "timeline_layout: seconds-long flapping collapses to one moment, ticks clear NOW" {
  let ev = fn(t, kind, uid, live) {
    mk_event(
      t,
      Input,
      kind,
      uid,
      uid,
      live,
      None,
      ["mbmic", "iphone", "rockerz"],
      Some("rockerz"),
      None,
      ["rockerz", "spk"],
    )
  }
  // Burst at 11:00, next switch 3 min later, popover opened at 11:03:40.
  let now = at_utc(1, 11, 3, sec=40)
  let events = [
    ev(at_utc(1, 11, 0), Switched, "mbmic", Some("mbmic")),
    ev(at_utc(1, 11, 0, sec=10), Switched, "iphone", Some("iphone")),
    ev(at_utc(1, 11, 0, sec=20), Switched, "mbmic", Some("mbmic")),
    ev(at_utc(1, 11, 0, sec=30), Switched, "iphone", Some("iphone")),
    ev(at_utc(1, 11, 0, sec=40), Switched, "mbmic", Some("mbmic")),
    ev(at_utc(1, 11, 3), Switched, "mbmic", Some("mbmic")),
    // A takeover attempt 10 s before now, inside the last burst.
    ev(now - 10_000L, TakeoverBlocked, "rockerz", Some("mbmic")),
  ]
  let tl = @ui.timeline_layout(events, now, @ui.track_width)
  for s in tl.segments_for(Input, "iphone") {
    assert_true(
      s.kind == @ui.SegmentKind::Connected,
      msg="iphone flap drew a live sliver",
    )
  }
  for s in tl.segments {
    if s.kind != @ui.SegmentKind::Connected {
      assert_true(s.x1 - s.x0 >= 3.0, msg="live/hold segment narrower than 3pt")
    }
  }
  let a = tl.attempts_for(Input, "rockerz")
  assert_eq(a.length(), 1)
  assert_true(a[0].x <= @ui.track_width - 12.0)
}
