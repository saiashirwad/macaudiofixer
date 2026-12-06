///|
/// Pure UI component & layout geometry tests.

///|
fn sample_world() -> @core.World {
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
        { id: 30U, uid: "airpods", name: "AirPods Pro", transport: Bluetooth, },
      ],
      default_id=10U,
      now_ms=100L,
      is_device_list_change=true,
    ),
  )
  let (w2, _) = @core.step(
    w1,
    BlockDevice(channel=Input, uid="airpods", now_ms=200L),
  )
  let (w3, _) = @core.step(
    w2,
    HardwareSnapshot(
      channel=Output,
      devices=[
        { id: 40U, uid: "studio", name: "Studio Display", transport: Display, },
      ],
      default_id=40U,
      now_ms=300L,
      is_device_list_change=true,
    ),
  )
  w3
}

///|
test "drag target index math handles up, down, and no-op slots" {
  assert_eq(@ui.drag_target_index(0, 0, 3), None)
  assert_eq(@ui.drag_target_index(0, 1, 3), None)
  assert_eq(@ui.drag_target_index(0, 2, 3), Some(1))
  assert_eq(@ui.drag_target_index(0, 3, 3), Some(2))
  assert_eq(@ui.drag_target_index(2, 0, 3), Some(0))
  assert_eq(@ui.drag_target_index(2, 1, 3), Some(1))
  assert_eq(@ui.drag_target_index(2, 2, 3), None)
  assert_eq(@ui.drag_target_index(2, 3, 3), None)
}

///|
test "row_index_at_y and drop_slot_at_y match rendered ladder geometry" {
  let w = sample_world()
  let top = @ui.ladder_top_y(w)
  assert_eq(@ui.row_index_at_y(w, top - 5.0), None)
  assert_eq(@ui.row_index_at_y(w, top + 10.0), Some(0))
  assert_eq(@ui.row_index_at_y(w, top + @ui.row_stride + 10.0), Some(1))
  assert_eq(@ui.drop_slot_at_y(w, top + 2.0), 0)
  assert_eq(@ui.drop_slot_at_y(w, top + @ui.row_stride), 1)
  assert_eq(@ui.drop_slot_at_y(w, top + @ui.row_stride * 2.0), 2)
}

///|
test "popover_app renders channel tabs, ranked rows, blocked tray, and exact row y-offsets" {
  let w = sample_world()
  let outs : Array[@ui.Out] = []
  let host = @UiNativeTesting.MockNativeHost::new()
  host.set_viewport(@ui.popover_width, @ui.popover_height(w))
  let root = @UiNativeReconciler.mount_root(
    host.host_ops(),
    @ui.popover_app(emit=fn(o) { outs.push(o) }),
    (),
  )
  root.send(@ui.PopoverMsg::SyncWorld(w))
  root.flush()

  assert_true(host.node_by_testid("channel-tab-input") is Some(_))
  assert_true(host.node_by_testid("channel-tab-output") is Some(_))
  let row0 = host.node_by_testid("ranked-row-0").unwrap()
  let row1 = host.node_by_testid("ranked-row-1").unwrap()
  assert_true(host.node_by_testid("blocked-toggle") is Some(_))

  // Verify Taffy's laid-out ladder & row frames match our pure drag hit-test math!
  let ladder = host.node_by_testid("priority-ladder").unwrap()
  let fl = host.frame_of(ladder).unwrap()
  let f0 = host.frame_of(row0).unwrap()
  let f1 = host.frame_of(row1).unwrap()
  assert_eq(@ui.row_index_at_y(w, fl.y + f0.y + f0.h * 0.5), Some(0))
  assert_eq(@ui.row_index_at_y(w, fl.y + f1.y + f1.h * 0.5), Some(1))

  // Pressing Make #1 on row 1 emits MoveToTop.
  let top1 = host.node_by_testid("row-top-1").unwrap()
  host.click(top1)
  root.flush()
  assert_eq(outs.length(), 1)
  assert_eq(
    outs[0],
    @ui.CoreEvent(MoveToTop(channel=Input, uid="mac-mic", now_ms=0L)),
  )
}

///|
test "re-entrant SyncWorld inside emit switches Input <-> Output cleanly" {
  let world_ref : Ref[@core.World] = { val: sample_world(), }
  let root_ref : Ref[
    @UiNativeReconciler.MountedNativeRoot[
      Int32,
      @ui.PopoverModel,
      @ui.PopoverMsg,
    ]?,
  ] = { val: None, }
  let host = @UiNativeTesting.MockNativeHost::new()
  host.set_viewport(@ui.popover_width, @ui.popover_height(world_ref.val))
  let root = @UiNativeReconciler.mount_root(
    host.host_ops(),
    @ui.popover_app(emit=fn(o) {
      match o {
        @ui.CoreEvent(ev) => {
          let (next_w, _) = @core.step(world_ref.val, ev)
          world_ref.val = next_w
          if root_ref.val is Some(r) {
            r.send(@ui.PopoverMsg::SyncWorld(next_w))
            r.flush()
          }
        }
        @ui.QuitApp => ()
      }
    }),
    (),
  )
  root_ref.val = Some(root)
  root.send(@ui.PopoverMsg::SyncWorld(world_ref.val))
  root.flush()

  // Both channel buttons must have full hit-box dimensions.
  let tab_in = host.node_by_testid("channel-tab-input").unwrap()
  let tab_out = host.node_by_testid("channel-tab-output").unwrap()
  let fin = host.frame_of(tab_in).unwrap()
  let fout = host.frame_of(tab_out).unwrap()
  assert_true(fin.w > 150.0 && fin.h >= 28.0)
  assert_true(fout.w > 150.0 && fout.h >= 28.0)

  // Clicking Output must update model + rendered tree (not get overwritten by stale ctx.set).
  host.click(tab_out)
  root.flush()
  assert_eq(root.model().world.active_channel, @core.Channel::Output)
  assert_eq(
    host.text_of(host.node_by_testid("row-name-0").unwrap()),
    "Studio Display",
  )

  // Clicking Input switches back cleanly.
  host.click(host.node_by_testid("channel-tab-input").unwrap())
  root.flush()
  assert_eq(root.model().world.active_channel, @core.Channel::Input)
  assert_eq(
    host.text_of(host.node_by_testid("row-name-0").unwrap()),
    "Shure MV7",
  )
}
