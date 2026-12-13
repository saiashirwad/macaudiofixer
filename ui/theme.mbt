///|
#derive(Eq, Debug)
pub(all) enum Theme {
  Light
  Dark
}

///|
priv struct Palette {
  surface : String
  primary : String
  secondary : String
  muted : String
  live : String
  live_bg : String
  held : String
  held_bg : String
  danger : String
  groove : String
  idle : String
  hover : String
  drag : String
  rule : String
}

///|
fn Theme::palette(self : Theme) -> Palette {
  match self {
    Light =>
      {
        surface: "#F9F9FA",
        primary: "#292824",
        secondary: "#54524D",
        muted: "#726F68",
        live: "#007AFF",
        live_bg: "#007AFF13",
        held: "#895400",
        held_bg: "#BD79001A",
        danger: "#B12823",
        groove: "#352F2426",
        idle: "#878279",
        hover: "#352F2410",
        drag: "#E6E1D8",
        rule: "#352F241F",
      }
    Dark =>
      {
        surface: "#242427",
        primary: "#F5F2EC",
        secondary: "#D1CDC5",
        muted: "#A6A199",
        live: "#429EFF",
        live_bg: "#429EFF16",
        held: "#FFBE60",
        held_bg: "#FFBE6019",
        danger: "#FF746A",
        groove: "#FFF7EA2B",
        idle: "#918C84",
        hover: "#FFF7EA10",
        drag: "#494641",
        rule: "#FFF7EA20",
      }
  }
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
