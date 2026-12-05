///|
/// Graphite visual tokens and pure text helpers for MacAudioFixer's popover.

///|
let ink_primary : String = "#F2F2F0"

///|
let ink_secondary : String = "#BEBEBA"

///|
let ink_tertiary : String = "#8E8E8A"

///|
let ink_muted : String = "#6E6E73"

///|
let accent_green : String = "#30D158"

///|
let accent_amber : String = "#FF9F0A"

///|
let accent_blue : String = "#0A84FF"

///|
let hairline_class : String = "bg-[#FFFFFF14]"

///|
fn truncate_label(s : String, max_chars : Int32) -> String {
  if s.length() <= max_chars {
    return s
  }
  let keep = (max_chars - 1).max(1)
  "\{s.clamped_view(start=0, end=keep).trim()}…"
}

///|
fn ink_text(
  text : String,
  size : Double,
  ink : String,
  weight~ : @UiNative.FontWeight = Regular,
  grow~ : Bool = false,
  flex_shrink? : Double,
  testid? : String,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  @UiNative.label(
    text,
    font_size=size,
    weight~,
    grow~,
    flex_shrink?,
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
  color : @UiNative.ColorToken,
  weight~ : @UiNative.FontWeight = Regular,
  testid? : String,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  keep_native_font(
    @UiNative.label(text, role=Mono, font_size=size, weight~, color~, testid?),
  )
}

///|
fn status_dot(
  hex : String,
  size~ : Double = 7.0,
  testid? : String,
) -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  let r = size / 2.0
  @UiNative.vstack(
    width=size,
    height=size,
    class="bg-[\{hex}] rounded-[\{r}px]",
    testid?,
    [],
  )
}

///|
fn hairline() -> @Ui.ViewNode[PopoverMsg, @Ui.NoEnv] {
  @UiNative.vstack(height=1.0, class=hairline_class, [])
}
