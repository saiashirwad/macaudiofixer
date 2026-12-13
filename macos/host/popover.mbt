///|
/// Anchored floating popover (`NSPanel`) hosting `@ui.popover_app`, with native
/// mouse click/drag-to-reorder/drag-to-block, volume slider drags, hover tracking, 60fps spring
/// layout animations, outside-click dismissal, and keyboard shortcuts (`Esc`,
/// `⌘Z` Undo, `Backspace` to forget hovered offline device).

///|
let popover_panel_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
priv struct DragState {
  channel : @core.Channel
  uid : String
  from_zone : @ui.RowZone
  from_idx : Int32
  start_x : Double
  start_y : Double
  active : Bool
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
/// Corner radius matching `events.html` (`.pop { border-radius: 14px }`).
let faceplate_radius : Double = 14.0

///|
fn create_popover_panel(
  width : Double,
  height : Double,
  on_cancel~ : () -> Unit,
) -> (@AppKit.NSWindow, @AppKit.NSView) {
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
  let content = @AppKit.NSView::with_frame(rect)
  content.set_wants_layer(true)
  let clip = @AppKit.NSView::with_frame(rect)
  clip.set_corner_radius(faceplate_radius)
  if clip.layer() is Some(layer) {
    layer.set_corner_curve(
      @QuartzCore.k_ca_corner_curve_continuous().unwrap_or("continuous"),
    )
  }
  content.add_subview(clip)
  win.set_view(view=content)
  (win, clip)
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
fn resize_panel_views(
  win : @AppKit.NSWindow,
  clip : @AppKit.NSView,
  root_view : @AppKit.NSView?,
  layout_size : Ref[(Double, Double)],
  visible : Ref[Bool],
  offscreen : Bool,
  width : Double,
  height : Double,
  reposition~ : Bool,
) -> Unit {
  layout_size.val = (width, height)
  let local_rect = @CoreFoundation.CGRect::new(0.0, 0.0, width, height)
  if offscreen {
    win.set_frame(
      @CoreFoundation.CGRect::new(-30000.0, -30000.0, width, height),
      display=true,
    )
  } else if reposition || !visible.val {
    win.set_frame(anchored_frame(width, height), display=true)
  } else {
    // Keep top edge pinned under the menu bar as rows expand/collapse!
    let cur = win.frame()
    let top_y = cur.origin.y + cur.size.height
    win.set_frame(
      @CoreFoundation.CGRect::new(cur.origin.x, top_y - height, width, height),
      display=true,
    )
  }
  clip.set_frame(local_rect)
  if root_view is Some(rv) {
    rv.set_frame(local_rect)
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
  @UiAppKit.set_app_appearance(app, None)
  let init_w = @ui.popover_width
  let init_h = @ui.popover_height(@core.World::default())
  let (win, clip) = create_popover_panel(init_w, init_h, on_cancel=fn() {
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
  let drag_state : Ref[DragState?] = { val: None, }
  let last_hover : Ref[(@core.Channel, String)?] = { val: None, }
  let last_hover_track : Ref[Bool] = { val: false, }
  let volume_drag : Ref[(@core.Channel, String)?] = { val: None, }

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
    schedule_frame?=base.schedule_frame,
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
    @ui.popover_app(emit~, animate=!offscreen),
    (),
  )
  let navigate = fn(page : @ui.Page) {
    last_hover.val = None
    last_hover_track.val = false
    volume_drag.val = None
    drag_state.val = None
    resize_panel_views(
      win,
      clip,
      root_view,
      layout_size,
      visible,
      offscreen,
      @ui.popover_width,
      @ui.page_height(last_world.val, page),
      reposition=false,
    )
    root.send(@ui.Navigate(page))
    root.flush()
    win.invalidate_shadow()
  }

  // Local keyboard monitor: Esc closes, ⌘Z undoes, Backspace forgets hovered offline device.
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

        if code == 53 {
          match root.model().page {
            Quick(None) => emit(@ui.CoreEvent(SetPopoverOpen(false)))
            _ => navigate(Quick(None))
          }
          return None
        }
        if code == 6 && flags == cmd {
          emit(@ui.CoreEvent(Undo(now_ms=0L)))
          return None
        }
        if code == 51 && flags.is_empty() && root.model().page == Priorities {
          if last_hover.val is Some((ch, uid)) {
            let st = last_world.val.channel(ch)
            if st.connected_by_uid(uid) is None {
              emit(@ui.CoreEvent(ForgetDevice(channel=ch, uid~, now_ms=0L)))
              return None
            }
          }
        }
        Some(ev)
      },
    )
  }

  // Local mouse monitor for row click-to-hold/unblock, drag-to-reorder/block,
  // volume slider drags (pointer over the track), and hover footer copy. Section header "Back to auto" pills pass straight
  // through to their native `pressable`.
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
      let in_bounds = from_pop &&
        loc.x >= 0.0 &&
        loc.x <= cur_w &&
        loc.y >= 0.0 &&
        loc.y <= cur_h
      let y_from_top = cur_h - loc.y
      let w = last_world.val

      if root.model().page is Quick(expanded) {
        if ev_type == @AppKit.NSEventType::left_mouse_down() && in_bounds {
          volume_drag.val = None
          for row in @ui.quick_rows(w, expanded) {
            if y_from_top < row.top || y_from_top >= row.top + row.height {
              continue
            }
            match row.item {
              Heading(ch, _) =>
                navigate(
                  Quick(if expanded == Some(ch) { None } else { Some(ch) }),
                )
              Choice(ch, d) => {
                navigate(Quick(None))
                emit(
                  @ui.CoreEvent(HoldDevice(channel=ch, uid=d.uid, now_ms=0L)),
                )
              }
              Automatic(ch) => {
                navigate(Quick(None))
                emit(@ui.CoreEvent(ClearHold(channel=ch, now_ms=0L)))
              }
              Level(ch, d) =>
                if loc.x >= @ui.quick_left - 10.0 &&
                  loc.x <= @ui.quick_right + 10.0 &&
                  @ui.slider_volume(w, ch, d.uid) is Some(_) {
                  volume_drag.val = Some((ch, d.uid))
                  root.send(@ui.VolumeDrag(ch, d.uid, @ui.quick_volume(loc.x)))
                  root.flush()
                }
              NoAlternatives => ()
              Edit => navigate(Priorities)
            }
            return None
          }
        }
        if volume_drag.val is Some((ch, uid)) {
          if ev_type == @AppKit.NSEventType::left_mouse_dragged() {
            root.send(@ui.VolumeDrag(ch, uid, @ui.quick_volume(loc.x)))
            root.flush()
            return None
          }
          if ev_type == @AppKit.NSEventType::left_mouse_up() {
            volume_drag.val = None
            root.send(@ui.VolumeDragEnd)
            root.flush()
            return None
          }
        }
        return Some(ev)
      }

      let update_hover = fn() {
        let hov : (@core.Channel, String)? = if in_bounds {
          @ui.row_hit_at_y(w, y_from_top).map(fn(hit) { (hit.channel, hit.uid) })
        } else {
          None
        }
        let on_track = hov is Some(_) && @ui.in_slider_x(loc.x)
        if hov != last_hover.val || on_track != last_hover_track.val {
          last_hover.val = hov
          last_hover_track.val = on_track
          root.send(
            if on_track {
              @ui.SetTrackHover(hov)
            } else {
              @ui.SetHover(hov)
            },
          )
          root.flush()
        }
      }

      if ev_type == @AppKit.NSEventType::mouse_moved() {
        update_hover()
        return Some(ev)
      }

      if ev_type == @AppKit.NSEventType::left_mouse_down() {
        drag_state.val = None
        volume_drag.val = None
        if in_bounds && loc.x < 155.0 && y_from_top < @ui.top_pad {
          navigate(Quick(None))
          return None
        }
        let hit_opt = if in_bounds {
          @ui.row_hit_at_y(w, y_from_top)
        } else {
          None
        }
        if hit_opt is Some(hit) {
          if w.channel(hit.channel).is_locked(hit.channel, hit.uid) {
            return None
          }
          if loc.x >= @ui.popover_width - 40.0 {
            let event : @core.Event = match hit.zone {
              Rank => BlockDevice(channel=hit.channel, uid=hit.uid, now_ms=0L)
              Block =>
                UnblockDevice(channel=hit.channel, uid=hit.uid, now_ms=0L)
            }
            root.send(@ui.SetHover(None))
            last_hover.val = None
            emit(@ui.CoreEvent(event))
            return None
          }
        }
        // Pressing on a slider's track sets the volume right away and keeps
        // following horizontal drags; name/marker presses stay hold/reorder.
        if hit_opt is Some(hit) &&
          @ui.in_slider_x(loc.x) &&
          @ui.slider_volume(w, hit.channel, hit.uid) is Some(_) {
          volume_drag.val = Some((hit.channel, hit.uid))
          root.send(
            @ui.VolumeDrag(hit.channel, hit.uid, @ui.volume_at_x(loc.x)),
          )
          root.flush()
          return None
        }
        if hit_opt is Some(hit) {
          drag_state.val = Some({
            channel: hit.channel,
            uid: hit.uid,
            from_zone: hit.zone,
            from_idx: hit.index,
            start_x: loc.x,
            start_y: y_from_top,
            active: false,
          })
          return None
        }
        return Some(ev)
      }

      if ev_type == @AppKit.NSEventType::left_mouse_dragged() {
        if volume_drag.val is Some((ch, uid)) {
          root.send(@ui.VolumeDrag(ch, uid, @ui.volume_at_x(loc.x)))
          root.flush()
          return None
        }
        if drag_state.val is Some(ds) {
          let dx = loc.x - ds.start_x
          let dy = y_from_top - ds.start_y
          let now_active = ds.active || dx * dx + dy * dy >= 16.0
          if now_active {
            let (tz, ti) = @ui.drag_target_at_y(
              w,
              ds.channel,
              ds.from_zone,
              y_from_top,
            )
            let preview : @ui.DragPreview = {
              channel: ds.channel,
              uid: ds.uid,
              from_zone: ds.from_zone,
              from_index: ds.from_idx,
              pointer_y: y_from_top,
              target_zone: tz,
              target_index: ti,
            }
            let next_h = @ui.popover_height(w, drag=Some(preview))
            if (next_h - cur_h).abs() > 0.5 {
              resize_panel_views(
                win,
                clip,
                root_view,
                layout_size,
                visible,
                offscreen,
                @ui.popover_width,
                next_h,
                reposition=false,
              )
            }
            drag_state.val = Some({ ..ds, active: true, })
            root.send(@ui.DragMove(preview))
            root.flush()
            return None
          }
          return None
        }
        return Some(ev)
      }

      if ev_type == @AppKit.NSEventType::left_mouse_up() {
        if volume_drag.val is Some(_) {
          volume_drag.val = None
          root.send(@ui.VolumeDragEnd)
          root.flush()
          update_hover()
          return None
        }
        if drag_state.val is Some(ds) {
          drag_state.val = None
          if ds.active {
            let next_h = @ui.popover_height(w)
            if (next_h - cur_h).abs() > 0.5 {
              resize_panel_views(
                win,
                clip,
                root_view,
                layout_size,
                visible,
                offscreen,
                @ui.popover_width,
                next_h,
                reposition=false,
              )
            }
            root.send(@ui.DragEnd)
            root.flush()
          } else {
            root.send(@ui.ClickRow(ds.channel, ds.uid))
            root.flush()
          }
          return None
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
pub fn Popover::render_at(
  self : Popover,
  world : @core.World,
  now_ms~ : Int64,
  tz_offset_min~ : Int32,
  drag~ : @ui.DragPreview? = None,
  theme? : @ui.Theme,
  page? : @ui.Page,
) -> Unit {
  self.last_world.val = world
  let should_show = self.offscreen || world.popover_open
  if !should_show {
    if self.visible.val {
      self.visible.val = false
      self.root.send(@ui.Navigate(Quick(None)))
      self.root.send(@ui.VolumeDragEnd)
      self.root.send(@ui.DragCancel)
      self.root.flush()
      self.win.order_out()
    }
    return
  }

  let was_visible = self.visible.val
  let w = @ui.popover_width
  let screen = page.unwrap_or(
    if self.offscreen {
      @ui.Priorities
    } else {
      self.root.model().page
    },
  )
  let h = match screen {
    Priorities => @ui.popover_height(world, drag~)
    Quick(_) => @ui.page_height(world, screen)
  }
  if screen != self.root.model().page {
    self.root.send(@ui.Navigate(screen))
  }
  resize_panel_views(
    self.win,
    self.clip,
    self.root_view,
    self.layout_size,
    self.visible,
    self.offscreen,
    w,
    h,
    reposition=!was_visible,
  )
  let appearance = match theme {
    Some(t) => t
    None =>
      match
        @Foundation.NSUserDefaults::standard_user_defaults().string_for_key(
          "AppleInterfaceStyle",
        ) {
        Some(style) if style.contains("Dark") => @ui.Dark
        _ => @ui.Light
      }
  }
  if self.offscreen {
    let name = if appearance == Dark {
      "NSAppearanceNameDarkAqua"
    } else {
      "NSAppearanceNameAqua"
    }
    self.win
    .as_nsappearancecustomization()
    .set_appearance(@AppKit.NSAppearance::appearance_named(name))
  }
  self.root.set_dark_mode(appearance == Dark)
  self.root.send(@ui.SetTheme(appearance))
  self.root.send(@ui.SyncWorld(world, now_ms~, tz_offset_min~))
  match drag {
    Some(d) => self.root.send(@ui.DragMove(d))
    None => self.root.send(@ui.DragCancel)
  }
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
pub fn Popover::render(self : Popover, world : @core.World) -> Unit {
  self.render_at(
    world,
    now_ms=@sys.now_ms(),
    tz_offset_min=local_tz_offset_min(),
  )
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
