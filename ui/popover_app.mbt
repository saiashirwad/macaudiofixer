///|
/// Unified `UiNative` popover component wired with a single `emit(Out)` callback
/// and spring `LayoutAnimation` when device rows reorder or animate into place.

///|
pub fn popover_app(
  emit~ : (Out) -> Unit,
  animate~ : Bool = true,
) -> @Ui.UiComp[Unit, PopoverModel, PopoverMsg, @Ui.NoEnv] {
  // If `emit(out)` synchronously triggers `SyncWorld(w, ...)` while this `update`
  // frame is still on the stack, preserve that newer world instead of letting
  // the outer `ctx.set(next_m)` overwrite it with the pre-emit snapshot.
  let reentrant_sync : Ref[(@core.World, Int64, Int32)?] = { val: None, }
  @UiNative.component(
    "PopoverApp",
    init=fn(ctx) { ctx.set(PopoverModel::new(@core.World::default())) },
    update=fn(ctx, msg) {
      let (next_m, outs, animate_layout) = update_model(ctx.model(), msg)
      if msg is SyncWorld(w, now_ms~, tz_offset_min~) {
        reentrant_sync.val = Some((w, now_ms, tz_offset_min))
      }
      let finish = fn(
        model : PopoverModel,
        should_anim : Bool,
      ) -> @Ui.UpdateStep[PopoverModel, PopoverMsg, @Ui.NoEnv] {
        if animate && should_anim {
          ctx
          .set(model)
          .run_one(
            @UiNative.configure_next_layout_animation({
              duration_ms: 140.0,
              easing: CubicBezier(0.2, 0.9, 0.25, 1.0),
              animate_opacity: true,
            }),
          )
        } else {
          ctx.set(model)
        }
      }
      if outs.is_empty() {
        return finish(next_m, animate_layout)
      }
      reentrant_sync.val = None
      for out in outs {
        emit(out)
      }
      let final_m = match reentrant_sync.val {
        Some((w, now_ms, tz_offset_min)) => {
          reentrant_sync.val = None
          { ..next_m, world: w, now_ms, tz_offset_min, }
        }
        None => next_m
      }
      finish(final_m, animate_layout)
    },
    view=fn(_ctx, m) { popover_view(m) },
  )
}
