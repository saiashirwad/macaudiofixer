///|
/// Pure `UiNative` view for the Audio Priority Popover.

///|
fn channel_dot_hex(world : @core.World, ch : @core.Channel) -> String {
  let st = world.channel(ch)
  if world.paused {
    accent_amber
  } else if st.is_all_connected_blocked() {
    accent_amber
  } else if st.hold_uid is Some(_) {
    accent_blue
  } else if st.active_device() is Some(_) {
    accent_green
  } else {
    ink_muted
  }
}

///|
fn channel_pill(
  world : @core.World,
  ch : @core.Channel,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let selected = world.active_channel == ch
  let st = world.channel(ch)
  let bg = if selected {
    "bg-[#323236] rounded-[9px] border border-[#FFFFFF1C]"
  } else {
    "bg-[#242426] rounded-[9px] border border-[#FFFFFF0A]"
  }
  let title_ink = if selected { ink_primary } else { ink_tertiary }
  let sub_ink = if selected { ink_secondary } else { ink_muted }
  let active_name = truncate_label(st.active_device_name(), 19)
  let inner = @UiNative.vstack(
    spacing=2.0,
    grow=true,
    height=switcher_height,
    justify=Center,
    padding=@UiNative.Insets::make(left=10.0, right=10.0),
    class=bg,
    [
      @UiNative.hstack(spacing=6.0, align=Center, [
        status_dot(channel_dot_hex(world, ch), size=6.0),
        ink_text(
          ch.label(),
          11.5,
          title_ink,
          weight=Semibold,
          testid="channel-title-\{ch.key()}",
        ),
        @UiNative.spacer(grow=true),
        if st.hold_uid is Some(_) {
          ink_text("Hold", 10.0, accent_blue, weight=Semibold)
        } else {
          ink_text("", 10.0, ink_muted)
        },
      ]),
      ink_text(
        active_name,
        11.5,
        sub_ink,
        weight=if selected { Medium } else { Regular },
        testid="channel-active-\{ch.key()}",
      ),
    ],
  )
  @UiNative.pressable(
    on_press=SelectChannel(ch),
    grow=true,
    testid="channel-tab-\{ch.key()}",
    [inner],
  )
}

///|
fn channel_switcher(world : @core.World) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    spacing=8.0,
    height=switcher_height,
    testid="channel-switcher",
    [channel_pill(world, Input), channel_pill(world, Output)],
  )
}

///|
fn mini_pill_button(
  label : String,
  on_press : PopoverMsg,
  testid : String,
  primary~ : Bool = false,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let bg = if primary {
    "bg-[#3A3A3E] rounded-[5px] border border-[#FFFFFF20]"
  } else {
    "bg-[#2C2C2E] rounded-[5px] border border-[#FFFFFF12]"
  }
  let ink = if primary { ink_primary } else { ink_secondary }
  @UiNative.pressable(on_press~, testid~, [
    @UiNative.hstack(
      height=22.0,
      align=Center,
      justify=Center,
      padding=@UiNative.Insets::make(left=8.0, right=8.0),
      class=bg,
      [ink_text(label, 11.0, ink, weight=Medium)],
    ),
  ])
}

///|
fn status_banner(world : @core.World) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv]? {
  let ch = world.active_channel
  let st = world.active_state()
  if world.paused {
    return Some(
      @UiNative.hstack(
        height=banner_height,
        spacing=8.0,
        align=Center,
        padding=@UiNative.Insets::make(left=10.0, right=8.0),
        class="bg-[#FF9F0A1A] rounded-[8px] border border-[#FF9F0A38]",
        testid="banner-paused",
        [
          status_dot(accent_amber, size=6.0),
          ink_text(
            "Auto-priority paused",
            12.0,
            ink_primary,
            weight=Medium,
            grow=true,
          ),
          mini_pill_button(
            "Resume",
            TogglePaused,
            "banner-resume",
            primary=true,
          ),
        ],
      ),
    )
  }
  if st.is_all_connected_blocked() {
    return Some(
      @UiNative.hstack(
        height=banner_height,
        spacing=8.0,
        align=Center,
        padding=@UiNative.Insets::make(left=10.0, right=8.0),
        class="bg-[#FF9F0A1A] rounded-[8px] border border-[#FF9F0A38]",
        testid="banner-all-blocked",
        [
          status_dot(accent_amber, size=6.0),
          ink_text(
            "All connected \{ch.label().to_lower()}s blocked",
            11.5,
            ink_primary,
            weight=Medium,
            grow=true,
          ),
          mini_pill_button(
            "Unblock…",
            ToggleBlockedTray,
            "banner-unblock",
            primary=true,
          ),
        ],
      ),
    )
  }
  if st.hold_device_name() is Some(name) {
    let hold_uid = st.hold_uid.unwrap_or("")
    return Some(
      @UiNative.hstack(
        height=banner_height,
        spacing=6.0,
        align=Center,
        padding=@UiNative.Insets::make(left=10.0, right=8.0),
        class="bg-[#0A84FF1C] rounded-[8px] border border-[#0A84FF40]",
        testid="banner-hold",
        [
          status_dot(accent_blue, size=6.0),
          ink_text(
            "Holding \{truncate_label(name, 16)}",
            11.5,
            ink_primary,
            weight=Medium,
            grow=true,
            flex_shrink=1.0,
          ),
          mini_pill_button(
            "Make #1",
            MoveToTop(ch, hold_uid),
            "banner-make-top",
          ),
          mini_pill_button("Auto", ClearHold(ch), "banner-auto", primary=true),
        ],
      ),
    )
  }
  None
}

///|
fn icon_btn(
  glyph : String,
  on_press : PopoverMsg,
  testid : String,
  ink~ : String = ink_secondary,
  tooltip? : String,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  @UiNative.pressable(on_press~, testid~, tooltip?, [
    @UiNative.hstack(
      width=22.0,
      height=22.0,
      align=Center,
      justify=Center,
      class="bg-[#FFFFFF0D] rounded-[5px]",
      [ink_text(glyph, 11.5, ink, weight=Semibold)],
    ),
  ])
}

///|
fn drop_slot(
  slot_idx : Int32,
  active : Bool,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let bar_class = if active {
    "bg-[#0A84FF] rounded-[1px]"
  } else {
    "bg-[#00000000]"
  }
  @UiNative.vstack(
    height=drop_slot_height,
    justify=Center,
    padding=@UiNative.Insets::make(left=6.0, right=6.0),
    testid="drop-slot-\{slot_idx}",
    [@UiNative.vstack(height=2.0, class=bar_class, [])],
  )
}

///|
fn device_subtitle(
  conn : @core.ConnectedDevice?,
  is_active : Bool,
  is_held : Bool,
) -> (String, String) {
  match conn {
    None => ("Offline", ink_muted)
    Some(d) => {
      let tr = d.transport.label()
      let tr_suffix = if tr.is_empty() { "" } else { " · \{tr}" }
      if is_held {
        ("Holding\{tr_suffix}", accent_blue)
      } else if is_active {
        ("Active\{tr_suffix}", accent_green)
      } else if tr.is_empty() {
        ("Connected", ink_tertiary)
      } else {
        (tr, ink_tertiary)
      }
    }
  }
}

///|
fn ranked_row(
  m : PopoverModel,
  ch : @core.Channel,
  st : @core.ChannelState,
  idx : Int32,
  total : Int32,
  entry : @core.RankedEntry,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let conn = st.connected_by_uid(entry.uid)
  let is_connected = conn is Some(_)
  let is_active = match conn {
    Some(d) => d.id == st.current_default_id && st.current_default_id != 0U
    None => false
  }
  let is_held = match st.hold_uid {
    Some(h) => h == entry.uid && is_connected
    None => false
  }
  let is_dragging = match m.drag_uid {
    Some(u) => u == entry.uid
    None => false
  }
  let is_hovered = match m.hovered_uid {
    Some(u) => u == entry.uid
    None => false
  }
  let is_selected = m.selected_index == idx

  let row_bg = if is_dragging {
    "bg-[#3A3A3F] rounded-[9px] border border-[#0A84FF88]"
  } else if is_held {
    "bg-[#0A84FF16] rounded-[9px] border border-[#0A84FF44]"
  } else if is_active {
    "bg-[#2B2B2F] rounded-[9px] border border-[#FFFFFF18]"
  } else if is_hovered || is_selected {
    "bg-[#27272A] rounded-[9px] border border-[#FFFFFF12]"
  } else {
    "bg-[#222225] rounded-[9px] border border-[#FFFFFF08]"
  }

  let dot_hex = if is_held {
    accent_blue
  } else if is_active {
    accent_green
  } else if is_connected {
    "#636366"
  } else {
    "#3A3A3C"
  }

  let name_ink = if is_connected { ink_primary } else { ink_tertiary }
  let (sub_text, sub_ink) = device_subtitle(conn, is_active, is_held)

  let left_body = @UiNative.hstack(
    spacing=7.0,
    align=Center,
    grow=true,
    flex_shrink=1.0,
    [
      ink_text(
        "⋮⋮",
        11.0,
        if is_dragging || is_hovered {
          ink_secondary
        } else {
          ink_muted
        },
        weight=Medium,
      ),
      @UiNative.hstack(width=14.0, justify=Center, [
        mono_text(
          "\{idx + 1}",
          11.0,
          if idx == 0 {
            Primary
          } else {
            Secondary
          },
          weight=Semibold,
          testid="row-rank-\{idx}",
        ),
      ]),
      status_dot(dot_hex, size=7.0),
      @UiNative.vstack(spacing=1.0, grow=true, flex_shrink=1.0, [
        ink_text(
          truncate_label(entry.name, 22),
          12.5,
          name_ink,
          weight=if is_active || is_held { Semibold } else { Medium },
          testid="row-name-\{idx}",
        ),
        ink_text(sub_text, 10.5, sub_ink, weight=Regular),
      ]),
    ],
  )

  let clickable_left = if is_connected {
    @UiNative.pressable(
      on_press=HoldDevice(ch, entry.uid),
      grow=true,
      testid="row-pick-\{idx}",
      tooltip="Click to use now (temporary hold) · Drag to reorder",
      [left_body],
    )
  } else {
    @UiNative.hstack(grow=true, testid="row-offline-\{idx}", [left_body])
  }

  let actions : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
  if idx > 0 {
    actions.push(
      icon_btn(
        "⤒",
        MoveToTop(ch, entry.uid),
        "row-top-\{idx}",
        ink=if is_hovered || is_selected { ink_primary } else { ink_secondary },
        tooltip="Set as #1 priority",
      ),
    )
  }
  if idx > 0 {
    actions.push(
      icon_btn(
        "↑",
        MoveUp(ch, entry.uid),
        "row-up-\{idx}",
        tooltip="Move up one",
      ),
    )
  }
  if idx + 1 < total {
    actions.push(
      icon_btn(
        "↓",
        MoveDown(ch, entry.uid),
        "row-down-\{idx}",
        tooltip="Move down one",
      ),
    )
  }
  actions.push(
    icon_btn(
      "⊘",
      BlockDevice(ch, entry.uid),
      "row-block-\{idx}",
      ink=ink_tertiary,
      tooltip="Block device (never auto-select)",
    ),
  )
  if !is_connected {
    actions.push(
      icon_btn(
        "×",
        ForgetDevice(ch, entry.uid),
        "row-forget-\{idx}",
        ink=ink_tertiary,
        tooltip="Forget offline device",
      ),
    )
  }

  @UiNative.hstack(
    height=row_height,
    spacing=6.0,
    align=Center,
    padding=@UiNative.Insets::make(left=8.0, right=8.0),
    class=row_bg,
    testid="ranked-row-\{idx}",
    [clickable_left, @UiNative.hstack(spacing=3.0, align=Center, actions)],
  )
}

///|
fn blocked_tray(
  world : @core.World,
) -> Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] {
  let ch = world.active_channel
  let st = world.active_state()
  guard !st.blocked.is_empty() else { return [] }
  let nodes : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = [
    @UiNative.vstack(height=6.0, []),
    hairline(),
    @UiNative.vstack(height=4.0, []),
  ]
  let chevron = if world.blocked_expanded { "▾" } else { "▸" }
  nodes.push(
    @UiNative.hstack(height=blocked_header_height, align=Center, [
      @UiNative.pressable(
        on_press=ToggleBlockedTray,
        grow=true,
        testid="blocked-toggle",
        [
          @UiNative.hstack(
            height=blocked_header_height,
            spacing=6.0,
            align=Center,
            grow=true,
            padding=@UiNative.Insets::make(left=4.0, right=4.0),
            [
              ink_text(
                "\{chevron} Blocked (\{st.blocked.length()})",
                11.5,
                ink_secondary,
                weight=Medium,
              ),
              @UiNative.spacer(grow=true),
              ink_text("Never auto-selected", 10.5, ink_muted),
            ],
          ),
        ],
      ),
    ]),
  )

  if world.blocked_expanded {
    let rows : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
    for i in 0..<st.blocked.length() {
      let b = st.blocked[i]
      let offline = st.connected_by_uid(b.uid) is None
      let right_btns : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = [
        mini_pill_button(
          "Unblock",
          UnblockDevice(ch, b.uid),
          "blocked-unblock-\{i}",
        ),
      ]
      if offline {
        right_btns.push(
          icon_btn(
            "×",
            ForgetDevice(ch, b.uid),
            "blocked-forget-\{i}",
            ink=ink_tertiary,
            tooltip="Forget offline device",
          ),
        )
      }
      rows.push(
        @UiNative.hstack(
          height=blocked_row_height,
          spacing=6.0,
          align=Center,
          padding=@UiNative.Insets::make(left=10.0, right=8.0),
          class="bg-[#202023] rounded-[7px] border border-[#FFFFFF08]",
          testid="blocked-row-\{i}",
          [
            ink_text(
              truncate_label(b.name, 22),
              12.0,
              ink_tertiary,
              grow=true,
              flex_shrink=1.0,
            ),
            if offline {
              ink_text("Offline", 10.5, ink_muted)
            } else {
              ink_text("", 10.5, ink_muted)
            },
            @UiNative.hstack(spacing=4.0, align=Center, right_btns),
          ],
        ),
      )
    }
    nodes.push(@UiNative.vstack(height=4.0, []))
    nodes.push(@UiNative.vstack(spacing=blocked_row_gap, rows))
    nodes.push(@UiNative.vstack(height=4.0, []))
  }
  nodes
}

///|
fn footer_bar(world : @core.World) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let left : @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] = match world.undo {
    Some(u) =>
      @UiNative.hstack(spacing=6.0, align=Center, grow=true, flex_shrink=1.0, [
        ink_text(
          truncate_label(u.label, 20),
          11.0,
          ink_secondary,
          flex_shrink=1.0,
          testid="undo-label",
        ),
        mini_pill_button("Undo", Undo, "footer-undo", primary=true),
      ])
    None => {
      let msg = if !world.status_notice.is_empty() {
        truncate_label(world.status_notice, 26)
      } else {
        "Drag rows or ⌥↑↓"
      }
      ink_text(
        msg,
        11.0,
        if !world.status_notice.is_empty() {
          ink_tertiary
        } else {
          ink_muted
        },
        grow=true,
        flex_shrink=1.0,
        testid="footer-status",
      )
    }
  }

  let login_pill = @UiNative.pressable(
    on_press=ToggleLaunchAtLogin,
    testid="footer-login",
    tooltip="Start MacAudioFixer at login",
    [
      @UiNative.hstack(
        height=22.0,
        spacing=5.0,
        align=Center,
        padding=@UiNative.Insets::make(left=7.0, right=7.0),
        class=if world.launch_at_login {
          "bg-[#2C2C2E] rounded-[5px] border border-[#30D15844]"
        } else {
          "bg-[#242426] rounded-[5px] border border-[#FFFFFF10]"
        },
        [
          status_dot(
            if world.launch_at_login {
              accent_green
            } else {
              ink_muted
            },
            size=5.0,
          ),
          ink_text(
            "Login",
            10.5,
            if world.launch_at_login {
              ink_primary
            } else {
              ink_tertiary
            },
            weight=Medium,
          ),
        ],
      ),
    ],
  )

  let pause_pill = mini_pill_button(
    if world.paused {
      "Resume"
    } else {
      "Pause"
    },
    TogglePaused,
    "footer-pause",
  )

  let quit_btn = @UiNative.pressable(on_press=Quit, testid="footer-quit", [
    @UiNative.hstack(
      height=22.0,
      align=Center,
      padding=@UiNative.Insets::make(left=6.0, right=4.0),
      [ink_text("Quit", 11.0, ink_muted, weight=Medium)],
    ),
  ])

  @UiNative.hstack(
    height=footer_height,
    spacing=6.0,
    align=Center,
    testid="popover-footer",
    [left, login_pill, pause_pill, quit_btn],
  )
}

///|
pub fn popover_view(m : PopoverModel) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let w = m.world
  let ch = w.active_channel
  let st = w.active_state()

  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
  kids.push(channel_switcher(w))
  kids.push(@UiNative.vstack(height=switcher_gap, []))

  if status_banner(w) is Some(banner) {
    kids.push(banner)
    kids.push(@UiNative.vstack(height=banner_gap, []))
  }

  // Priority ladder section header
  kids.push(
    @UiNative.hstack(
      height=section_header_height,
      align=Center,
      padding=@UiNative.Insets::make(left=4.0, right=4.0),
      [
        ink_text("PRIORITY ORDER", 10.0, ink_muted, weight=Semibold),
        @UiNative.spacer(grow=true),
        ink_text(
          if m.drag_uid is Some(_) {
            "Drop to reorder"
          } else {
            "Highest connected wins"
          },
          10.5,
          if m.drag_uid is Some(_) {
            accent_blue
          } else {
            ink_muted
          },
        ),
      ],
    ),
  )
  kids.push(@UiNative.vstack(height=section_header_gap, []))

  // Priority ladder rows with fixed-height drop slots (zero layout shift!)
  let count = st.ranked.length()
  if count == 0 {
    kids.push(
      @UiNative.hstack(
        height=empty_ladder_height,
        align=Center,
        justify=Center,
        class="bg-[#222225] rounded-[9px] border border-[#FFFFFF08]",
        testid="empty-ladder",
        [
          ink_text(
            if st.blocked.is_empty() {
              "No \{ch.label().to_lower()} devices detected"
            } else {
              "All devices are in Blocked below"
            },
            12.0,
            ink_tertiary,
          ),
        ],
      ),
    )
  } else {
    let ladder_nodes : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
    for i in 0..<count {
      let slot_active = match m.drag_drop_slot {
        Some(s) => s == i
        None => false
      }
      ladder_nodes.push(drop_slot(i, slot_active))
      ladder_nodes.push(ranked_row(m, ch, st, i, count, st.ranked[i]))
    }
    let last_slot_active = match m.drag_drop_slot {
      Some(s) => s == count
      None => false
    }
    ladder_nodes.push(drop_slot(count, last_slot_active))
    kids.push(
      @UiNative.vstack(spacing=0.0, testid="priority-ladder", ladder_nodes),
    )
  }

  for node in blocked_tray(w) {
    kids.push(node)
  }

  kids.push(@UiNative.vstack(height=8.0, []))
  kids.push(hairline())
  kids.push(@UiNative.vstack(height=4.0, []))
  kids.push(footer_bar(w))

  @UiNative.vstack(
    spacing=0.0,
    grow=true,
    padding=@UiNative.Insets::make(
      top=outer_pad_top,
      right=outer_pad_x,
      bottom=outer_pad_bottom,
      left=outer_pad_x,
    ),
    testid="popover-root",
    kids,
  )
}
