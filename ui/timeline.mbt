///|
/// Pure event-spaced timeline layout engine (`timeline_layout`) mapping
/// `@core.RoutingEvent` history into track segments, break markers, time-axis
/// labels, and merged takeover-attempt clusters.

///|
let cluster_merge_ms : Int64 = 90_000L // 1.5 min

///|
/// Takeover ticks stay this far left of the NOW edge so they never sit on
/// the live dot, next ring, or blocked glyph.
let attempt_now_clearance_pt : Double = 12.0

///|
let max_recent_clusters : Int32 = 6

///|
let lead_cap_ms : Int64 = 480_000L // 8 min

///|
let break_threshold_min : Double = 90.0

///|
let break_width_pt : Double = 26.0

///|
let break_split_half_gap : Double = 3.5

///|
let label_min_sep_pt : Double = 38.0

///|
let label_break_clearance_pt : Double = 24.0

///|
#derive(Eq, Debug)
pub(all) enum SegmentKind {
  Connected
  Live
  Hold
}

///|
#derive(Eq, Debug)
pub(all) struct TrackSegment {
  channel : @core.Channel
  device_uid : String
  x0 : Double
  x1 : Double
  kind : SegmentKind
}

///|
#derive(Eq, Debug)
pub(all) struct AxisBreak {
  x : Double
  label : String
}

///|
#derive(Eq, Debug)
pub(all) enum LabelAnchor {
  Start
  Middle
  End
}

///|
#derive(Eq, Debug)
pub(all) struct AxisLabel {
  x : Double
  text : String
  anchor : LabelAnchor
}

///|
#derive(Eq, Debug)
pub(all) struct AttemptCluster {
  channel : @core.Channel
  device_uid : String
  device_name : String
  x : Double
  time_ms : Int64
  end_ms : Int64
  count : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct TimelineLayout {
  ws_ms : Int64
  steady : Bool
  segments : Array[TrackSegment]
  breaks : Array[AxisBreak]
  labels : Array[AxisLabel]
  attempt_clusters : Array[AttemptCluster]
}

///|
pub fn TimelineLayout::segments_for(
  self : TimelineLayout,
  ch : @core.Channel,
  uid : String,
) -> Array[TrackSegment] {
  let out : Array[TrackSegment] = []
  for seg in self.segments {
    if seg.channel == ch && seg.device_uid == uid {
      out.push(seg)
    }
  }
  out
}

///|
pub fn TimelineLayout::attempts_for(
  self : TimelineLayout,
  ch : @core.Channel,
  uid : String,
) -> Array[AttemptCluster] {
  let out : Array[AttemptCluster] = []
  for c in self.attempt_clusters {
    if c.channel == ch && c.device_uid == uid {
      out.push(c)
    }
  }
  out
}

///|
fn floor_div_i64(a : Int64, b : Int64) -> Int64 {
  let q = a / b
  let r = a % b
  if r != 0L && (r < 0L) != (b < 0L) {
    q - 1L
  } else {
    q
  }
}

///|
fn weekday_short(day_since_epoch : Int64) -> String {
  // 1970-01-01 was Thursday (index 4 in 0=Sun..6=Sat).
  let idx = (((day_since_epoch + 4L) % 7L + 7L) % 7L).to_int()
  match idx {
    0 => "Sun"
    1 => "Mon"
    2 => "Tue"
    3 => "Wed"
    4 => "Thu"
    5 => "Fri"
    _ => "Sat"
  }
}

///|
/// Format a Unix epoch timestamp in `H:MM` (24h), adding a short weekday prefix
/// like `"Sat 18:40"` when `ts_ms` is not on the same local calendar day as `now_ms`.
pub fn format_clock_time(
  ts_ms : Int64,
  now_ms : Int64,
  tz_offset_min~ : Int32 = 0,
) -> String {
  let off_ms = tz_offset_min.to_int64() * 60_000L
  let ts_min = floor_div_i64(ts_ms + off_ms, 60_000L)
  let now_min = floor_div_i64(now_ms + off_ms, 60_000L)
  let ts_day = floor_div_i64(ts_min, 1440L)
  let now_day = floor_div_i64(now_min, 1440L)
  let mod_min = (ts_min - ts_day * 1440L).to_int()
  let hh = mod_min / 60
  let mm = mod_min % 60
  let mm_str = if mm < 10 { "0\{mm}" } else { "\{mm}" }
  let clock = "\{hh}:\{mm_str}"
  if ts_day == now_day {
    clock
  } else {
    "\{weekday_short(ts_day)} \{clock}"
  }
}

///|
fn round_int(x : Double) -> Int32 {
  (x + 0.5).floor().to_int()
}

///|
pub fn format_break_duration(gap_min : Double) -> String {
  if gap_min < 60.0 {
    "\{round_int(gap_min)}m"
  } else if gap_min < 1440.0 {
    "\{round_int(gap_min / 60.0)}h"
  } else {
    "\{round_int(gap_min / 1440.0)}d"
  }
}

///|
priv struct TimeCluster {
  t_ms : Int64
  mut end_ms : Int64
}

///|
fn cluster_timestamps(ts : Array[Int64]) -> Array[TimeCluster] {
  let out : Array[TimeCluster] = []
  for t in ts {
    let n = out.length()
    if n > 0 && t - out[n - 1].end_ms <= cluster_merge_ms {
      out[n - 1].end_ms = t
    } else {
      out.push({ t_ms: t, end_ms: t, })
    }
  }
  out
}

///|
fn collect_devices(
  events : Array[@core.RoutingEvent],
) -> Array[(@core.Channel, String)] {
  let out : Array[(@core.Channel, String)] = []
  let add = fn(ch : @core.Channel, uid : String) {
    for pair in out {
      if pair.0 == ch && pair.1 == uid {
        return
      }
    }
    out.push((ch, uid))
  }
  for ev in events {
    for u in ev.input_snap.connected_uids {
      add(Input, u)
    }
    if ev.input_snap.live_uid is Some(u) {
      add(Input, u)
    }
    if ev.input_snap.hold_uid is Some(u) {
      add(Input, u)
    }
    for u in ev.output_snap.connected_uids {
      add(Output, u)
    }
    if ev.output_snap.live_uid is Some(u) {
      add(Output, u)
    }
    if ev.output_snap.hold_uid is Some(u) {
      add(Output, u)
    }
  }
  out
}

///|
#derive(Eq)
priv enum RawRunKind {
  Off
  On
  LiveRun
  HoldRun
}

///|
priv struct RawRun {
  t0_ms : Int64
  mut t1_ms : Int64
  kind : RawRunKind
}

///|
fn compute_runs(
  events : Array[@core.RoutingEvent],
  ch : @core.Channel,
  uid : String,
  ws_ms : Int64,
  now_ms : Int64,
) -> Array[RawRun] {
  let out : Array[RawRun] = []
  let n = events.length()
  for i in 0..<n {
    let ev = events[i]
    let t1 = if i + 1 < n { events[i + 1].time_ms } else { now_ms }
    let t0 = if ev.time_ms > ws_ms { ev.time_ms } else { ws_ms }
    if t1 <= t0 {
      continue
    }
    let snap = ev.channel_snap(ch)
    let kind : RawRunKind = if !snap.is_connected(uid) {
      Off
    } else if snap.live_uid == Some(uid) {
      if snap.hold_uid == Some(uid) {
        HoldRun
      } else {
        LiveRun
      }
    } else {
      On
    }
    let m = out.length()
    if m > 0 && out[m - 1].kind == kind && out[m - 1].t1_ms == t0 {
      out[m - 1].t1_ms = t1
    } else {
      out.push({ t0_ms: t0, t1_ms: t1, kind, })
    }
  }
  out
}

///|
fn split_at_breaks(
  x0 : Double,
  x1 : Double,
  breaks : Array[AxisBreak],
) -> Array[(Double, Double)] {
  let pts : Array[Double] = [x0]
  for b in breaks {
    if b.x > x0 + 4.0 && b.x < x1 - 4.0 {
      pts.push(b.x - break_split_half_gap)
      pts.push(b.x + break_split_half_gap)
    }
  }
  pts.push(x1)
  let out : Array[(Double, Double)] = []
  let mut i = 0
  while i + 1 < pts.length() {
    let p0 = pts[i]
    let p1 = pts[i + 1]
    if p1 - p0 >= 0.5 {
      out.push((p0, p1))
    }
    i += 2
  }
  out
}

///|
/// Pure event-spaced timeline layout matching `events.html`'s `timeline`,
/// `cluster`, `hijClusters`, `runs`, and break-splitting `seg`.
/// Coordinates returned (`x0`, `x1`, `b.x`, `l.x`, `c.x`) are in `[0.0, width]`.
pub fn timeline_layout(
  events : Array[@core.RoutingEvent],
  now_ms : Int64,
  width : Double,
  tz_offset_min~ : Int32 = 0,
) -> TimelineLayout {
  let sorted = events.copy()
  sorted.sort_by(fn(a, b) { a.time_ms.compare(b.time_ms) })

  let ts : Array[Int64] = []
  for ev in sorted {
    if ev.time_ms < now_ms {
      ts.push(ev.time_ms)
    }
  }
  let cl = cluster_timestamps(ts)
  let cutoff_ms = now_ms - @core.history_window_ms
  let recent : Array[TimeCluster] = []
  for c in cl {
    if c.t_ms > cutoff_ms {
      recent.push(c)
    }
  }

  let mut ws_ms : Int64 = now_ms - 3_600_000L
  let mut steady = false
  let breaks : Array[AxisBreak] = []
  let labels : Array[AxisLabel] = []
  let knots : Array[Int64] = []
  let xs : Array[Double] = []

  if recent.is_empty() {
    steady = true
    let since = if cl.is_empty() {
      now_ms - 3_600_000L
    } else {
      cl[cl.length() - 1].t_ms
    }
    ws_ms = since
    knots.push(since)
    knots.push(now_ms)
    xs.push(0.0)
    xs.push(width)
    labels.push({
      x: 0.0,
      text: "Steady since \{format_clock_time(since, now_ms, tz_offset_min~)}",
      anchor: Start,
    })
  } else {
    let keep_start = (recent.length() - max_recent_clusters).max(0)
    let keep : Array[TimeCluster] = []
    for i in keep_start..<recent.length() {
      keep.push(recent[i])
    }
    let first_t = keep[0].t_ms
    let mut first_cl_idx : Int32 = -1
    for i in 0..<cl.length() {
      if cl[i].t_ms == first_t {
        first_cl_idx = i
        break
      }
    }
    let lead_ms : Int64 = if first_cl_idx > 0 {
      let gap = first_t - cl[first_cl_idx - 1].end_ms
      if gap > lead_cap_ms {
        lead_cap_ms
      } else if gap > 0L {
        gap
      } else {
        0L
      }
    } else {
      0L
    }
    if lead_ms > 0L {
      knots.push(first_t - lead_ms)
    }
    for c in keep {
      knots.push(c.t_ms)
    }
    if now_ms > knots[knots.length() - 1] {
      knots.push(now_ms)
    }
    ws_ms = knots[0]

    let gap_count = knots.length() - 1
    let gaps : Array[Double] = []
    let is_break : Array[Bool] = []
    let mut nb : Int32 = 0
    for i in 0..<gap_count {
      let g_min = (knots[i + 1] - knots[i]).to_double() / 60_000.0
      gaps.push(g_min)
      let brk = g_min > break_threshold_min
      is_break.push(brk)
      if brk {
        nb += 1
      }
    }
    let eff_bw = if nb > 0 {
      let max_bw = width * 0.65 / nb.to_double()
      if break_width_pt < max_bw {
        break_width_pt
      } else {
        max_bw
      }
    } else {
      break_width_pt
    }
    let weights : Array[Double] = []
    let mut sum_w = 0.0
    for i in 0..<gap_count {
      let w = if is_break[i] {
        0.0
      } else {
        8.0 + 11.0 * @math.ln(1.0 + gaps[i].max(0.0))
      }
      weights.push(w)
      sum_w += w
    }
    if sum_w <= 0.0 {
      sum_w = 1.0
    }
    let free = (width - nb.to_double() * eff_bw).max(0.0)
    xs.push(0.0)
    for i in 0..<gap_count {
      let dx = if is_break[i] { eff_bw } else { weights[i] / sum_w * free }
      xs.push(xs[i] + dx)
    }
    for i in 0..<gap_count {
      if is_break[i] {
        breaks.push({
          x: (xs[i] + xs[i + 1]) * 0.5,
          label: format_break_duration(gaps[i]),
        })
      }
    }

    let x_map = fn(t_ms : Int64) -> Double {
      if t_ms <= knots[0] {
        return 0.0
      }
      for i in 0..<gap_count {
        if t_ms <= knots[i + 1] {
          let span = (knots[i + 1] - knots[i]).to_double()
          if span <= 0.0 {
            return xs[i + 1]
          }
          return xs[i] +
            (t_ms - knots[i]).to_double() / span * (xs[i + 1] - xs[i])
        }
      }
      width
    }

    // Place labels newest -> oldest, skipping collisions with placed labels
    // (<38pt, including NOW reserved at width - 14) or break labels (<24pt).
    let placed : Array[Double] = [width - 14.0]
    let mut ki = keep.length() - 1
    while ki >= 0 {
      let c = keep[ki]
      let x = x_map(c.t_ms)
      let mut collides = false
      for p in placed {
        if (p - x).abs() < label_min_sep_pt {
          collides = true
          break
        }
      }
      if !collides {
        for b in breaks {
          if (b.x - x).abs() < label_break_clearance_pt {
            collides = true
            break
          }
        }
      }
      if !collides {
        let anchor : LabelAnchor = if x < 14.0 { Start } else { Middle }
        labels.push({
          x,
          text: format_clock_time(c.t_ms, now_ms, tz_offset_min~),
          anchor,
        })
        placed.push(x)
      }
      ki -= 1
    }
  }

  let x_of = fn(t_ms0 : Int64) -> Double {
    if knots.length() < 2 {
      return width
    }
    // Events inside one burst share a single moment on the axis; otherwise
    // seconds-long flapping renders as slivers and dots.
    let mut t_ms = t_ms0
    for c in cl {
      if t_ms > c.t_ms && t_ms <= c.end_ms {
        t_ms = c.t_ms
        break
      }
    }
    if t_ms <= knots[0] {
      return 0.0
    }
    let gap_count = knots.length() - 1
    for i in 0..<gap_count {
      if t_ms <= knots[i + 1] {
        let span = (knots[i + 1] - knots[i]).to_double()
        if span <= 0.0 {
          return xs[i + 1]
        }
        return xs[i] +
          (t_ms - knots[i]).to_double() / span * (xs[i + 1] - xs[i])
      }
    }
    width
  }

  // Derive split track segments for every device appearing in history.
  let segments : Array[TrackSegment] = []
  for pair in collect_devices(sorted) {
    let (ch, uid) = pair
    for rn in compute_runs(sorted, ch, uid, ws_ms, now_ms) {
      let seg_kind : SegmentKind? = match rn.kind {
        Off => None
        On => Some(Connected)
        LiveRun => Some(Live)
        HoldRun => Some(Hold)
      }
      guard seg_kind is Some(kind) else { continue }
      let rx0 = x_of(rn.t0_ms)
      let rx1 = x_of(rn.t1_ms)
      if rx1 - rx0 < 0.5 {
        continue
      }
      for piece in split_at_breaks(rx0, rx1, breaks) {
        segments.push({
          channel: ch,
          device_uid: uid,
          x0: piece.0,
          x1: piece.1,
          kind,
        })
      }
    }
  }

  // Cluster TakeoverBlocked attempts within 1.5 min per (channel, device_uid).
  let attempt_clusters : Array[AttemptCluster] = []
  for ev in sorted {
    if ev.kind != TakeoverBlocked || ev.time_ms < ws_ms || ev.time_ms > now_ms {
      continue
    }
    let mut merged = false
    let mut j = attempt_clusters.length() - 1
    while j >= 0 {
      let prev = attempt_clusters[j]
      if prev.channel == ev.channel && prev.device_uid == ev.device_uid {
        if ev.time_ms - prev.end_ms <= cluster_merge_ms {
          attempt_clusters[j] = {
            ..prev,
            end_ms: ev.time_ms,
            count: prev.count + 1,
          }
          merged = true
        }
        break
      }
      j -= 1
    }
    if !merged {
      attempt_clusters.push({
        channel: ev.channel,
        device_uid: ev.device_uid,
        device_name: ev.device_name,
        x: x_of(ev.time_ms).min(width - attempt_now_clearance_pt),
        time_ms: ev.time_ms,
        end_ms: ev.time_ms,
        count: 1,
      })
    }
  }

  { ws_ms, steady, segments, breaks, labels, attempt_clusters, }
}
