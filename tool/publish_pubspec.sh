# publish_pubspec.sh - the one reader of a pubspec's top-level values.
#
# Sourced by tool/publish_guard.sh and tool/publish_scrub.sh, so both read a
# pubspec by the same rules. It only defines a function: sourcing it prints
# nothing and runs no check.

# Prints the value of the top-level `<key>:` line of a YAML file, with any
# trailing comment and one pair of surrounding quotes removed. Prints nothing
# when the file has no such line.
top_level_value() {
  awk -v key="$2" -v sq="'" '
    index($0, key ":") == 1 {
      v = substr($0, length(key) + 2)
      sub(/[ \t]+#.*$/, "", v)
      gsub(/^[ \t]+|[ \t]+$/, "", v)
      first = substr(v, 1, 1)
      last = substr(v, length(v), 1)
      if (length(v) >= 2 && first == last && (first == "\"" || first == sq)) {
        v = substr(v, 2, length(v) - 2)
      }
      print v
      exit
    }
  ' "$1"
}
