///|
/// Unified `UiNative` popover component wired with a single `emit(Out)` callback.

///|
pub fn popover_app(
  emit~ : (Out) -> Unit,
) -> @Ui.UiComp[Unit, PopoverModel, PopoverMsg, @Ui.NoEnv] {
  // If `emit(out)` synchronously triggers `SyncWorld(w)` while this `update`
  // frame is still on the stack, preserve that newer world instead of letting
  // the outer `ctx.set(next_m)` overwrite it with the pre-emit snapshot.
  let reentrant_world : Ref[@core.World?] = { val: None, }
  @UiNative.component(
    "PopoverApp",
    init=fn(ctx) { ctx.set(PopoverModel::new(@core.World::default())) },
    update=fn(ctx, msg) {
      let (next_m, outs) = update_model(ctx.model(), msg)
      if msg is SyncWorld(w) {
        reentrant_world.val = Some(w)
      }
      if outs.is_empty() {
        return ctx.set(next_m)
      }
      reentrant_world.val = None
      for out in outs {
        emit(out)
      }
      let final_m = match reentrant_world.val {
        Some(w) => {
          reentrant_world.val = None
          let max_idx = (w.active_state().ranked.length() - 1).max(0)
          {
            ..next_m,
            world: w,
            selected_index: next_m.selected_index.max(0).min(max_idx),
          }
        }
        None => next_m
      }
      ctx.set(final_m)
    },
    view=fn(_ctx, m) { popover_view(m) },
  )
}
