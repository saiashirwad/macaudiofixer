///|
/// Local wall-clock formatting for footer timestamps.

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
