///|
/// Pure state transitions for MacAudioFixer.

///|
fn clone_entries(xs : Array[RankedEntry]) -> Array[RankedEntry] {
  let out : Array[RankedEntry] = []
  for x in xs {
    out.push(x)
  }
  out
}

///|
fn contains_uid(xs : Array[RankedEntry], uid : String) -> Bool {
  for x in xs {
    if x.uid == uid {
      return true
    }
  }
  false
}

///|
fn find_uid_index(xs : Array[RankedEntry], uid : String) -> Int32? {
  for i in 0..<xs.length() {
    if xs[i].uid == uid {
      return Some(i)
    }
  }
  None
}

///|
fn same_uid_set(a : Array[String], b : Array[String]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for u in a {
    let mut found = false
    for v in b {
      if v == u {
        found = true
        break
      }
    }
    if !found {
      return false
    }
  }
  true
}

///|
fn same_channel_snapshot(a : ChannelSnapshot, b : ChannelSnapshot) -> Bool {
  a.live_uid == b.live_uid &&
  a.hold_uid == b.hold_uid &&
  same_uid_set(a.connected_uids, b.connected_uids)
}

///|
fn device_name_for(st : ChannelState, uid : String) -> String {
  if st.connected_by_uid(uid) is Some(d) {
    return d.name
  }
  for r in st.ranked {
    if r.uid == uid {
      return r.name
    }
  }
  for b in st.blocked {
    if b.uid == uid {
      return b.name
    }
  }
  uid
}

///|
fn record_events(
  world : World,
  pending : Array[(Channel, RoutingEventKind, String, String)],
  now_ms : Int64,
  effects : Array[Effect],
) -> World {
  if pending.is_empty() {
    return world
  }
  let in_snap = ChannelSnapshot::from_state(world.input)
  let out_snap = ChannelSnapshot::from_state(world.output)
  let built : Array[RoutingEvent] = []
  for item in pending {
    let (channel, kind, device_uid, device_name) = item
    built.push({
      time_ms: now_ms,
      channel,
      kind,
      device_uid,
      device_name,
      input_snap: in_snap,
      output_snap: out_snap,
    })
  }
  effects.push(PersistHistory)
  { ..world, history: append_history(world.history, built, now_ms), }
}

///|
fn same_connected_uids(
  a : Array[ConnectedDevice],
  b : Array[ConnectedDevice],
) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for d in a {
    let mut found = false
    for o in b {
      if o.uid == d.uid {
        found = true
        break
      }
    }
    if !found {
      return false
    }
  }
  true
}

///|
/// Refresh names for known entries and append newly discovered devices.
/// On very first launch (no ranked or blocked entries yet), place macOS's
/// current default device at #1 so first launch preserves what is active now.
fn sync_entries(
  ch : Channel,
  st : ChannelState,
  connected : Array[ConnectedDevice],
  default_id : UInt32,
) -> (Array[RankedEntry], Array[RankedEntry], Bool) {
  let mut changed = false
  let next_ranked : Array[RankedEntry] = []
  for r in st.ranked {
    let mut name = r.name
    for d in connected {
      if d.uid == r.uid {
        if d.name != r.name {
          name = d.name
          changed = true
        }
        break
      }
    }
    next_ranked.push({ uid: r.uid, name, })
  }
  let next_blocked : Array[RankedEntry] = []
  for b in st.blocked {
    let mut name = b.name
    for d in connected {
      if d.uid == b.uid {
        if d.name != b.name {
          name = d.name
          changed = true
        }
        break
      }
    }
    next_blocked.push({ uid: b.uid, name, })
  }

  let unseen : Array[ConnectedDevice] = []
  for d in connected {
    if !contains_uid(next_ranked, d.uid) && !contains_uid(next_blocked, d.uid) {
      unseen.push(d)
    }
  }

  if !unseen.is_empty() {
    changed = true
    let fresh_launch = next_ranked.is_empty() && next_blocked.is_empty()
    if fresh_launch {
      // Current macOS default goes to #1 first.
      for d in unseen {
        if d.id == default_id {
          next_ranked.push({ uid: d.uid, name: d.name, })
        }
      }
      for d in unseen {
        if d.id != default_id {
          next_ranked.push({ uid: d.uid, name: d.name, })
        }
      }
    } else {
      // Subsequent new devices append to the bottom so existing #1 never loses priority.
      for d in unseen {
        next_ranked.push({ uid: d.uid, name: d.name, })
      }
    }
  }

  // Apply the transport policy after merging saved ranks, discovery and undo.
  // A headset may expose a different input UID on each pairing.
  if ch == Input {
    for d in connected {
      if d.transport == Bluetooth &&
        find_uid_index(next_ranked, d.uid) is Some(i) {
        let entry = next_ranked.remove(i)
        if !contains_uid(next_blocked, d.uid) {
          next_blocked.push(entry)
        }
        changed = true
      }
    }
  }
  (next_ranked, next_blocked, changed)
}

///|
/// Enforce the desired device for a channel immediately (used after user edits
/// inside the popover or after unpausing).
fn enforce_channel_now(
  world : World,
  ch : Channel,
  effects : Array[Effect],
) -> World {
  if world.paused {
    return world
  }
  let st = world.channel(ch)
  let target : ConnectedDevice? = match st.hold_uid {
    Some(h) =>
      match st.connected_by_uid(h) {
        Some(d) => Some(d)
        None => st.best_connected()
      }
    None => st.best_connected()
  }
  match target {
    Some(best) =>
      if st.current_default_id != best.id {
        effects.push(SetSystemDefault(channel=ch, device_id=best.id))
        world.with_channel(ch, { ..st, current_default_id: best.id, })
      } else {
        world
      }
    None => world
  }
}

///|
fn make_undo(
  label : String,
  ch : Channel,
  st : ChannelState,
  now_ms : Int64,
) -> UndoEntry {
  {
    label,
    channel: ch,
    prev_ranked: clone_entries(st.ranked),
    prev_blocked: clone_entries(st.blocked),
    prev_hold: st.hold_uid,
    expires_at_ms: now_ms + undo_ttl_ms,
  }
}

///|
fn move_entry(
  world : World,
  ch : Channel,
  uid : String,
  target_index : Int32,
  now_ms : Int64,
) -> (World, Array[Effect]) {
  let st = world.channel(ch)
  guard find_uid_index(st.ranked, uid) is Some(idx) else { return (world, []) }
  let prev_live = st.active_device().map(fn(d) { d.uid })
  let len = st.ranked.length()
  let clamped = target_index.max(0).min(len - 1)
  guard clamped != idx else {
    // Even if already at target_index == 0, promoting to #1 clears any active hold.
    if target_index == 0 && st.hold_uid is Some(h) {
      let effects : Array[Effect] = [PersistConfig]
      let next_st = { ..st, hold_uid: None, }
      let w = enforce_channel_now(
        { ..world.with_channel(ch, next_st), status_notice: "", },
        ch,
        effects,
      )
      let pending : Array[(Channel, RoutingEventKind, String, String)] = [
        (ch, HoldEnded, h, device_name_for(st, h)),
      ]
      return (record_events(w, pending, now_ms, effects), effects)
    }
    return (world, [])
  }

  let next_ranked = clone_entries(st.ranked)
  let item = next_ranked.remove(idx)
  next_ranked.insert(clamped, item)

  // If the user explicitly reorders a channel, clear any Temporary Hold so the
  // new priority takes effect immediately and predictably.
  let next_hold : String? = None
  let undo = Some(make_undo("Moved \{item.name}", ch, st, now_ms))
  let next_st = { ..st, ranked: next_ranked, hold_uid: next_hold, }
  let effects : Array[Effect] = [PersistConfig]
  let w = enforce_channel_now(
    { ..world.with_channel(ch, next_st), status_notice: "", undo, },
    ch,
    effects,
  )
  let pending : Array[(Channel, RoutingEventKind, String, String)] = []
  if st.hold_uid is Some(h) {
    pending.push((ch, HoldEnded, h, device_name_for(st, h)))
  }
  let final_st = w.channel(ch)
  if final_st.active_device() is Some(nl) && Some(nl.uid) != prev_live {
    pending.push((ch, Switched, nl.uid, nl.name))
  }
  (record_events(w, pending, now_ms, effects), effects)
}

///|
/// Replace the volume of connected device `uid` in `ch`; `None` when the device
/// is not connected.
fn with_device_volume(
  world : World,
  ch : Channel,
  uid : String,
  volume : Double?,
) -> World? {
  let st = world.channel(ch)
  guard st.connected_by_uid(uid) is Some(_) else { return None }
  let connected = st.connected.map(fn(d) {
    if d.uid == uid {
      { ..d, volume, }
    } else {
      d
    }
  })
  Some(world.with_channel(ch, { ..st, connected, }))
}

///|
pub fn step(world : World, event : Event) -> (World, Array[Effect]) {
  match event {
    HardwareSnapshot(
      channel~,
      devices~,
      default_id~,
      now_ms~,
      is_device_list_change~,
    ) => {
      let st = world.channel(channel)
      let prev_default_id = st.current_default_id
      let prev_live = if st.initialized {
        st.active_device().map(fn(d) { d.uid })
      } else {
        None
      }
      let prev_hold = st.hold_uid
      let topology_changed = is_device_list_change ||
        !same_connected_uids(st.connected, devices)
      let last_hw = if topology_changed {
        now_ms
      } else {
        st.last_hardware_change_ms
      }
      let (next_ranked, next_blocked, list_changed) = sync_entries(
        channel, st, devices, default_id,
      )
      let mut next_hold = st.hold_uid
      let mut notice = world.status_notice
      let effects : Array[Effect] = []
      let pending : Array[(Channel, RoutingEventKind, String, String)] = []
      if list_changed {
        effects.push(PersistConfig)
      }

      // Build provisional state with fresh hardware view.
      let mut next_st : ChannelState = {
        ranked: next_ranked,
        blocked: next_blocked,
        connected: devices,
        current_default_id: default_id,
        hold_uid: next_hold,
        last_hardware_change_ms: last_hw,
        initialized: true,
      }

      if st.initialized {
        for d in devices {
          if st.connected_by_uid(d.uid) is None {
            pending.push((channel, Connected, d.uid, d.name))
          }
        }
        for d in st.connected {
          if next_st.connected_by_uid(d.uid) is None {
            pending.push((channel, Disconnected, d.uid, d.name))
          }
        }
      }

      // Auto-clear Temporary Hold if the held device disconnected.
      let mut hold_event_emitted = false
      if next_hold is Some(h) &&
        (next_st.connected_by_uid(h) is None || !contains_uid(next_ranked, h)) {
        next_hold = None
        next_st = { ..next_st, hold_uid: None, }
        notice = "Held \{channel.short_label().to_lower()} disconnected"
        pending.push((channel, HoldEnded, h, device_name_for(st, h)))
        hold_event_emitted = true
      }

      fn finish_hw(
        final_st : ChannelState,
        final_notice : String,
      ) -> (World, Array[Effect]) {
        let new_live = final_st.active_device()
        if st.initialized {
          if !hold_event_emitted &&
            new_live is Some(nl) &&
            Some(nl.uid) != prev_live {
            pending.push((channel, Switched, nl.uid, nl.name))
          }
        } else {
          let cur_snap = ChannelSnapshot::from_state(final_st)
          let matches_last = if world.history.is_empty() {
            false
          } else {
            same_channel_snapshot(
              world.history[world.history.length() - 1].channel_snap(channel),
              cur_snap,
            )
          }
          if !matches_last && new_live is Some(nl) {
            pending.push((channel, Switched, nl.uid, nl.name))
          }
        }
        let next_w = {
          ..world.with_channel(channel, final_st),
          status_notice: final_notice,
        }
        (record_events(next_w, pending, now_ms, effects), effects)
      }

      if world.paused {
        return finish_hw(next_st, notice)
      }

      let best_opt = next_st.best_connected()
      let current_dev_opt = next_st.connected_by_id(default_id)
      let within_settle = !st.initialized ||
        topology_changed ||
        now_ms - last_hw <= hijack_settle_ms

      match best_opt {
        None =>
          // Every connected device is blocked (or zero devices connected):
          // leave macOS's current device alone.
          finish_hw(next_st, notice)
        Some(best) => {
          // If macOS switched to a blocked device, ALWAYS snap back immediately.
          let current_is_blocked = match current_dev_opt {
            Some(cur) => next_st.is_uid_blocked(cur.uid)
            None => false
          }

          // Only explicit in-app holds override input priorities. A late default
          // notification is indistinguishable from a headset takeover.
          if channel == Input || current_is_blocked || within_settle {
            let target = match next_st.hold_uid {
              Some(h) => next_st.connected_by_uid(h).unwrap_or(best)
              None => best
            }
            if default_id != target.id {
              effects.push(SetSystemDefault(channel~, device_id=target.id))
              next_st = { ..next_st, current_default_id: target.id, }
              if current_dev_opt is Some(cur) && cur.uid != target.uid {
                notice = "Kept #1 over \{cur.name}"
                pending.push((channel, TakeoverBlocked, cur.uid, cur.name))
              }
            }
            return finish_hw(next_st, notice)
          }

          // Outside the settle window, a quiet output change
          // (e.g. user picked another device in Control Center / Zoom), adopt it
          // as a Temporary Hold instead of fighting the user.
          if default_id != prev_default_id && current_dev_opt is Some(cur) {
            if cur.uid == best.uid {
              if next_st.hold_uid is Some(h) {
                next_st = { ..next_st, hold_uid: None, }
                notice = ""
                pending.push((channel, HoldEnded, h, device_name_for(st, h)))
                hold_event_emitted = true
              }
            } else {
              if prev_hold is Some(h) && h != cur.uid {
                pending.push((channel, HoldEnded, h, device_name_for(st, h)))
              }
              next_st = { ..next_st, hold_uid: Some(cur.uid), }
              notice = "Switched outside app"
              if prev_hold != Some(cur.uid) {
                pending.push((channel, HoldStarted, cur.uid, cur.name))
                hold_event_emitted = true
              }
            }
          }
          finish_hw(next_st, notice)
        }
      }
    }
    MoveToTop(channel~, uid~, now_ms~) =>
      move_entry(world, channel, uid, 0, now_ms)
    MoveUp(channel~, uid~, now_ms~) => {
      let st = world.channel(channel)
      match find_uid_index(st.ranked, uid) {
        Some(idx) if idx > 0 => move_entry(world, channel, uid, idx - 1, now_ms)
        _ => (world, [])
      }
    }
    MoveDown(channel~, uid~, now_ms~) => {
      let st = world.channel(channel)
      match find_uid_index(st.ranked, uid) {
        Some(idx) if idx + 1 < st.ranked.length() =>
          move_entry(world, channel, uid, idx + 1, now_ms)
        _ => (world, [])
      }
    }
    MoveToIndex(channel~, uid~, index~, now_ms~) =>
      move_entry(world, channel, uid, index, now_ms)
    BlockDevice(channel~, uid~, now_ms~) => {
      let st = world.channel(channel)
      guard find_uid_index(st.ranked, uid) is Some(idx) else {
        return (world, [])
      }
      let prev_live = st.active_device().map(fn(d) { d.uid })
      let next_ranked = clone_entries(st.ranked)
      let item = next_ranked.remove(idx)
      let next_blocked = clone_entries(st.blocked)
      if !contains_uid(next_blocked, item.uid) {
        next_blocked.push(item)
      }
      let cleared_hold = st.hold_uid == Some(uid)
      let next_hold = match st.hold_uid {
        Some(h) if h == uid => None
        other => other
      }
      let undo = Some(make_undo("Blocked \{item.name}", channel, st, now_ms))
      let next_st = {
        ..st,
        ranked: next_ranked,
        blocked: next_blocked,
        hold_uid: next_hold,
      }
      let effects : Array[Effect] = [PersistConfig]
      let w = enforce_channel_now(
        { ..world.with_channel(channel, next_st), status_notice: "", undo, },
        channel,
        effects,
      )
      let pending : Array[(Channel, RoutingEventKind, String, String)] = []
      if cleared_hold {
        pending.push((channel, HoldEnded, uid, item.name))
      }
      let final_st = w.channel(channel)
      if final_st.active_device() is Some(nl) && Some(nl.uid) != prev_live {
        pending.push((channel, Switched, nl.uid, nl.name))
      }
      (record_events(w, pending, now_ms, effects), effects)
    }
    UnblockDevice(channel~, uid~, now_ms~) => {
      let st = world.channel(channel)
      guard !st.is_locked(channel, uid) &&
        find_uid_index(st.blocked, uid) is Some(idx) else {
        return (world, [])
      }
      let prev_live = st.active_device().map(fn(d) { d.uid })
      let next_blocked = clone_entries(st.blocked)
      let item = next_blocked.remove(idx)
      let next_ranked = clone_entries(st.ranked)
      if !contains_uid(next_ranked, item.uid) {
        next_ranked.push(item)
      }
      let undo = Some(make_undo("Unblocked \{item.name}", channel, st, now_ms))
      let next_st = { ..st, ranked: next_ranked, blocked: next_blocked, }
      let effects : Array[Effect] = [PersistConfig]
      let w = enforce_channel_now(
        {
          ..world.with_channel(channel, next_st),
          blocked_expanded: !next_blocked.is_empty() && world.blocked_expanded,
          status_notice: "",
          undo,
        },
        channel,
        effects,
      )
      let pending : Array[(Channel, RoutingEventKind, String, String)] = []
      let final_st = w.channel(channel)
      if final_st.active_device() is Some(nl) && Some(nl.uid) != prev_live {
        pending.push((channel, Switched, nl.uid, nl.name))
      }
      (record_events(w, pending, now_ms, effects), effects)
    }
    UnblockToIndex(channel~, uid~, index~, now_ms~) => {
      let st = world.channel(channel)
      guard !st.is_locked(channel, uid) &&
        find_uid_index(st.blocked, uid) is Some(idx) else {
        return (world, [])
      }
      let prev_live = st.active_device().map(fn(d) { d.uid })
      let next_blocked = clone_entries(st.blocked)
      let item = next_blocked.remove(idx)
      let next_ranked = clone_entries(st.ranked)
      if !contains_uid(next_ranked, item.uid) {
        let clamped = index.max(0).min(next_ranked.length())
        next_ranked.insert(clamped, item)
      }
      let undo = Some(make_undo("Unblocked \{item.name}", channel, st, now_ms))
      let next_st = {
        ..st,
        ranked: next_ranked,
        blocked: next_blocked,
        hold_uid: None,
      }
      let effects : Array[Effect] = [PersistConfig]
      let w = enforce_channel_now(
        {
          ..world.with_channel(channel, next_st),
          blocked_expanded: !next_blocked.is_empty() && world.blocked_expanded,
          status_notice: "",
          undo,
        },
        channel,
        effects,
      )
      let pending : Array[(Channel, RoutingEventKind, String, String)] = []
      if st.hold_uid is Some(h) {
        pending.push((channel, HoldEnded, h, device_name_for(st, h)))
      }
      let final_st = w.channel(channel)
      if final_st.active_device() is Some(nl) && Some(nl.uid) != prev_live {
        pending.push((channel, Switched, nl.uid, nl.name))
      }
      (record_events(w, pending, now_ms, effects), effects)
    }
    ForgetDevice(channel~, uid~, now_ms~) => {
      let st = world.channel(channel)
      // Only offline devices can be forgotten; connected hardware would reappear immediately.
      guard st.connected_by_uid(uid) is None else { return (world, []) }
      let next_ranked = clone_entries(st.ranked)
      let next_blocked = clone_entries(st.blocked)
      let removed_name : String? = match find_uid_index(next_ranked, uid) {
        Some(idx) => Some(next_ranked.remove(idx).name)
        None =>
          match find_uid_index(next_blocked, uid) {
            Some(idx) => Some(next_blocked.remove(idx).name)
            None => None
          }
      }
      guard removed_name is Some(name) else { return (world, []) }
      let undo = Some(make_undo("Forgot \{name}", channel, st, now_ms))
      let next_st = { ..st, ranked: next_ranked, blocked: next_blocked, }
      let w = {
        ..world.with_channel(channel, next_st),
        blocked_expanded: !next_blocked.is_empty() && world.blocked_expanded,
        status_notice: "",
        undo,
      }
      (w, [PersistConfig])
    }
    HoldDevice(channel~, uid~, now_ms~) => {
      let st = world.channel(channel)
      guard st.connected_by_uid(uid) is Some(dev) else { return (world, []) }
      guard !st.is_uid_blocked(uid) && !st.is_locked(channel, uid) else {
        return (world, [])
      }
      let prev_live = st.active_device().map(fn(d) { d.uid })
      let best = st.best_connected()
      let is_best = match best {
        Some(b) => b.uid == uid
        None => false
      }
      let next_hold : String? = if is_best { None } else { Some(uid) }
      let effects : Array[Effect] = []
      let mut next_st = { ..st, hold_uid: next_hold, }
      if st.current_default_id != dev.id {
        effects.push(SetSystemDefault(channel~, device_id=dev.id))
        next_st = { ..next_st, current_default_id: dev.id, }
      }
      let pending : Array[(Channel, RoutingEventKind, String, String)] = []
      if st.hold_uid is Some(prev_h) && next_hold != Some(prev_h) {
        pending.push((channel, HoldEnded, prev_h, device_name_for(st, prev_h)))
      }
      if next_hold is Some(h) && st.hold_uid != Some(h) {
        pending.push((channel, HoldStarted, h, dev.name))
      } else if pending.is_empty() && Some(dev.uid) != prev_live {
        pending.push((channel, Switched, dev.uid, dev.name))
      }
      let next_w = {
        ..world.with_channel(channel, next_st),
        status_notice: "",
      }
      (record_events(next_w, pending, now_ms, effects), effects)
    }
    ClearHold(channel~, now_ms~) => {
      let st = world.channel(channel)
      guard st.hold_uid is Some(h) else { return (world, []) }
      let next_st = { ..st, hold_uid: None, }
      let effects : Array[Effect] = []
      let w = enforce_channel_now(
        { ..world.with_channel(channel, next_st), status_notice: "", },
        channel,
        effects,
      )
      let pending : Array[(Channel, RoutingEventKind, String, String)] = [
        (channel, HoldEnded, h, device_name_for(st, h)),
      ]
      (record_events(w, pending, now_ms, effects), effects)
    }
    SelectChannel(ch) =>
      if ch == world.active_channel {
        (world, [])
      } else {
        ({ ..world, active_channel: ch, blocked_expanded: false, }, [])
      }
    ToggleBlockedTray =>
      ({ ..world, blocked_expanded: !world.blocked_expanded, }, [])
    TogglePaused(now_ms~) => {
      let next_paused = !world.paused
      let prev_in = world.input.active_device().map(fn(d) { d.uid })
      let prev_out = world.output.active_device().map(fn(d) { d.uid })
      let effects : Array[Effect] = [PersistConfig]
      let mut w : World = { ..world, paused: next_paused, status_notice: "", }
      let pending : Array[(Channel, RoutingEventKind, String, String)] = []
      if !next_paused {
        w = enforce_channel_now(w, Input, effects)
        w = enforce_channel_now(w, Output, effects)
        if w.input.active_device() is Some(nl) && Some(nl.uid) != prev_in {
          pending.push((Input, Switched, nl.uid, nl.name))
        }
        if w.output.active_device() is Some(nl) && Some(nl.uid) != prev_out {
          pending.push((Output, Switched, nl.uid, nl.name))
        }
      }
      (record_events(w, pending, now_ms, effects), effects)
    }
    SetLaunchAtLogin(on) =>
      if on == world.launch_at_login {
        (world, [])
      } else {
        ({ ..world, launch_at_login: on, }, [ApplyLaunchAtLogin(on)])
      }
    SyncLaunchAtLogin(on) => ({ ..world, launch_at_login: on, }, [])
    SetPopoverOpen(open) =>
      if open == world.popover_open {
        (world, [])
      } else {
        ({ ..world, popover_open: open, }, [])
      }
    Undo(now_ms~) => {
      guard world.undo is Some(u) else { return (world, []) }
      let st = world.channel(u.channel)
      let prev_live = st.active_device().map(fn(d) { d.uid })
      let prev_hold = st.hold_uid
      // Restore ranked & blocked; also ensure any currently connected device
      // isn't dropped if it wasn't in prev lists.
      let restored_st : ChannelState = {
        ..st,
        ranked: clone_entries(u.prev_ranked),
        blocked: clone_entries(u.prev_blocked),
        hold_uid: u.prev_hold,
      }
      let (synced_ranked, synced_blocked, _) = sync_entries(
        u.channel,
        restored_st,
        st.connected,
        st.current_default_id,
      )
      let final_st = {
        ..restored_st,
        ranked: synced_ranked,
        blocked: synced_blocked,
        hold_uid: match u.prev_hold {
          Some(h) if contains_uid(synced_ranked, h) &&
            st.connected_by_uid(h) is Some(_) => Some(h)
          _ => None
        },
      }
      let effects : Array[Effect] = [PersistConfig]
      let w = enforce_channel_now(
        {
          ..world.with_channel(u.channel, final_st),
          undo: None,
          status_notice: "",
        },
        u.channel,
        effects,
      )
      let pending : Array[(Channel, RoutingEventKind, String, String)] = []
      let post_st = w.channel(u.channel)
      if prev_hold is Some(h) && post_st.hold_uid != Some(h) {
        pending.push((u.channel, HoldEnded, h, device_name_for(st, h)))
      }
      if post_st.hold_uid is Some(h) && prev_hold != Some(h) {
        pending.push((u.channel, HoldStarted, h, device_name_for(post_st, h)))
      } else if pending.is_empty() &&
        post_st.active_device() is Some(nl) &&
        Some(nl.uid) != prev_live {
        pending.push((u.channel, Switched, nl.uid, nl.name))
      }
      (record_events(w, pending, now_ms, effects), effects)
    }
    Tick(now_ms~) =>
      match world.undo {
        Some(u) if now_ms >= u.expires_at_ms => ({ ..world, undo: None, }, [])
        _ => (world, [])
      }
    VolumeObserved(channel~, uid~, volume~) => {
      let v = volume.map(fn(x) { x.max(0.0).min(1.0) })
      match world.channel(channel).connected_by_uid(uid) {
        Some(d) if d.volume != v =>
          (with_device_volume(world, channel, uid, v).unwrap_or(world), [])
        _ => (world, [])
      }
    }
    UserSetVolume(channel~, uid~, volume~) => {
      let st = world.channel(channel)
      // Only connected, non-blocked devices with a settable volume have a slider.
      guard st.connected_by_uid(uid) is Some(d) &&
        d.volume is Some(cur) &&
        !st.is_uid_blocked(uid) else {
        return (world, [])
      }
      let v = volume.max(0.0).min(1.0)
      guard v != cur else { return (world, []) }
      (
        with_device_volume(world, channel, uid, Some(v)).unwrap_or(world),
        [SetDeviceVolume(channel~, device_id=d.id, volume=v)],
      )
    }
  }
}
