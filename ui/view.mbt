///|
/// Pure `UiNative` view for the Audio Priority Popover, styled as a studio
/// rack: VFD glass readout, hardware channel keys, a recessed priority rack,
/// and a quiet utility strip.

///|
priv enum ChannelStatus {
  Active
  Holding
  Paused
  AllBlocked
  NoSignal
}

///|
fn channel_status(world : @core.World, ch : @core.Channel) -> ChannelStatus {
  let st = world.channel(ch)
  if world.paused {
    Paused
  } else if st.is_all_connected_blocked() {
    AllBlocked
  } else if st.hold_device_name() is Some(_) {
    Holding
  } else if st.active_device() is Some(_) {
    Active
  } else {
    NoSignal
  }
}

///|
fn ChannelStatus::label(self : ChannelStatus) -> String {
  match self {
    Active => "ACTIVE"
    Holding => "HOLDING"
    Paused => "PAUSED"
    AllBlocked => "ALL BLOCKED"
    NoSignal => "NO SIGNAL"
  }
}

///|
fn ChannelStatus::led_hex(self : ChannelStatus) -> String {
  match self {
    Active => phosphor
    Holding | Paused | AllBlocked => accent_amber
    NoSignal => led_off
  }
}

///|
fn ChannelStatus::token(self : ChannelStatus) -> @UiNative.ColorToken {
  match self {
    Active => Teal
    Holding | Paused | AllBlocked => Orange
    NoSignal => Tertiary
  }
}

///|
fn readout_name(st : @core.ChannelState) -> String {
  match st.active_device() {
    Some(d) => d.name
    None => "—"
  }
}

///|
/// VFD glass window: selected channel's status + active device, the other
/// channel's active device, and the blocked count — all at a glance.
fn vfd_readout(world : @core.World) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let ch = world.active_channel
  let other = ch.other()
  let st = world.channel(ch)
  let status = channel_status(world, ch)
  let transport = match st.active_device() {
    Some(d) if !d.transport.label().is_empty() =>
      " · \{d.transport.label().to_upper()}"
    _ => ""
  }
  let blocked_n = st.blocked.length()
  let top_line = @UiNative.hstack(height=13.0, spacing=6.0, align=Center, [
    status_dot(status.led_hex(), size=5.0),
    mono_text(
      "\{status.label()}\{transport}",
      9.0,
      status.token(),
      weight=Medium,
      testid="readout-status",
    ),
    @UiNative.spacer(grow=true),
    mono_text(other.short_label().to_upper(), 9.0, Tertiary, weight=Medium),
    ink_text(
      truncate_label(readout_name(world.channel(other)), 24),
      10.5,
      phosphor_dim,
      weight=Medium,
      testid="channel-active-\{other.key()}",
    ),
  ])
  let main_line = @UiNative.hstack(height=22.0, spacing=8.0, align=Center, [
    ink_text(
      truncate_label(readout_name(st), 24),
      16.0,
      if status is NoSignal {
        ink_muted
      } else {
        phosphor
      },
      weight=Semibold,
      grow=true,
      flex_shrink=1.0,
      testid="channel-active-\{ch.key()}",
    ),
    if blocked_n > 0 {
      mono_text("\{blocked_n} BLOCKED", 9.0, Orange, weight=Medium)
    } else {
      mono_text("", 9.0, Tertiary)
    },
  ])
  @UiNative.vstack(
    height=readout_height,
    class="bg-[#0B1013] rounded-[9px] border border-[#5CE8F51F]",
    testid="vfd-readout",
    [
      bevel_edge(bevel_shadow, inset=9.0),
      @UiNative.vstack(
        grow=true,
        spacing=4.0,
        justify=Center,
        padding=@UiNative.Insets::make(left=12.0, right=12.0),
        [top_line, main_line],
      ),
    ],
  )
}

///|
fn channel_key(
  world : @core.World,
  ch : @core.Channel,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let selected = world.active_channel == ch
  let led = if selected {
    channel_status(world, ch).led_hex()
  } else {
    match channel_status(world, ch) {
      Active | NoSignal => led_off
      s => s.led_hex()
    }
  }
  let plate = if selected {
    "bg-[#111417] rounded-[7px] border border-[#5CE8F538]"
  } else {
    "bg-[#2A2E34] rounded-[7px] border border-[#FFFFFF12]"
  }
  let key = @UiNative.vstack(height=selector_height, grow=true, class=plate, [
    bevel_edge(if selected { bevel_shadow } else { bevel_highlight }),
    @UiNative.hstack(grow=true, spacing=7.0, align=Center, justify=Center, [
      status_dot(led, size=5.0),
      mono_text(
        ch.label().to_upper(),
        10.0,
        if selected {
          Teal
        } else {
          Secondary
        },
        weight=Semibold,
        testid="channel-title-\{ch.key()}",
      ),
    ]),
  ])
  @UiNative.pressable(
    on_press=SelectChannel(ch),
    grow=true,
    testid="channel-tab-\{ch.key()}",
    [key],
  )
}

///|
fn channel_switcher(world : @core.World) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  @UiNative.hstack(
    spacing=6.0,
    height=selector_height,
    testid="channel-switcher",
    [channel_key(world, Input), channel_key(world, Output)],
  )
}

///|
fn mini_pill_button(
  label : String,
  on_press : PopoverMsg,
  testid : String,
  primary~ : Bool = false,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let plate = if primary {
    "bg-[#353A41] rounded-[5px] border border-[#FFFFFF1C]"
  } else {
    "bg-[#2A2E34] rounded-[5px] border border-[#FFFFFF10]"
  }
  @UiNative.pressable(on_press~, testid~, [
    @UiNative.hstack(
      height=22.0,
      align=Center,
      justify=Center,
      padding=@UiNative.Insets::make(left=8.0, right=8.0),
      class=plate,
      [
        ink_text(
          label,
          11.0,
          if primary {
            ink_primary
          } else {
            ink_secondary
          },
          weight=Medium,
        ),
      ],
    ),
  ])
}

///|
/// Amber annunciator strip for states that need an action.
fn annunciator(
  text : String,
  testid : String,
  buttons : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]],
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = [
    status_dot(accent_amber, size=5.0),
    ink_text(text, 11.5, ink_primary, weight=Medium, grow=true, flex_shrink=1.0),
  ]
  for b in buttons {
    kids.push(b)
  }
  @UiNative.hstack(
    height=banner_height,
    spacing=6.0,
    align=Center,
    padding=@UiNative.Insets::make(left=11.0, right=6.0),
    class="bg-[#F5A6230B] rounded-[8px] border border-[#F5A6232E]",
    testid~,
    kids,
  )
}

///|
fn status_banner(world : @core.World) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv]? {
  let ch = world.active_channel
  let st = world.active_state()
  if st.is_all_connected_blocked() {
    return Some(
      annunciator(
        "All \{ch.label().to_lower()}s blocked",
        "banner-all-blocked",
        [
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
      annunciator("Holding \{truncate_label(name, 16)}", "banner-hold", [
        mini_pill_button("Make #1", MoveToTop(ch, hold_uid), "banner-make-top"),
        mini_pill_button("Auto", ClearHold(ch), "banner-auto", primary=true),
      ]),
    )
  }
  None
}

///|
/// Inline rack action, milled into the row: a darker recess, no raised chrome.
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
      class="bg-[#00000033] rounded-[5px] border border-[#FFFFFF08]",
      [ink_text(glyph, 11.0, ink, weight=Semibold)],
    ),
  ])
}

///|
fn drop_slot(
  slot_idx : Int32,
  active : Bool,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let bar_class = if active {
    "bg-[\{phosphor}] rounded-[1px]"
  } else {
    "bg-[#00000000]"
  }
  @UiNative.vstack(
    height=drop_slot_height,
    justify=Center,
    padding=@UiNative.Insets::make(left=8.0, right=8.0),
    testid="drop-slot-\{slot_idx}",
    [@UiNative.vstack(height=2.0, class=bar_class, [])],
  )
}

///|
fn device_subtitle(
  conn : @core.ConnectedDevice?,
  is_active : Bool,
  is_held : Bool,
) -> (String, @UiNative.ColorToken) {
  match conn {
    None => ("OFFLINE", Tertiary)
    Some(d) => {
      let tr = d.transport.label().to_upper()
      let tr_suffix = if tr.is_empty() { "" } else { " · \{tr}" }
      if is_held {
        ("HOLDING\{tr_suffix}", Orange)
      } else if is_active {
        ("ACTIVE\{tr_suffix}", Teal)
      } else if tr.is_empty() {
        ("STANDBY", Tertiary)
      } else {
        (tr, Tertiary)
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

  let plate = if is_dragging {
    "bg-[#262B31] rounded-[7px] border border-[#5CE8F573]"
  } else if is_held {
    "bg-[#201F1C] rounded-[7px] border border-[#F5A62338]"
  } else if is_active {
    "bg-[#17232A] rounded-[7px] border border-[#5CE8F524]"
  } else if !is_connected {
    "bg-[#16181C] rounded-[7px] border border-[#FFFFFF06]"
  } else if is_hovered || is_selected {
    "bg-[#22262B] rounded-[7px] border border-[#FFFFFF10]"
  } else {
    "bg-[#1C1F24] rounded-[7px] border border-[#FFFFFF0A]"
  }

  // Edge glow + LED: phosphor for the live device, amber for a hold.
  let signal_hex = if is_held {
    Some(accent_amber)
  } else if is_active {
    Some(phosphor)
  } else {
    None
  }
  let led_hex = match signal_hex {
    Some(h) => h
    None => if is_connected { "#4A5058" } else { "#2A2E34" }
  }
  let edge_class = match signal_hex {
    Some(h) => "bg-[\{h}] rounded-[1px]"
    None => "bg-[#00000000]"
  }

  let name_ink = if !is_connected {
    ink_tertiary
  } else if signal_hex is Some(_) {
    ink_primary
  } else {
    "#D3D8DD"
  }
  let (sub_text, sub_token) = device_subtitle(conn, is_active, is_held)

  let left_body = @UiNative.hstack(
    spacing=8.0,
    align=Center,
    grow=true,
    flex_shrink=1.0,
    [
      ink_text(
        "⋮⋮",
        10.0,
        if is_dragging || is_hovered {
          ink_tertiary
        } else {
          "#41474E"
        },
        weight=Medium,
      ),
      @UiNative.hstack(width=16.0, justify=Center, [
        mono_text(
          if idx + 1 < 10 {
            "0\{idx + 1}"
          } else {
            "\{idx + 1}"
          },
          10.0,
          if signal_hex is Some(_) {
            Primary
          } else {
            Tertiary
          },
          weight=Medium,
          testid="row-rank-\{idx}",
        ),
      ]),
      status_dot(led_hex, size=6.0),
      @UiNative.vstack(spacing=2.0, grow=true, flex_shrink=1.0, [
        ink_text(
          truncate_label(entry.name, 22),
          12.5,
          name_ink,
          weight=if signal_hex is Some(_) { Semibold } else { Medium },
          testid="row-name-\{idx}",
        ),
        mono_text(sub_text, 8.5, sub_token, weight=Medium),
      ]),
    ],
  )

  let clickable_left = if is_connected {
    @UiNative.pressable(
      on_press=HoldDevice(ch, entry.uid),
      grow=true,
      testid="row-pick-\{idx}",
      tooltip="Use temporarily",
      [left_body],
    )
  } else {
    @UiNative.hstack(grow=true, testid="row-offline-\{idx}", [left_body])
  }

  let btn_ink = if is_hovered || is_selected {
    ink_secondary
  } else {
    ink_tertiary
  }
  let actions : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
  if idx > 0 {
    actions.push(
      icon_btn(
        "⤒",
        MoveToTop(ch, entry.uid),
        "row-top-\{idx}",
        ink=btn_ink,
        tooltip="Make #1",
      ),
    )
    actions.push(
      icon_btn(
        "↑",
        MoveUp(ch, entry.uid),
        "row-up-\{idx}",
        ink=btn_ink,
        tooltip="Move up",
      ),
    )
  }
  if idx + 1 < total {
    actions.push(
      icon_btn(
        "↓",
        MoveDown(ch, entry.uid),
        "row-down-\{idx}",
        ink=btn_ink,
        tooltip="Move down",
      ),
    )
  }
  actions.push(
    icon_btn(
      "⊘",
      BlockDevice(ch, entry.uid),
      "row-block-\{idx}",
      ink=ink_tertiary,
      tooltip="Block",
    ),
  )
  if !is_connected {
    actions.push(
      icon_btn(
        "×",
        ForgetDevice(ch, entry.uid),
        "row-forget-\{idx}",
        ink=ink_tertiary,
        tooltip="Forget",
      ),
    )
  }

  @UiNative.vstack(height=row_height, class=plate, testid="ranked-row-\{idx}", [
    bevel_edge(
      if is_connected {
        bevel_highlight
      } else {
        "#FFFFFF06"
      },
      inset=7.0,
    ),
    @UiNative.hstack(
      grow=true,
      spacing=6.0,
      align=Center,
      padding=@UiNative.Insets::make(left=3.0, right=7.0),
      [
        @UiNative.vstack(width=2.0, height=20.0, class=edge_class, []),
        clickable_left,
        @UiNative.hstack(spacing=3.0, align=Center, actions),
      ],
    ),
  ])
}

///|
fn blocked_tray(world : @core.World) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv]? {
  let ch = world.active_channel
  let st = world.active_state()
  guard !st.blocked.is_empty() else { return None }
  let nodes : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = [
    @UiNative.vstack(height=6.0, key="blocked-top-gap", []),
    @UiNative.vstack(height=1.0, class=hairline_class, key="blocked-hairline", []),
    @UiNative.vstack(height=4.0, key="blocked-head-gap", []),
  ]
  let chevron = if world.blocked_expanded { "▾" } else { "▸" }
  nodes.push(
    @UiNative.hstack(
      height=blocked_header_height,
      align=Center,
      key="blocked-header",
      [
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
                ink_text(chevron, 13.0, ink_secondary, weight=Medium),
                mono_text("BLOCKED", 9.5, Secondary, weight=Medium),
                mono_text(
                  "\{st.blocked.length()}",
                  9.5,
                  Orange,
                  weight=Semibold,
                ),
                @UiNative.spacer(grow=true),
              ],
            ),
          ],
        ),
      ],
    ),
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
            tooltip="Forget",
          ),
        )
      }
      rows.push(
        @UiNative.hstack(
          height=blocked_row_height,
          spacing=8.0,
          align=Center,
          padding=@UiNative.Insets::make(left=10.0, right=6.0),
          class="bg-[#131518] rounded-[7px] border border-[#FFFFFF0A]",
          key="blocked-item-\{b.uid}",
          testid="blocked-row-\{i}",
          [
            status_dot(accent_amber, size=5.0),
            ink_text(
              truncate_label(b.name, 22),
              12.0,
              ink_tertiary,
              grow=true,
              flex_shrink=1.0,
            ),
            if offline {
              mono_text("OFFLINE", 8.5, Tertiary, weight=Medium)
            } else {
              mono_text("", 8.5, Tertiary)
            },
            @UiNative.hstack(spacing=4.0, align=Center, right_btns),
          ],
        ),
      )
    }
    nodes.push(@UiNative.vstack(height=4.0, key="blocked-list-top", []))
    nodes.push(
      @UiNative.vstack(spacing=blocked_row_gap, key="blocked-list", rows),
    )
    nodes.push(@UiNative.vstack(height=4.0, key="blocked-list-bot", []))
  }
  Some(@UiNative.vstack(spacing=0.0, key="blocked-section", nodes))
}

///|
fn footer_bar(world : @core.World) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  if world.undo is Some(u) {
    return @UiNative.hstack(
      height=footer_height,
      spacing=8.0,
      align=Center,
      padding=@UiNative.Insets::make(left=4.0),
      testid="popover-footer",
      [
        ink_text(
          truncate_label(u.label, 38),
          11.0,
          ink_secondary,
          grow=true,
          flex_shrink=1.0,
          testid="undo-label",
        ),
        mini_pill_button("Undo", Undo, "footer-undo", primary=true),
      ],
    )
  }

  let left : @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] = if !world.status_notice.is_empty() {
    ink_text(
      truncate_label(world.status_notice, 36),
      11.0,
      ink_tertiary,
      grow=true,
      flex_shrink=1.0,
      testid="footer-status",
    )
  } else {
    @UiNative.spacer(grow=true)
  }

  let pause_pill = mini_pill_button(
    if world.paused {
      "Resume"
    } else {
      "Pause"
    },
    TogglePaused,
    "footer-pause",
    primary=world.paused,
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
    padding=@UiNative.Insets::make(left=4.0),
    testid="popover-footer",
    [left, pause_pill, quit_btn],
  )
}

///|
pub fn popover_view(m : PopoverModel) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let w = m.world
  let ch = w.active_channel
  let st = w.active_state()

  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
  kids.push(
    @UiNative.vstack(spacing=0.0, key="vfd-section", [
      vfd_readout(w),
      @UiNative.vstack(height=readout_gap, []),
      channel_switcher(w),
      @UiNative.vstack(height=selector_gap, []),
    ]),
  )

  if status_banner(w) is Some(banner) {
    kids.push(
      @UiNative.vstack(spacing=0.0, key="banner-section", [
        banner,
        @UiNative.vstack(height=banner_gap, []),
      ]),
    )
  }

  // Priority rack header + recessed priority rack
  let rack_class = "bg-[#101215] rounded-[10px] border border-[#FFFFFF0A]"
  let count = st.ranked.length()
  let ladder_body = if count == 0 {
    @UiNative.hstack(
      height=empty_ladder_height,
      align=Center,
      justify=Center,
      class=rack_class,
      key="ladder-empty",
      testid="empty-ladder",
      [
        ink_text(
          if st.blocked.is_empty() {
            "No \{ch.label().to_lower()}s"
          } else {
            "All \{ch.label().to_lower()}s blocked"
          },
          12.0,
          ink_tertiary,
        ),
      ],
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
    @UiNative.vstack(
      spacing=0.0,
      padding=@UiNative.Insets::make(left=4.0, right=4.0),
      class=rack_class,
      key="ladder-list",
      testid="priority-ladder",
      ladder_nodes,
    )
  }
  kids.push(
    @UiNative.hstack(
      height=section_header_height,
      align=Center,
      padding=@UiNative.Insets::make(left=4.0, right=4.0),
      key="ladder-header",
      [mono_text("PRIORITY", 9.0, Tertiary, weight=Medium)],
    ),
  )
  kids.push(@UiNative.vstack(height=section_header_gap, key="ladder-gap", []))
  kids.push(ladder_body)

  if blocked_tray(w) is Some(tray) {
    kids.push(tray)
  }

  kids.push(
    @UiNative.vstack(spacing=0.0, key="footer-section", [
      @UiNative.vstack(height=8.0, []),
      hairline(),
      @UiNative.vstack(height=4.0, []),
      footer_bar(w),
    ]),
  )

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
