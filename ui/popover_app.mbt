///|
/// Unified `UiNative` popover component wired with a single `emit(Out)` callback.

///|
pub fn popover_app(
  emit~ : (Out) -> Unit,
) -> @Ui.UiComp[Unit, PopoverModel, PopoverMsg, @Ui.NoEnv] {
  @UiNative.component(
    "PopoverApp",
    init=fn(ctx) { ctx.set(PopoverModel::new(@core.World::default())) },
    update=fn(ctx, msg) {
      let (next_m, outs) = update_model(ctx.model(), msg)
      for out in outs {
        emit(out)
      }
      ctx.set(next_m)
    },
    view=fn(_ctx, m) { popover_view(m) },
  )
}
