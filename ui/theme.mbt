///|
/// Visual tokens and pure `UiNative` styling helpers for the priority popover.

///|
/// Translucent dark slate overlay layered atop the native macOS
/// `NSVisualEffectView` HUD backdrop (also renders cleanly offscreen).
let card_bg : String = "#16181CC8"

///|
/// Elevated grouped section card fill and hairline border.
let section_card_bg : String = "#FFFFFF09"

///|
let section_card_border : String = "#FFFFFF0E"

///|
let divider_hairline : String = "#FFFFFF12"

///|
let ink_primary : String = "#F3F5F8"

///|
let ink_secondary : String = "#C6CDD6"

///|
let ink_tertiary : String = "#8A929D"

///|
let section_heading_ink : String = "#9FA7B3"

///|
let transparent_bg : String = "#00000000"

///|
let ink_muted : String = "#636B76"

///|
/// Live device slider fill and dot.
let phosphor : String = "#47E3F3"

///|
let phosphor_halo : String = "#47E3F326"

///|
let phosphor_row_bg : String = "#FFFFFF12"

///|
let phosphor_row_hover_bg : String = "#FFFFFF1A"

///|
/// Hollow fallback ring outline.
let phosphor_ring : String = "#47E3F3A8"

///|
/// Held device slider fill and dot, and "Back to auto" pill text.
let accent_amber : String = "#F5A623"

///|
let accent_amber_halo : String = "#F5A62328"

///|
let amber_row_bg : String = "#F5A6231A"

///|
let amber_row_hover_bg : String = "#F5A62324"

///|
/// Amber-tinted "Back to auto" pill fill and border.
let amber_pill_bg : String = "#F5A62322"

///|
let amber_pill_border : String = "#F5A62348"

///|
/// Active drop-to-block slot.
let accent_red : String = "#FF6B5E"

///|
let accent_red_bg : String = "#FF6B5E1A"

///|
let accent_red_border : String = "#FF6B5E70"

///|
/// Solid cool-grey slider tint for connected non-live devices.
let slider_idle : String = "#8E97A3"

///|
let row_hover_bg : String = "#FFFFFF0D"

///|
let row_drag_bg : String = "#23272FEB"

///|
let row_drag_border : String = "#FFFFFF34"

///|
let row_drag_block_bg : String = "#331F22EB"

///|
let row_drag_block_border : String = "#FF6B5E78"

///|
let drop_slot_idle_bg : String = "#FFFFFF07"

///|
let drop_border_idle : String = "#FFFFFF20"

///|
let pill_muted_bg : String = "#FFFFFF09"

///|
let blocked_pill_ink : String = "#6F7782"

///|
let footer_dot_auto : String = "#47E3F3B3"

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
/// Absolutely positioned single-line box inside a `ZStack` with exact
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
