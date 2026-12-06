///|
/// Pure routing-event history buffer (24 h window + 1 baseline anchor, capped
/// at `history_max_events`) and TOML persistence codec for
/// `~/.config/macaudiofixer/history.toml`.

///|
/// Prune `events` relative to `now_ms`, keeping all events within the last
/// `history_window_ms` (24 h) plus at most one latest pre-window baseline event
/// so a quiet day still knows when state became steady. Caps total length at
/// `history_max_events` keeping the newest entries.
pub fn prune_history(
  events : Array[RoutingEvent],
  now_ms : Int64,
) -> Array[RoutingEvent] {
  if events.is_empty() {
    return []
  }
  let cutoff = now_ms - history_window_ms
  let mut baseline : RoutingEvent? = None
  let recent : Array[RoutingEvent] = []
  for ev in events {
    if ev.time_ms < cutoff {
      match baseline {
        None => baseline = Some(ev)
        Some(prev) => if ev.time_ms >= prev.time_ms { baseline = Some(ev) }
      }
    } else {
      recent.push(ev)
    }
  }
  let combined : Array[RoutingEvent] = []
  if baseline is Some(b) {
    combined.push(b)
  }
  for ev in recent {
    combined.push(ev)
  }
  if combined.length() <= history_max_events {
    return combined
  }
  let start = combined.length() - history_max_events
  let trimmed : Array[RoutingEvent] = []
  for i in start..<combined.length() {
    trimmed.push(combined[i])
  }
  trimmed
}

///|
/// Purely append `new_events` onto `events` and prune relative to `now_ms`.
pub fn append_history(
  events : Array[RoutingEvent],
  new_events : Array[RoutingEvent],
  now_ms : Int64,
) -> Array[RoutingEvent] {
  if new_events.is_empty() {
    return events
  }
  let merged : Array[RoutingEvent] = []
  for ev in events {
    merged.push(ev)
  }
  for ev in new_events {
    merged.push(ev)
  }
  prune_history(merged, now_ms)
}

///|
/// Install persisted routing events into `world`, pruned against `now_ms`.
pub fn apply_saved_history(
  world : World,
  events : Array[RoutingEvent],
  now_ms : Int64,
) -> World {
  { ..world, history: prune_history(events, now_ms), }
}

///|
/// Return the most recent `TakeoverBlocked` event within 24 h of `now_ms`.
pub fn latest_takeover(
  events : Array[RoutingEvent],
  now_ms : Int64,
) -> RoutingEvent? {
  let cutoff = now_ms - history_window_ms
  let mut i = events.length() - 1
  while i >= 0 {
    let ev = events[i]
    if ev.time_ms < cutoff {
      return None
    }
    if ev.kind == TakeoverBlocked && ev.time_ms <= now_ms {
      return Some(ev)
    }
    i -= 1
  }
  None
}

///|
/// Takeover attempts by the same device within this span of the latest one are
/// reported together ("… 3× · 12:43").
pub let takeover_burst_ms : Int64 = 90_000L

///|
/// Latest blocked takeover plus how many attempts the same device made on the
/// same channel within `takeover_burst_ms` before it (including itself).
pub fn latest_takeover_burst(
  events : Array[RoutingEvent],
  now_ms : Int64,
) -> (RoutingEvent, Int32)? {
  guard latest_takeover(events, now_ms) is Some(last) else { return None }
  let since = last.time_ms - takeover_burst_ms
  let mut count = 0
  for ev in events {
    if ev.kind == TakeoverBlocked &&
      ev.channel == last.channel &&
      ev.device_uid == last.device_uid &&
      ev.time_ms >= since &&
      ev.time_ms <= last.time_ms {
      count += 1
    }
  }
  Some((last, count))
}

///|
fn toml_string_array(items : Array[String]) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  for i in 0..<items.length() {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(toml_escape(items[i]))
  }
  buf.write_char(']')
  buf.to_string()
}

///|
fn parse_toml_string_array(raw : StringView) -> Array[String] {
  let s = raw.trim()
  if s.length() < 2 || !s.has_prefix("[") || !s.has_suffix("]") {
    return []
  }
  let inner = s.clamped_view(start=1, end=s.length() - 1)
  let out : Array[String] = []
  let mut in_str = false
  let mut esc = false
  let cur = StringBuilder()
  for ch in inner {
    if !in_str {
      if ch == '"' {
        in_str = true
        esc = false
        cur.reset()
      }
    } else if esc {
      match ch {
        '\\' => cur.write_char('\\')
        '"' => cur.write_char('"')
        'n' => cur.write_char('\n')
        'r' => cur.write_char('\r')
        't' => cur.write_char('\t')
        other => cur.write_char(other)
      }
      esc = false
    } else if ch == '\\' {
      esc = true
    } else if ch == '"' {
      out.push(cur.to_string())
      in_str = false
    } else {
      cur.write_char(ch)
    }
  }
  out
}

///|
fn parse_int64_opt(raw : StringView) -> Int64? {
  let s = raw.trim()
  if s.is_empty() {
    return None
  }
  let mut neg = false
  let mut started = false
  let mut acc : Int64 = 0L
  for ch in s {
    if !started && ch == '-' {
      neg = true
      started = true
      continue
    }
    if ch < '0' || ch > '9' {
      return None
    }
    started = true
    acc = acc * 10L + (ch.to_int() - '0'.to_int()).to_int64()
  }
  if !started || (neg && s.length() == 1) {
    return None
  }
  Some(if neg { -acc } else { acc })
}

///|
fn opt_str_to_toml(v : String?) -> String {
  match v {
    Some(s) => toml_escape(s)
    None => "\"\""
  }
}

///|
fn toml_to_opt_str(raw : StringView) -> String? {
  let s = toml_unescape(raw)
  if s.is_empty() {
    None
  } else {
    Some(s)
  }
}

///|
pub fn serialize_history(events : Array[RoutingEvent]) -> String {
  let buf = StringBuilder()
  buf.write_string("# MacAudioFixer routing event history\n")
  for ev in events {
    buf.write_string("\n[[event]]\n")
    buf.write_string("time_ms = \{ev.time_ms}\n")
    buf.write_string("channel = \{toml_escape(ev.channel.key())}\n")
    buf.write_string("kind = \{toml_escape(ev.kind.key())}\n")
    buf.write_string("device_uid = \{toml_escape(ev.device_uid)}\n")
    buf.write_string("device_name = \{toml_escape(ev.device_name)}\n")
    buf.write_string("in_live = \{opt_str_to_toml(ev.input_snap.live_uid)}\n")
    buf.write_string("in_hold = \{opt_str_to_toml(ev.input_snap.hold_uid)}\n")
    buf.write_string(
      "in_conn = \{toml_string_array(ev.input_snap.connected_uids)}\n",
    )
    buf.write_string("out_live = \{opt_str_to_toml(ev.output_snap.live_uid)}\n")
    buf.write_string("out_hold = \{opt_str_to_toml(ev.output_snap.hold_uid)}\n")
    buf.write_string(
      "out_conn = \{toml_string_array(ev.output_snap.connected_uids)}\n",
    )
  }
  buf.to_string()
}

///|
priv struct PendingHistoryEvent {
  mut active : Bool
  mut time_ms : Int64?
  mut channel : Channel?
  mut kind : RoutingEventKind?
  mut device_uid : String
  mut device_name : String
  mut in_live : String?
  mut in_hold : String?
  mut in_conn : Array[String]
  mut out_live : String?
  mut out_hold : String?
  mut out_conn : Array[String]
}

///|
fn PendingHistoryEvent::empty() -> PendingHistoryEvent {
  {
    active: false,
    time_ms: None,
    channel: None,
    kind: None,
    device_uid: "",
    device_name: "",
    in_live: None,
    in_hold: None,
    in_conn: [],
    out_live: None,
    out_hold: None,
    out_conn: [],
  }
}

///|
fn PendingHistoryEvent::flush_into(
  self : PendingHistoryEvent,
  out : Array[RoutingEvent],
) -> Unit {
  if !self.active {
    return
  }
  if self.time_ms is Some(time_ms) &&
    self.channel is Some(channel) &&
    self.kind is Some(kind) &&
    !self.device_uid.is_empty() {
    out.push({
      time_ms,
      channel,
      kind,
      device_uid: self.device_uid,
      device_name: if self.device_name.is_empty() {
        self.device_uid
      } else {
        self.device_name
      },
      input_snap: {
        live_uid: self.in_live,
        hold_uid: self.in_hold,
        connected_uids: self.in_conn,
      },
      output_snap: {
        live_uid: self.out_live,
        hold_uid: self.out_hold,
        connected_uids: self.out_conn,
      },
    })
  }
}

///|
pub fn parse_history(src : String) -> Array[RoutingEvent] {
  let out : Array[RoutingEvent] = []
  let mut cur = PendingHistoryEvent::empty()
  for raw_line in src.split("\n") {
    let line = raw_line.trim()
    if line.is_empty() || line.has_prefix("#") {
      continue
    }
    if line == "[[event]]" {
      cur.flush_into(out)
      cur = PendingHistoryEvent::empty()
      cur.active = true
      continue
    }
    if !cur.active {
      continue
    }
    match line.find("=") {
      Some(eq_idx) => {
        let k = line.clamped_view(start=0, end=eq_idx).trim()
        let v = line.clamped_view(start=eq_idx + 1).trim()
        match k {
          "time_ms" => cur.time_ms = parse_int64_opt(v)
          "channel" =>
            cur.channel = match toml_unescape(v) {
              "input" => Some(Input)
              "output" => Some(Output)
              _ => None
            }
          "kind" => cur.kind = RoutingEventKind::from_key(toml_unescape(v))
          "device_uid" => cur.device_uid = toml_unescape(v)
          "device_name" => cur.device_name = toml_unescape(v)
          "in_live" => cur.in_live = toml_to_opt_str(v)
          "in_hold" => cur.in_hold = toml_to_opt_str(v)
          "in_conn" => cur.in_conn = parse_toml_string_array(v)
          "out_live" => cur.out_live = toml_to_opt_str(v)
          "out_hold" => cur.out_hold = toml_to_opt_str(v)
          "out_conn" => cur.out_conn = parse_toml_string_array(v)
          _ => ()
        }
      }
      None => ()
    }
  }
  cur.flush_into(out)
  out
}
