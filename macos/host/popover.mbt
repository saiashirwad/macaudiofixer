///|
/// Anchored studio-faceplate floating popover (`NSPanel`) hosting `@ui.popover_app`,
/// with native mouse drag-and-drop reordering, hover tracking, outside-click
/// dismissal, and keyboard navigation.

///|
let popover_panel_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
priv struct DragState {
  from_idx : Int32
  uid : String
  start_y : Double
  active : Bool
  last_slot : Int32
}

///|
fn point_in_rect(
  pt : @CoreFoundation.CGPoint,
  r : @CoreFoundation.CGRect,
) -> Bool {
  pt.x >= r.origin.x &&
  pt.x <= r.origin.x + r.size.width &&
  pt.y >= r.origin.y &&
  pt.y <= r.origin.y + r.size.height
}

///|
/// Corner radius shared by the faceplate backdrop and its content clip.
let faceplate_radius : Double = 13.0

///|
/// Machined dark-titanium faceplate with a crisp hairline frame.
fn make_popover_backdrop(width : Double, height : Double) -> @AppKit.NSView {
  let cv = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, width, height),
  )
  cv.set_corner_radius(faceplate_radius, masks_to_bounds=false)
  cv.set_background_rgba(27.0 / 255.0, 30.0 / 255.0, 34.0 / 255.0, 1.0)
  if cv.layer() is Some(layer) {
    layer.set_corner_curve(
      @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
    )
    layer.set_border_width(1.0)
    layer.set_border_color(
      Some(
        @AppKit.NSColor::color_with_srgb_red(
          1.0,
          green=1.0,
          blue=1.0,
          alpha=0.13,
        ).cg_color(),
      ),
    )
  }
  cv
}

///|
fn create_popover_panel(
  width : Double,
  height : Double,
  on_cancel~ : () -> Unit,
) -> (@AppKit.NSWindow, @AppKit.NSView, @AppKit.NSView) {
  let decl = match popover_panel_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "MacAudioFixerPopoverPanel_\{@Objc2Runtime.image_id()}",
          @AppKit.NSPanel::static_class(),
        )
        |> @AppKit.NSWindow::on_can_become_key_window(fn(_w) { true })
        |> @AppKit.NSStandardKeyBindingResponding::on_cancel_operation(fn(
          _w,
          _sender,
        ) {
          on_cancel()
        })
      popover_panel_decl.val = Some(d)
      d
    }
  }
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, width, height)
  let style = @AppKit.NSWindowStyleMask::borderless() |
    @AppKit.NSWindowStyleMask::nonactivating_panel()
  let panel = match
    decl.instance_with(fn(obj) {
      Some(
        @AppKit.NSPanel::from_object(obj)
        .init_with_content_rect(
          rect,
          style_mask=style,
          backing=@AppKit.NSBackingStoreType::buffered(),
          defer_=false,
        )
        .as_object(),
      )
    }) {
    Some(obj) => @AppKit.NSPanel::from_object(obj)
    None =>
      @AppKit.NSPanel::alloc().init_with_content_rect(
        rect,
        style_mask=style,
        backing=@AppKit.NSBackingStoreType::buffered(),
        defer_=false,
      )
  }
  let win = panel.as_nswindow()
  win.set_level(101L) // NSPopUpMenuWindowLevel
  win.set_collection_behavior(
    @AppKit.NSWindowCollectionBehavior::can_join_all_spaces() |
    @AppKit.NSWindowCollectionBehavior::full_screen_auxiliary(),
  )
  win.set_opaque(false)
  win.set_background_color(@AppKit.NSColor::clear_color())
  win.set_has_shadow(true)
  win.set_hides_on_deactivate(false)
  win.set_released_when_closed(false)
  win.set_animation_behavior(@AppKit.NSWindowAnimationBehavior::none())
  win.set_movable_by_window_background(false)
  win.set_accepts_mouse_moved_events(true)
  win
  .as_nsappearancecustomization()
  .set_appearance(
    @AppKit.NSAppearance::appearance_named("NSAppearanceNameDarkAqua"),
  )

  let content = @AppKit.NSView::with_frame(rect)
  content.set_wants_layer(true)
  let backdrop = make_popover_backdrop(width, height)
  let clip = @AppKit.NSView::with_frame(rect)
  clip.set_corner_radius(faceplate_radius)
  if clip.layer() is Some(layer) {
    layer.set_corner_curve(
      @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
    )
  }
  content.add_subview(backdrop)
  content.add_subview(clip)
  win.set_view(view=content)
  (win, backdrop, clip)
}

///|
fn screen_for_point(pt : @CoreFoundation.CGPoint) -> @AppKit.NSScreen? {
  let screens = @AppKit.NSScreen::screens()
  for i in 0..<screens.len() {
    let sc_opt : @AppKit.NSScreen? = screens.get_as(i)
    if sc_opt is Some(sc) && point_in_rect(pt, sc.frame()) {
      return Some(sc)
    }
  }
  @AppKit.NSScreen::main_screen()
}

///|
fn anchored_frame(width : Double, height : Double) -> @CoreFoundation.CGRect {
  match @sys.status_anchor_rect() {
    Some((ax, ay, aw, _ah)) => {
      let mid_x = ax + aw * 0.5
      let vf = match screen_for_point(@CoreFoundation.CGPoint::new(mid_x, ay)) {
        Some(sc) => sc.visible_frame()
        None => @CoreFoundation.CGRect::new(0.0, 0.0, 1440.0, 900.0)
      }
      let x = (mid_x - width * 0.5)
        .max(vf.origin.x + 8.0)
        .min(vf.origin.x + vf.size.width - width - 8.0)
      let y = (ay - 6.0 - height).max(vf.origin.y + 8.0)
      @CoreFoundation.CGRect::new(x, y, width, height)
    }
    None => {
      let mouse = @AppKit.NSEvent::mouse_location()
      let vf = match screen_for_point(mouse) {
        Some(sc) => sc.visible_frame()
        None => @CoreFoundation.CGRect::new(0.0, 0.0, 1440.0, 900.0)
      }
      let x = (vf.origin.x + vf.size.width - width - 16.0).max(
        vf.origin.x + 8.0,
      )
      let y = (vf.origin.y + vf.size.height - height - 8.0).max(
        vf.origin.y + 8.0,
      )
      @CoreFoundation.CGRect::new(x, y, width, height)
    }
  }
}

///|
pub struct Popover {
  priv win : @AppKit.NSWindow
  priv surface : @UiAppKit.AppKitSurface
  priv root : @UiNativeReconciler.MountedNativeRoot[
    Int32,
    @ui.PopoverModel,
    @ui.PopoverMsg,
  ]
  priv backdrop : @AppKit.NSView
  priv clip : @AppKit.NSView
  priv root_view : @AppKit.NSView?
  priv layout_size : Ref[(Double, Double)]
  priv last_world : Ref[@core.World]
  priv visible : Ref[Bool]
  priv offscreen : Bool
  priv mut key_monitor : @Foundation.NSObject?
  priv mut mouse_monitor : @Foundation.NSObject?
  priv mut global_click_monitor : @Foundation.NSObject?
}

///|
pub fn Popover::new(
  app : @AppKit.NSApplication,
  emit~ : (@ui.Out) -> Unit,
  offscreen~ : Bool = false,
) -> Popover {
  @UiAppKit.set_app_appearance(app, Some(true))
  let init_w = @ui.popover_width
  let init_h = @ui.popover_height(@core.World::default())
  let (win, backdrop, clip) = create_popover_panel(init_w, init_h, on_cancel=fn() {
    emit(@ui.CoreEvent(SetPopoverOpen(false)))
  })
  let surface = @UiAppKit.AppKitSurface::new(win)
  let root_view = surface.view_of(0)
  if root_view is Some(rv) {
    rv.remove_from_superview()
    rv.set_autoresizing_mask(
      @AppKit.NSAutoresizingMaskOptions::view_not_sizable(),
    )
    clip.add_subview(rv)
  }

  let layout_size : Ref[(Double, Double)] = { val: (init_w, init_h), }
  let last_world : Ref[@core.World] = { val: @core.World::default(), }
  let visible : Ref[Bool] = { val: false, }
  let selected_index : Ref[Int32] = { val: 0, }
  let drag_state : Ref[DragState?] = { val: None, }
  let last_hover : Ref[String?] = { val: None, }

  let base = surface.host_ops()
  let root_ops = @UiNativeReconciler.HostOps::make(
    root_node=base.root_node,
    create_node=base.create_node,
    insert_before=base.insert_before,
    detach_node=base.detach_node,
    destroy_node=base.destroy_node,
    set_prop=base.set_prop,
    set_listener=base.set_listener,
    run_host_effect=base.run_host_effect,
    set_window_title=base.set_window_title,
    schedule_flush?=base.schedule_flush,
    commit=base.commit,
    engine_layout=base.engine_layout,
    viewport_size=fn() {
      let (w, h) = layout_size.val
      let scale = win.backing_scale_factor()
      (w, h, if scale > 0.0 { scale } else { 2.0 })
    },
    titlebar_safe_insets=base.titlebar_safe_insets,
    measure_leaf=base.measure_leaf,
    set_frame=base.set_frame,
    set_scroll_content_size=base.set_scroll_content_size,
    set_scroll_offset=base.set_scroll_offset,
    bring_to_front=base.bring_to_front,
    set_popover_frame=base.set_popover_frame,
    apply_visuals=base.apply_visuals,
    set_tracked_states=base.set_tracked_states,
    custom_views=base.custom_views,
  )
  let root = @UiNativeReconciler.mount_root(
    root_ops,
    @ui.popover_app(emit~),
    (),
  )
  root.set_dark_mode(true)

  // Local keyboard monitor for fast keyboard reordering and channel switching.
  let key_monitor = if offscreen {
    None
  } else {
    @AppKit.NSEvent::add_local_monitor_for_events_matching_mask(
      @AppKit.NSEventMask::key_down(),
      handler=fn(ev) {
        guard visible.val else { return Some(ev) }
        let from_pop = match ev.window() {
          Some(w) => w.as_object() == win.as_object()
          None => false
        }
        guard from_pop || win.is_key_window() else { return Some(ev) }
        let code : Int32 = ev.key_code().to_int()
        let flags = ev.modifier_flags() &
          @AppKit.NSEventModifierFlags::device_independent_flags_mask()
        let cmd = @AppKit.NSEventModifierFlags::command()
        let opt = @AppKit.NSEventModifierFlags::option()
        let w = last_world.val
        let ch = w.active_channel
        let st = w.active_state()
        let count = st.ranked.length()

        if code == 53 {
          // Esc closes popover
          emit(@ui.CoreEvent(SetPopoverOpen(false)))
          return None
        }
        if code == 48 && flags.is_empty() {
          // Tab switches Input <-> Output
          selected_index.val = 0
          root.send(@ui.SetSelectedIndex(0))
          emit(@ui.CoreEvent(SelectChannel(ch.other())))
          return None
        }
        if code == 18 && flags.is_empty() {
          selected_index.val = 0
          root.send(@ui.SetSelectedIndex(0))
          emit(@ui.CoreEvent(SelectChannel(Input)))
          return None
        }
        if code == 19 && flags.is_empty() {
          selected_index.val = 0
          root.send(@ui.SetSelectedIndex(0))
          emit(@ui.CoreEvent(SelectChannel(Output)))
          return None
        }
        if code == 6 && flags == cmd {
          // ⌘Z Undo
          emit(@ui.CoreEvent(Undo))
          return None
        }
        if count == 0 {
          return Some(ev)
        }
        let sel = selected_index.val.max(0).min(count - 1)
        let sel_uid = st.ranked[sel].uid

        if code == 126 {
          // Up Arrow
          if flags == cmd {
            selected_index.val = 0
            root.send(@ui.SetSelectedIndex(0))
            emit(@ui.CoreEvent(MoveToTop(channel=ch, uid=sel_uid, now_ms=0L)))
            return None
          }
          if flags == opt {
            if sel > 0 {
              selected_index.val = sel - 1
              root.send(@ui.SetSelectedIndex(sel - 1))
              emit(@ui.CoreEvent(MoveUp(channel=ch, uid=sel_uid, now_ms=0L)))
            }
            return None
          }
          if flags.is_empty() {
            let next_sel = (sel - 1).max(0)
            selected_index.val = next_sel
            root.send(@ui.SetSelectedIndex(next_sel))
            root.flush()
            return None
          }
        }
        if code == 125 {
          // Down Arrow
          if flags == opt {
            if sel + 1 < count {
              selected_index.val = sel + 1
              root.send(@ui.SetSelectedIndex(sel + 1))
              emit(@ui.CoreEvent(MoveDown(channel=ch, uid=sel_uid, now_ms=0L)))
            }
            return None
          }
          if flags.is_empty() {
            let next_sel = (sel + 1).min(count - 1)
            selected_index.val = next_sel
            root.send(@ui.SetSelectedIndex(next_sel))
            root.flush()
            return None
          }
        }
        if code == 36 && flags.is_empty() {
          // Return activates / holds selected connected device
          emit(@ui.CoreEvent(HoldDevice(channel=ch, uid=sel_uid)))
          return None
        }
        if code == 51 && flags.is_empty() {
          // Backspace: forget if offline, otherwise block
          if st.connected_by_uid(sel_uid) is None {
            emit(
              @ui.CoreEvent(ForgetDevice(channel=ch, uid=sel_uid, now_ms=0L)),
            )
          } else {
            emit(@ui.CoreEvent(BlockDevice(channel=ch, uid=sel_uid, now_ms=0L)))
          }
          return None
        }
        Some(ev)
      },
    )
  }

  // Local mouse monitor for native drag-and-drop row reordering + hover feedback.
  let mouse_mask = @AppKit.NSEventMask::left_mouse_down() |
    @AppKit.NSEventMask::left_mouse_dragged() |
    @AppKit.NSEventMask::left_mouse_up() |
    @AppKit.NSEventMask::mouse_moved()
  let mouse_monitor = if offscreen {
    None
  } else {
    @AppKit.NSEvent::add_local_monitor_for_events_matching_mask(mouse_mask, handler=fn(
      ev,
    ) {
      guard visible.val else { return Some(ev) }
      let ev_type = ev.type_()
      let from_pop = match ev.window() {
        Some(w) => w.as_object() == win.as_object()
        None => false
      }
      let (cur_w, cur_h) = layout_size.val
      let loc = ev.location_in_window()
      let y_from_top = cur_h - loc.y
      let w = last_world.val
      let st = w.active_state()

      if ev_type == @AppKit.NSEventType::mouse_moved() {
        if from_pop {
          let hov : String? = match @ui.row_index_at_y(w, y_from_top) {
            Some(idx) if idx >= 0 && idx < st.ranked.length() =>
              Some(st.ranked[idx].uid)
            _ => None
          }
          if hov != last_hover.val {
            last_hover.val = hov
            root.send(@ui.SetHover(hov))
            root.flush()
          }
        }
        return Some(ev)
      }

      if ev_type == @AppKit.NSEventType::left_mouse_down() {
        drag_state.val = None
        if from_pop &&
          loc.x >= @ui.outer_pad_x &&
          loc.x <= cur_w - @ui.outer_pad_x - @ui.row_actions_zone_width {
          if @ui.row_index_at_y(w, y_from_top) is Some(idx) &&
            idx >= 0 &&
            idx < st.ranked.length() {
            selected_index.val = idx
            root.send(@ui.SetSelectedIndex(idx))
            drag_state.val = Some({
              from_idx: idx,
              uid: st.ranked[idx].uid,
              start_y: y_from_top,
              active: false,
              last_slot: idx,
            })
          }
        }
        return Some(ev)
      }

      if ev_type == @AppKit.NSEventType::left_mouse_dragged() {
        if drag_state.val is Some(ds) {
          let now_active = ds.active || (y_from_top - ds.start_y).abs() >= 5.0
          if now_active {
            let slot = @ui.drop_slot_at_y(w, y_from_top)
            if !ds.active || slot != ds.last_slot {
              root.send(@ui.DragUpdate(uid=Some(ds.uid), drop_slot=Some(slot)))
              root.flush()
            }
            drag_state.val = Some({ ..ds, active: true, last_slot: slot, })
            return None
          }
        }
        return Some(ev)
      }

      if ev_type == @AppKit.NSEventType::left_mouse_up() {
        if drag_state.val is Some(ds) {
          drag_state.val = None
          if ds.active {
            root.send(@ui.DragUpdate(uid=None, drop_slot=None))
            root.flush()
            let count = st.ranked.length()
            if @ui.drag_target_index(ds.from_idx, ds.last_slot, count)
              is Some(target_idx) {
              selected_index.val = target_idx
              root.send(@ui.SetSelectedIndex(target_idx))
              emit(
                @ui.CoreEvent(
                  MoveToIndex(
                    channel=w.active_channel,
                    uid=ds.uid,
                    index=target_idx,
                    now_ms=0L,
                  ),
                ),
              )
            }
            return None
          }
        }
        return Some(ev)
      }

      Some(ev)
    })
  }

  // Global outside-click monitor so clicking anywhere outside closes the popover,
  // while ignoring clicks on the status bar icon itself (so toggle never double-fires).
  let global_click_monitor = if offscreen {
    None
  } else {
    @AppKit.NSEvent::add_global_monitor_for_events_matching_mask(
      @AppKit.NSEventMask::left_mouse_down() |
      @AppKit.NSEventMask::right_mouse_down(),
      handler=fn(_ev) {
        guard visible.val else { return }
        let mouse = @AppKit.NSEvent::mouse_location()
        if point_in_rect(mouse, win.frame()) {
          return
        }
        if @sys.status_anchor_rect() is Some((ax, ay, aw, ah)) {
          let anchor = @CoreFoundation.CGRect::new(ax, ay, aw, ah)
          if point_in_rect(mouse, anchor) {
            return
          }
        }
        emit(@ui.CoreEvent(SetPopoverOpen(false)))
      },
    )
  }

  {
    win,
    surface,
    root,
    backdrop,
    clip,
    root_view,
    layout_size,
    last_world,
    visible,
    offscreen,
    key_monitor,
    mouse_monitor,
    global_click_monitor,
  }
}

///|
fn Popover::apply_size(
  self : Popover,
  width : Double,
  height : Double,
  reposition~ : Bool,
) -> Unit {
  self.layout_size.val = (width, height)
  let local_rect = @CoreFoundation.CGRect::new(0.0, 0.0, width, height)
  if self.offscreen {
    self.win.set_frame(
      @CoreFoundation.CGRect::new(-30000.0, -30000.0, width, height),
      display=true,
    )
  } else if reposition || !self.visible.val {
    self.win.set_frame(anchored_frame(width, height), display=true)
  } else {
    // Keep top edge pinned under the menu bar as rows expand/collapse!
    let cur = self.win.frame()
    let top_y = cur.origin.y + cur.size.height
    self.win.set_frame(
      @CoreFoundation.CGRect::new(cur.origin.x, top_y - height, width, height),
      display=true,
    )
  }
  self.backdrop.set_frame(local_rect)
  self.clip.set_frame(local_rect)
  if self.root_view is Some(rv) {
    rv.set_frame(local_rect)
  }
}

///|
pub fn Popover::render(self : Popover, world : @core.World) -> Unit {
  self.last_world.val = world
  let should_show = self.offscreen || world.popover_open
  if !should_show {
    if self.visible.val {
      self.visible.val = false
      self.win.order_out()
    }
    return
  }

  let was_visible = self.visible.val
  let w = @ui.popover_width
  let h = @ui.popover_height(world)
  self.apply_size(w, h, reposition=!was_visible)
  self.root.send(@ui.SyncWorld(world))
  self.root.flush()
  self.win.invalidate_shadow()

  if !was_visible {
    self.visible.val = true
    if self.offscreen {
      self.win.order_back()
    } else {
      self.win.make_key_and_order_front()
    }
  }
}

///|
pub fn Popover::send_ui(self : Popover, msg : @ui.PopoverMsg) -> Unit {
  self.root.send(msg)
  self.root.flush()
}

///|
pub fn Popover::surface(self : Popover) -> @UiAppKit.AppKitSurface {
  self.surface
}

///|
pub fn Popover::close(self : Popover) -> Unit {
  if self.key_monitor is Some(m) {
    @AppKit.NSEvent::remove_monitor(m)
    self.key_monitor = None
  }
  if self.mouse_monitor is Some(m) {
    @AppKit.NSEvent::remove_monitor(m)
    self.mouse_monitor = None
  }
  if self.global_click_monitor is Some(m) {
    @AppKit.NSEvent::remove_monitor(m)
    self.global_click_monitor = None
  }
  self.visible.val = false
  self.win.order_out()
  self.root.dispose()
  self.surface.close()
}
