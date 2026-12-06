///|
/// Pure unit tests for the single-card popover UI: layout, sliders, footer
/// copy, and interactions.

///|
/// Helper: UTC timestamp on Saturday (day=0) or Sunday (day=1)
/// (`2026-12-05` = Saturday, `2026-12-06` = Sunday).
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
        {
          id: 10U,
          uid: "shure",
          name: "Shure MV7",
          transport: Usb,
          volume: Some(0.7),
        },
        {
          id: 20U,
          uid: "mbmic",
          name: "MacBook Pro Mic",
          transport: BuiltIn,
          volume: Some(0.5),
        },
        {
          id: 30U,
          uid: "podsmic",
          name: "AirPods Pro",
          transport: Bluetooth,
          volume: Some(0.9),
        },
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
        {
          id: 40U,
          uid: "pods",
          name: "AirPods Pro",
          transport: Bluetooth,
          volume: Some(0.62),
        },
        {
          id: 50U,
          uid: "studio",
          name: "Studio Display",
          transport: Display,
          volume: None,
        },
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
  assert_true(host.node_by_testid("marker-live-input-shure") is Some(_))
  assert_true(host.node_by_testid("marker-next-input-mbmic") is Some(_))
  assert_true(host.node_by_testid("marker-blocked-input-podsmic") is Some(_))
  // Sliders: connected devices with volume get a native slider; blocked rows and
  // devices without adjustable volume don't.
  assert_true(host.node_by_testid("slider-input-shure") is Some(_))
  assert_true(host.node_by_testid("slider-output-pods") is Some(_))
  assert_true(host.node_by_testid("slider-input-podsmic") is None)
  assert_true(host.node_by_testid("slider-output-studio") is None)
  let sl_frame = host
    .frame_of(host.node_by_testid("slider-input-shure").unwrap())
    .unwrap()
  assert_true((sl_frame.w - @ui.track_width).abs() < 0.5)
  assert_true(sl_frame.x >= @ui.track_x0 - 0.5 && sl_frame.x > @ui.name_x)

  // Hovering rows with Fixed / Blocked tags causes zero layout shift.
  let fixed_before = host
    .frame_of(host.node_by_testid("tag-fixed-output-studio").unwrap())
    .unwrap()
  let blocked_before = host
    .frame_of(host.node_by_testid("tag-blocked-input-podsmic").unwrap())
    .unwrap()
  root.send(@ui.PopoverMsg::SetHover(Some((Output, "studio"))))
  root.flush()
  assert_eq(
    host.frame_of(host.node_by_testid("tag-fixed-output-studio").unwrap()),
    Some(fixed_before),
  )
  root.send(@ui.PopoverMsg::SetHover(Some((Input, "podsmic"))))
  root.flush()
  assert_eq(
    host.frame_of(host.node_by_testid("tag-blocked-input-podsmic").unwrap()),
    Some(blocked_before),
  )
  root.send(@ui.PopoverMsg::SetHover(None))
  root.flush()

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

  // Dragging within Rank in a section with 0 blocked rows causes zero layout shift.
  let out_sec = @ui.compute_layout(w, None, committed=true).output
  let rank_drag : @ui.DragPreview = {
    channel: Output,
    uid: "pods",
    from_zone: Rank,
    from_index: 0,
    pointer_y: out_sec.start_y + @ui.ranked_row_h + 10.0,
    target_zone: Rank,
    target_index: 1,
  }
  assert_eq(@ui.popover_height(w, drag=Some(rank_drag)), @ui.popover_height(w))
  assert_true(
    @ui.compute_layout(w, Some(rank_drag), committed=false).output.drop_slot_y
    is None,
  )

  // Dragging in Output (which has 0 blocked rows) past rank_end_y reveals "Drop to block" slot and commits BlockDevice.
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
test "slider hover, drag, and footer volume copy" {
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
  let footer = fn() {
    host.text_of(host.node_by_testid("footer-status").unwrap())
  }

  root.send(@ui.PopoverMsg::SetTrackHover(Some((Output, "pods"))))
  root.flush()
  assert_eq(footer(), "AirPods Pro volume · 62%")
  root.send(@ui.PopoverMsg::SetTrackHover(Some((Output, "studio"))))
  root.flush()
  assert_eq(footer(), "Studio Display has no adjustable volume")
  // Leaving the track for the name restores the row hint.
  root.send(@ui.PopoverMsg::SetHover(Some((Output, "studio"))))
  root.flush()
  assert_eq(footer(), "Click to use Studio Display now · drag to reorder")

  // Dragging a slider emits UserSetVolume with the pointer's volume.
  let v = @ui.volume_at_x(@ui.track_x0 + @ui.track_width * 0.25)
  root.send(@ui.PopoverMsg::VolumeDrag(Input, "shure", v))
  root.flush()
  assert_eq(outs, [
    @ui.CoreEvent(UserSetVolume(channel=Input, uid="shure", volume=0.25)),
  ])
  // The world hasn't round-tripped here, so the footer shows the model value.
  assert_eq(footer(), "Shure MV7 volume · 70%")
  root.send(@ui.PopoverMsg::VolumeDragEnd)
  root.flush()

  // Devices without adjustable volume or blocked rows never emit.
  root.send(@ui.PopoverMsg::VolumeDrag(Output, "studio", 0.5))
  root.send(@ui.PopoverMsg::VolumeDrag(Input, "podsmic", 0.5))
  root.flush()
  assert_eq(outs, [
    @ui.CoreEvent(UserSetVolume(channel=Input, uid="shure", volume=0.25)),
    @ui.FlushVolume,
  ])
}

///|
test "volume_at_x clamps and slider hit range stops before the marker" {
  assert_eq(@ui.volume_at_x(0.0), 0.0)
  assert_eq(@ui.volume_at_x(@ui.track_x1 + 40.0), 1.0)
  assert_eq(@ui.volume_at_x(@ui.track_x0 + @ui.track_width * 0.5), 0.5)
  assert_true(@ui.in_slider_x(@ui.track_x0))
  assert_true(@ui.in_slider_x(@ui.track_x1))
  assert_false(@ui.in_slider_x(@ui.marker_x - 5.0))
  assert_false(@ui.in_slider_x(@ui.name_x))
}

///|
test "footer counts takeover attempts in the latest burst" {
  let (w, now) = sample_world()
  let first = w.history.filter(fn(e) { e.kind == TakeoverBlocked })[0]
  let burst = [
    ..w.history,
    { ..first, time_ms: first.time_ms + 30_000L, },
    { ..first, time_ms: first.time_ms + 60_000L, },
  ]
  assert_eq(
    @ui.footer_text(@ui.PopoverModel::new({ ..w, history: burst, }, now_ms=now)),
    "Kept AirPods Pro from taking the mic 3× · 9:35",
  )
}

///|
test "format_clock_time adds weekday when not today" {
  assert_eq(@ui.format_clock_time(at_utc(1, 9, 5), at_utc(1, 10, 0)), "9:05")
  assert_eq(
    @ui.format_clock_time(at_utc(0, 19, 30), at_utc(1, 10, 0)),
    "Sat 19:30",
  )
  assert_eq(
    @ui.format_clock_time(at_utc(1, 23, 30), at_utc(1, 10, 0), tz_offset_min=60),
    "Mon 0:30",
  )
}
