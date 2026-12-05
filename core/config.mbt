///|
/// Human-readable TOML config codec for `~/.config/macaudiofixer/config.toml`.
/// Pure MoonBit, zero platform dependencies.

///|
#derive(Eq, Debug)
pub(all) struct SavedConfig {
  input_ranked : Array[RankedEntry]
  input_blocked : Array[RankedEntry]
  output_ranked : Array[RankedEntry]
  output_blocked : Array[RankedEntry]
  paused : Bool
}

///|
pub fn SavedConfig::empty() -> SavedConfig {
  {
    input_ranked: [],
    input_blocked: [],
    output_ranked: [],
    output_blocked: [],
    paused: false,
  }
}

///|
pub fn SavedConfig::from_world(world : World) -> SavedConfig {
  {
    input_ranked: clone_entries(world.input.ranked),
    input_blocked: clone_entries(world.input.blocked),
    output_ranked: clone_entries(world.output.ranked),
    output_blocked: clone_entries(world.output.blocked),
    paused: world.paused,
  }
}

///|
pub fn apply_saved_config(world : World, cfg : SavedConfig) -> World {
  {
    ..world,
    input: {
      ..world.input,
      ranked: clone_entries(cfg.input_ranked),
      blocked: clone_entries(cfg.input_blocked),
    },
    output: {
      ..world.output,
      ranked: clone_entries(cfg.output_ranked),
      blocked: clone_entries(cfg.output_blocked),
    },
    paused: cfg.paused,
  }
}

///|
fn toml_escape(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for ch in s {
    match ch {
      '\\' => buf.write_string("\\\\")
      '"' => buf.write_string("\\\"")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      '\t' => buf.write_string("\\t")
      _ => buf.write_char(ch)
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
fn toml_unescape(raw : StringView) -> String {
  let s = raw.trim()
  if s.length() < 2 || !s.has_prefix("\"") || !s.has_suffix("\"") {
    return s.to_owned()
  }
  let inner = s.clamped_view(start=1, end=s.length() - 1)
  let buf = StringBuilder()
  let mut esc = false
  for ch in inner {
    if esc {
      match ch {
        '\\' => buf.write_char('\\')
        '"' => buf.write_char('"')
        'n' => buf.write_char('\n')
        'r' => buf.write_char('\r')
        't' => buf.write_char('\t')
        other => buf.write_char(other)
      }
      esc = false
    } else if ch == '\\' {
      esc = true
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn write_entry_list(
  buf : StringBuilder,
  header : String,
  entries : Array[RankedEntry],
) -> Unit {
  for e in entries {
    buf.write_string("\n[[\{header}]]\n")
    buf.write_string("uid = \{toml_escape(e.uid)}\n")
    buf.write_string("name = \{toml_escape(e.name)}\n")
  }
}

///|
pub fn serialize_config(cfg : SavedConfig) -> String {
  let buf = StringBuilder()
  buf.write_string("# MacAudioFixer priority configuration\n")
  buf.write_string("paused = \{if cfg.paused { "true" } else { "false" }}\n")
  write_entry_list(buf, "input.ranked", cfg.input_ranked)
  write_entry_list(buf, "input.blocked", cfg.input_blocked)
  write_entry_list(buf, "output.ranked", cfg.output_ranked)
  write_entry_list(buf, "output.blocked", cfg.output_blocked)
  buf.to_string()
}

///|
priv enum ParseSection {
  Root
  InputRanked
  InputBlocked
  OutputRanked
  OutputBlocked
}

///|
fn flush_pending(
  section : ParseSection,
  uid : String,
  name : String,
  cfg : SavedConfig,
) -> Unit {
  guard !uid.is_empty() else { return }
  let entry : RankedEntry = {
    uid,
    name: if name.is_empty() {
      uid
    } else {
      name
    },
  }
  match section {
    InputRanked =>
      if !contains_uid(cfg.input_ranked, uid) &&
        !contains_uid(cfg.input_blocked, uid) {
        cfg.input_ranked.push(entry)
      }
    InputBlocked =>
      if !contains_uid(cfg.input_blocked, uid) {
        cfg.input_blocked.push(entry)
      }
    OutputRanked =>
      if !contains_uid(cfg.output_ranked, uid) &&
        !contains_uid(cfg.output_blocked, uid) {
        cfg.output_ranked.push(entry)
      }
    OutputBlocked =>
      if !contains_uid(cfg.output_blocked, uid) {
        cfg.output_blocked.push(entry)
      }
    Root => ()
  }
}

///|
pub fn parse_config(src : String) -> SavedConfig {
  let cfg = SavedConfig::empty()
  let mut paused = false
  let mut section = Root
  let mut cur_uid = ""
  let mut cur_name = ""

  for raw_line in src.split("\n") {
    let line = raw_line.trim()
    if line.is_empty() || line.has_prefix("#") {
      continue
    }
    if line == "[[input.ranked]]" {
      flush_pending(section, cur_uid, cur_name, cfg)
      section = InputRanked
      cur_uid = ""
      cur_name = ""
      continue
    }
    if line == "[[input.blocked]]" {
      flush_pending(section, cur_uid, cur_name, cfg)
      section = InputBlocked
      cur_uid = ""
      cur_name = ""
      continue
    }
    if line == "[[output.ranked]]" {
      flush_pending(section, cur_uid, cur_name, cfg)
      section = OutputRanked
      cur_uid = ""
      cur_name = ""
      continue
    }
    if line == "[[output.blocked]]" {
      flush_pending(section, cur_uid, cur_name, cfg)
      section = OutputBlocked
      cur_uid = ""
      cur_name = ""
      continue
    }
    match line.find("=") {
      Some(eq_idx) => {
        let k = line.clamped_view(start=0, end=eq_idx).trim()
        let v = line.clamped_view(start=eq_idx + 1).trim()
        match (section, k) {
          (Root, "paused") => paused = v == "true"
          (_, "uid") => cur_uid = toml_unescape(v)
          (_, "name") => cur_name = toml_unescape(v)
          _ => ()
        }
      }
      None => ()
    }
  }
  flush_pending(section, cur_uid, cur_name, cfg)
  { ..cfg, paused, }
}
