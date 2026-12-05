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
fn entry_name(xs : Array[RankedEntry], uid : String) -> String {
  for x in xs {
    if x.uid == uid {
      return x.name
    }
  }
  uid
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
  let len = st.ranked.length()
  let clamped = target_index.max(0).min(len - 1)
  guard clamped != idx else {
    // Even if already at target_index == 0, promoting to #1 clears any active hold.
    if target_index == 0 && st.hold_uid is Some(_) {
      let effects : Array[Effect] = [PersistConfig]
      let next_st = { ..st, hold_uid: None, }
      let w = enforce_channel_now(
        {
          ..world.with_channel(ch, next_st),
          status_notice: "Returned to #1 \{entry_name(st.ranked, uid)}",
        },
        ch,
        effects,
      )
      return (w, effects)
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
  let notice = if clamped == 0 {
    "Set \{item.name} as #1 \{ch.short_label()}"
  } else {
    "Moved \{item.name} to #\{clamped + 1}"
  }
  let next_st = { ..st, ranked: next_ranked, hold_uid: next_hold, }
  let effects : Array[Effect] = [PersistConfig]
  let w = enforce_channel_now(
    { ..world.with_channel(ch, next_st), status_notice: notice, undo, },
    ch,
    effects,
  )
  (w, effects)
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
      let topology_changed = is_device_list_change ||
        !same_connected_uids(st.connected, devices)
      let last_hw = if topology_changed {
        now_ms
      } else {
        st.last_hardware_change_ms
      }
      let (next_ranked, next_blocked, list_changed) = sync_entries(
        st, devices, default_id,
      )
      let mut next_hold = st.hold_uid
      let mut notice = world.status_notice
      let effects : Array[Effect] = []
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

      // Auto-clear Temporary Hold if the held device disconnected.
      if next_hold is Some(h) && next_st.connected_by_uid(h) is None {
        next_hold = None
        next_st = { ..next_st, hold_uid: None, }
        notice = "Held \{channel.short_label()} disconnected · back to Auto"
      }

      if world.paused {
        return (
          { ..world.with_channel(channel, next_st), status_notice: notice, },
          effects,
        )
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
          (
            { ..world.with_channel(channel, next_st), status_notice: notice, },
            effects,
          )
        Some(best) => {
          // If macOS switched to a blocked device, ALWAYS snap back immediately.
          let current_is_blocked = match current_dev_opt {
            Some(cur) => next_st.is_uid_blocked(cur.uid)
            None => false
          }

          if current_is_blocked {
            let hijacker = match current_dev_opt {
              Some(cur) => cur.name
              None => "blocked device"
            }
            let target = match next_st.hold_uid {
              Some(h) => next_st.connected_by_uid(h).unwrap_or(best)
              None => best
            }
            if default_id != target.id {
              effects.push(SetSystemDefault(channel~, device_id=target.id))
              next_st = { ..next_st, current_default_id: target.id, }
              notice = "Kept \{target.name} · blocked \{hijacker}"
            }
            return (
              { ..world.with_channel(channel, next_st), status_notice: notice, },
              effects,
            )
          }

          if within_settle {
            // Hardware change or Bluetooth settle window: strictly enforce priority
            // (or active Hold if still connected).
            let target = match next_st.hold_uid {
              Some(h) => next_st.connected_by_uid(h).unwrap_or(best)
              None => best
            }
            if default_id != target.id {
              effects.push(SetSystemDefault(channel~, device_id=target.id))
              next_st = { ..next_st, current_default_id: target.id, }
              if current_dev_opt is Some(cur) && cur.uid != target.uid {
                notice = "Kept \{target.name} over \{cur.name}"
              }
            }
            return (
              { ..world.with_channel(channel, next_st), status_notice: notice, },
              effects,
            )
          }

          // Outside hardware settle window: if macOS default changed quietly
          // (e.g. user picked another device in Control Center / Zoom), adopt it
          // as a Temporary Hold instead of fighting the user.
          if default_id != prev_default_id && current_dev_opt is Some(cur) {
            if cur.uid == best.uid {
              if next_st.hold_uid is Some(_) {
                next_st = { ..next_st, hold_uid: None, }
                notice = "Returned to #1 \{best.name}"
              }
            } else {
              next_st = { ..next_st, hold_uid: Some(cur.uid), }
              notice = "Holding \{cur.name} (switched externally)"
            }
          }
          (
            { ..world.with_channel(channel, next_st), status_notice: notice, },
            effects,
          )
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
      let next_ranked = clone_entries(st.ranked)
      let item = next_ranked.remove(idx)
      let next_blocked = clone_entries(st.blocked)
      if !contains_uid(next_blocked, item.uid) {
        next_blocked.push(item)
      }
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
        {
          ..world.with_channel(channel, next_st),
          status_notice: "Blocked \{item.name}",
          undo,
        },
        channel,
        effects,
      )
      (w, effects)
    }
    UnblockDevice(channel~, uid~, now_ms~) => {
      let st = world.channel(channel)
      guard find_uid_index(st.blocked, uid) is Some(idx) else {
        return (world, [])
      }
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
          status_notice: "Unblocked \{item.name}",
          undo,
        },
        channel,
        effects,
      )
      (w, effects)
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
        status_notice: "Forgot \{name}",
        undo,
      }
      (w, [PersistConfig])
    }
    HoldDevice(channel~, uid~) => {
      let st = world.channel(channel)
      guard st.connected_by_uid(uid) is Some(dev) else { return (world, []) }
      guard !st.is_uid_blocked(uid) else { return (world, []) }
      let best = st.best_connected()
      let is_best = match best {
        Some(b) => b.uid == uid
        None => false
      }
      let next_hold : String? = if is_best { None } else { Some(uid) }
      let notice = if is_best {
        "Using #1 \{dev.name}"
      } else {
        "Holding \{dev.name} until disconnect"
      }
      let effects : Array[Effect] = []
      let mut next_st = { ..st, hold_uid: next_hold, }
      if st.current_default_id != dev.id {
        effects.push(SetSystemDefault(channel~, device_id=dev.id))
        next_st = { ..next_st, current_default_id: dev.id, }
      }
      (
        { ..world.with_channel(channel, next_st), status_notice: notice, },
        effects,
      )
    }
    ClearHold(channel~) => {
      let st = world.channel(channel)
      guard st.hold_uid is Some(_) else { return (world, []) }
      let next_st = { ..st, hold_uid: None, }
      let effects : Array[Effect] = []
      let w = enforce_channel_now(
        {
          ..world.with_channel(channel, next_st),
          status_notice: "Returned \{channel.label()} to Auto",
        },
        channel,
        effects,
      )
      (w, effects)
    }
    SelectChannel(ch) =>
      if ch == world.active_channel {
        (world, [])
      } else {
        ({ ..world, active_channel: ch, blocked_expanded: false, }, [])
      }
    ToggleBlockedTray =>
      ({ ..world, blocked_expanded: !world.blocked_expanded, }, [])
    TogglePaused => {
      let next_paused = !world.paused
      let effects : Array[Effect] = [PersistConfig]
      let mut w : World = {
        ..world,
        paused: next_paused,
        status_notice: if next_paused {
          "Auto-priority paused"
        } else {
          "Auto-priority resumed"
        },
      }
      if !next_paused {
        w = enforce_channel_now(w, Input, effects)
        w = enforce_channel_now(w, Output, effects)
      }
      (w, effects)
    }
    SetLaunchAtLogin(on) =>
      if on == world.launch_at_login {
        (world, [])
      } else {
        (
          {
            ..world,
            launch_at_login: on,
            status_notice: if on {
              "Launch at login enabled"
            } else {
              "Launch at login disabled"
            },
          },
          [ApplyLaunchAtLogin(on)],
        )
      }
    SyncLaunchAtLogin(on) => ({ ..world, launch_at_login: on, }, [])
    SetPopoverOpen(open) =>
      if open == world.popover_open {
        (world, [])
      } else {
        ({ ..world, popover_open: open, }, [])
      }
    Undo => {
      guard world.undo is Some(u) else { return (world, []) }
      let st = world.channel(u.channel)
      // Restore ranked & blocked; also ensure any currently connected device
      // isn't dropped if it wasn't in prev lists.
      let restored_st : ChannelState = {
        ..st,
        ranked: clone_entries(u.prev_ranked),
        blocked: clone_entries(u.prev_blocked),
        hold_uid: u.prev_hold,
      }
      let (synced_ranked, synced_blocked, _) = sync_entries(
        restored_st,
        st.connected,
        st.current_default_id,
      )
      let final_st = {
        ..restored_st,
        ranked: synced_ranked,
        blocked: synced_blocked,
      }
      let effects : Array[Effect] = [PersistConfig]
      let w = enforce_channel_now(
        {
          ..world.with_channel(u.channel, final_st),
          undo: None,
          status_notice: "Undid: \{u.label}",
        },
        u.channel,
        effects,
      )
      (w, effects)
    }
    Tick(now_ms~) =>
      match world.undo {
        Some(u) if now_ms >= u.expires_at_ms => ({ ..world, undo: None, }, [])
        _ => (world, [])
      }
  }
}
