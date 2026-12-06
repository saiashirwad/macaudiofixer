///|
/// Visual tokens and pure `UiNative` styling helpers matching the approved
/// event-timeline popover design (`events.html`).

///|
let card_bg : String = "#1C1E21"

///|
let ink_primary : String = "#ECEFF2"

///|
let ink_secondary : String = "#B9C0C7"

///|
let ink_tertiary : String = "#858D95"

///|
let ink_muted : String = "#5C636B"

///|
/// Live device bar and NOW dot.
let phosphor : String = "#5CE8F5"

///|
/// Hollow fallback ring outline.
let phosphor_ring : String = "#5CE8F5AA"

///|
/// Held device bar, NOW dot, and "Back to auto" pill text.
let accent_amber : String = "#F5A623"

///|
/// Amber-tinted "Back to auto" pill fill (no outline).
let amber_pill_bg : String = "#F5A62324"

///|
/// Takeover attempt triangle, ×N count, and active drop-to-block slot.
let accent_red : String = "#FF6B5E"

///|
let accent_red_soft : String = "#FF6B5EAA"

///|
/// Connected (non-live) hairline (~18% white).
let track_connected : String = "#FFFFFF2E"

///|
/// Blocked row connected hairline (~10% white).
let track_blocked : String = "#FFFFFF1A"

///|
let row_hover_bg : String = "#FFFFFF0A"

///|
let row_drag_bg : String = "#FFFFFF12"

///|
let drop_border_idle : String = "#FFFFFF22"

///|
fn truncate_label(s : String, max_chars : Int32) -> String {
  if s.length() <= max_chars {
    return s
  }
  let keep = (max_chars - 1).max(1)
  "\{s.clamped_view(start=0, end=keep).trim()}…"
}

///|
fn px_str(v : Double) -> String {
  let r = (v * 10.0 + (if v >= 0.0 { 0.5 } else { -0.5 })).to_int()
  let whole = r / 10
  let frac = (r - whole * 10).abs()
  if frac == 0 {
    "\{whole}px"
  } else {
    "\{whole}.\{frac}px"
  }
}

///|
fn abs_pos(left : Double, top : Double) -> String {
  "absolute left-[\{px_str(left)}] top-[\{px_str(top)}]"
}

///|
fn ink_text(
  text : String,
  size : Double,
  ink : String,
  weight~ : @UiNative.FontWeight = Regular,
  align~ : @UiNative.Align = Start,
  wrap? : @UiNative.WrapMode,
  max_width? : Double,
  testid? : String,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  @UiNative.label(
    text,
    font_size=size,
    weight~,
    align~,
    wrap?,
    max_width?,
    class="text-[\{ink}]",
    testid?,
  )
}

///|
fn keep_native_font(
  node : @Ui.ViewNode[PopoverMsg, @Ui.NoEnv],
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  match node.to_vnode() {
    Element(tag~, key~, attrs~, dyn_attrs~, props~, children~, ..) => {
      let mut b : @Ui.ViewBuilder[PopoverMsg, @Ui.NoEnv] = @Ui.ViewBuilder::make(
        tag,
      )
      if key is Some(k) {
        b = b.key(k)
      }
      for pair in attrs {
        b = b.attr(pair.0, pair.1)
      }
      for pair in dyn_attrs {
        b = b.dyn_attr(pair.0, pair.1)
      }
      for pair in props {
        match pair.1 {
          Str(s) => b = b.prop_str(pair.0, s)
          Bool(flag) => b = b.prop_bool(pair.0, flag)
          Num(n) => b = b.prop_num(pair.0, n)
        }
      }
      b = b.prop_str("chrome", "system:glass")
      b.children(children.map(fn(c) { @Ui.ViewNode::from_vnode(c) }))
    }
    _ => node
  }
}

///|
fn mono_text(
  text : String,
  size : Double,
  ink : String,
  weight~ : @UiNative.FontWeight = Medium,
  testid? : String,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  // Explicit hex ink: semantic color tokens resolve differently across
  // ui-native versions, which turned the axis labels white in 0.8.2.
  keep_native_font(
    @UiNative.label(
      text,
      role=Mono,
      font_size=size,
      weight~,
      class="text-[\{ink}]",
      testid?,
    ),
  )
}

///|
/// Absolutely positioned single-line text box inside a `ZStack` with exact
/// horizontal justification (`Start` / `Center` / `End`) and vertical centering.
fn placed_box(
  left : Double,
  top : Double,
  width : Double,
  height : Double,
  justify~ : @UiNative.Justify = Start,
  extra_class~ : String = "",
  key? : String,
  testid? : String,
  children : Array[@Ui.ViewNode[PopoverMsg, @Ui.NoEnv]],
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let cls = if extra_class.is_empty() {
    abs_pos(left, top)
  } else {
    "\{abs_pos(left, top)} \{extra_class}"
  }
  @UiNative.hstack(
    width~,
    height~,
    align=Center,
    justify~,
    class=cls,
    key?,
    testid?,
    children,
  )
}
