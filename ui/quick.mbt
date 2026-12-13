///|
#derive(Eq, Debug)
pub(all) enum Page {
  Quick(@core.Channel?)
  Priorities
}

///|
#derive(Eq, Debug)
pub(all) enum QuickItem {
  Heading(@core.Channel, @core.ConnectedDevice?)
  Choice(@core.Channel, @core.ConnectedDevice)
  Automatic(@core.Channel)
  NoAlternatives
  Level(@core.Channel, @core.ConnectedDevice)
  Edit
}

///|
#derive(Eq, Debug)
pub(all) struct QuickRow {
  item : QuickItem
  top : Double
  height : Double
}

///|
pub let quick_left : Double = 56.0

///|
pub let quick_right : Double = popover_width - 64.0

///|
pub fn quick_volume(x : Double) -> Double {
  ((x - quick_left) / (quick_right - quick_left)).max(0.0).min(1.0)
}

///|
/// Drawing and hit testing share these rows. Only eligible, online alternatives
/// appear under the disclosure. The slider always belongs to the heading.
pub fn quick_rows(
  w : @core.World,
  expanded : @core.Channel?,
) -> Array[QuickRow] {
  let rows : Array[QuickRow] = []
  let y = Ref(6.0)
  let add = fn(item : QuickItem, height : Double) {
    rows.push({ item, top: y.val, height, })
    y.val += height
  }
  for ch in @core.Channel::all() {
    let st = w.channel(ch)
    let current = st.connected_by_id(st.current_default_id)
    add(Heading(ch, current), 48.0)
    if expanded == Some(ch) {
      let start = rows.length()
      if st.hold_uid is Some(_) {
        add(Automatic(ch), 26.0)
      }
      for entry in st.ranked {
        if st.connected_by_uid(entry.uid) is Some(d) &&
          d.id != st.current_default_id &&
          !st.is_locked(ch, d.uid) {
          add(Choice(ch, d), 26.0)
        }
      }
      if rows.length() == start {
        add(NoAlternatives, 26.0)
      }
    }
    if current is Some(d) {
      add(Level(ch, d), 28.0)
    }
    y.val += 6.0
  }
  add(Edit, 39.0)
  rows
}

///|
pub fn page_height(world : @core.World, page : Page) -> Double {
  match page {
    Priorities => popover_height(world)
    Quick(expanded) => {
      let rows = quick_rows(world, expanded)
      let last = rows[rows.length() - 1]
      last.top + last.height
    }
  }
}

///|
fn quick_view(
  m : PopoverModel,
  expanded : @core.Channel?,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let ink = m.theme.palette()
  let kids : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]] = []
  let right = popover_width - 16.0
  let rows = quick_rows(m.world, expanded)
  for row in rows {
    let y = row.top
    let cy = y + row.height * 0.5
    match row.item {
      Heading(ch, current) => {
        let st = m.world.channel(ch)
        let held = st.hold_uid is Some(_)
        let label = if held { "\{ch.label()} · Temporary" } else { ch.label() }
        let name = match current {
          Some(d) => d.name
          None => "No device connected"
        }
        let symbol = match current {
          Some(d) if ch == Output => device_symbol(ch, name, Some(d))
          _ => if ch == Input { "mic.fill" } else { "speaker.wave.2.fill" }
        }
        if ch == Output {
          kids.push(
            @UiNative.vstack(
              width=right - 16.0,
              height=1.0,
              class="\{abs_pos(16.0,y)} bg-[\{ink.rule}]",
              [],
            ),
          )
        }
        kids.push(
          placed_box(
            14.0,
            cy - 15.0,
            30.0,
            30.0,
            justify=Center,
            extra_class="rounded-[15px] bg-[\{if held { ink.held_bg } else { ink.live_bg }}]",
            [
              @UiNative.icon(
                symbol,
                size=19.0,
                color=if held { Orange } else { Blue },
              ),
            ],
          ),
        )
        kids.push(
          placed_box(quick_left, y + 5.0, 240.0, 16.0, [
            ink_text(label, 11.0, ink.muted),
          ]),
        )
        kids.push(
          placed_box(quick_left, y + 21.0, right - quick_left - 24.0, 20.0, [
            ink_text(
              name,
              13.5,
              ink.primary,
              weight=Semibold,
              wrap=NoWrap,
              max_width=right - quick_left - 24.0,
              testid="current-\{ch.key()}",
            ),
          ]),
        )
        kids.push(
          placed_box(right - 16.0, cy - 9.0, 16.0, 18.0, justify=Center, [
            @UiNative.icon(
              if expanded == Some(ch) {
                "chevron.down"
              } else {
                "chevron.right"
              },
              size=12.0,
              color=Secondary,
            ),
          ]),
        )
      }
      Choice(ch, d) =>
        kids.push(
          placed_box(quick_left, y, right - quick_left, row.height, [
            ink_text(
              d.name,
              13.0,
              ink.secondary,
              wrap=NoWrap,
              max_width=right - quick_left,
              testid="choice-\{ch.key()}-\{d.uid}",
            ),
          ]),
        )
      NoAlternatives =>
        kids.push(
          placed_box(quick_left, y, right - quick_left, row.height, [
            ink_text("No other devices available", 12.0, ink.muted),
          ]),
        )
      Automatic(_) =>
        kids.push(
          placed_box(quick_left, y, 200.0, row.height, [
            ink_text("Back to auto", 12.5, ink.held, weight=Medium),
          ]),
        )
      Level(ch, d) =>
        if slider_volume(m.world, ch, d.uid) is Some(v) {
          let width = quick_right - quick_left
          let x = quick_left + width * v
          kids.push(
            @UiNative.vstack(
              width~,
              height=5.0,
              class="\{abs_pos(quick_left,cy-2.5)} bg-[\{ink.groove}] rounded-[2.5px]",
              [],
            ),
          )
          if v > 0.0 {
            kids.push(
              @UiNative.vstack(
                width=width * v,
                height=5.0,
                class="\{abs_pos(quick_left,cy-2.5)} bg-[\{ink.live}] rounded-[2.5px]",
                [],
              ),
            )
          }
          kids.push(
            @UiNative.vstack(
              width=20.0,
              height=16.0,
              class="\{abs_pos(x-10.0,cy-8.0)} bg-[#FFFFFF] border-[1px] border-[#00000022] rounded-[8px]",
              testid="quick-knob-\{ch.key()}",
              [],
            ),
          )
          kids.push(
            placed_box(quick_right + 10.0, y, 38.0, row.height, justify=End, [
              ink_text(percentage(v), 11.5, ink.secondary),
            ]),
          )
        } else {
          let reason = if m.world.channel(ch).is_uid_blocked(d.uid) {
            "Blocked device active · Check priorities"
          } else {
            "Fixed volume"
          }
          kids.push(
            placed_box(quick_left, y, right - quick_left, row.height, [
              ink_text(reason, 11.5, ink.muted),
            ]),
          )
        }
      Edit => {
        kids.push(
          @UiNative.vstack(
            width=right - 16.0,
            height=1.0,
            class="\{abs_pos(16.0,y)} bg-[\{ink.rule}]",
            [],
          ),
        )
        kids.push(
          placed_box(16.0, y, 300.0, row.height, [
            ink_text(
              if m.world.paused {
                "Device priorities · Paused"
              } else {
                "Device priorities"
              },
              12.5,
              ink.secondary,
              testid="edit-priorities",
            ),
          ]),
        )
        kids.push(
          placed_box(right - 16.0, cy - 9.0, 16.0, 18.0, justify=Center, [
            @UiNative.icon("chevron.right", size=12.0, color=Secondary),
          ]),
        )
      }
    }
  }
  @UiNative.zstack(
    width=popover_width,
    height=page_height(m.world, m.page),
    class="bg-[\{ink.surface}]",
    testid="quick-root",
    kids,
  )
}
