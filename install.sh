#!/bin/bash
# Builds Claude Live on this Mac and sets it up
set -eo pipefail
cd "$(dirname "$0")"

usage="Usage: ./install.sh           Build the app, put it in ~/Applications and add the Claude Code hooks
       ./install.sh --remove  Take out the app, its hooks and its data
       ./install.sh --help    Show this"
case "$#:$1" in
  0:) remove=0 ;;
  1:--remove) remove=1 ;;
  1:--help|1:-h) echo "$usage"; exit 0 ;;
  *) echo "$usage" >&2; exit 1 ;;
esac

die() { echo "$*" >&2; exit 1; }

apps="${APPS_DIR:-$HOME/Applications}"
app="$apps/Claude Live.app"
staged="$apps/.claude-live-new"
previous="$apps/.claude-live-old"
built="$PWD/build/Release/Claude Live.app"
settings="${SETTINGS_FILE:-$HOME/.claude/settings.json}"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# APPS_DIR is for testing: then nothing is quit, started, unregistered or cleared
live=1; [ -z "$APPS_DIR" ] || live=

mark='Claude Live.app/Contents/Resources/pill-hook'
hook="\"\$HOME/Applications/$mark\""
events='["UserPromptSubmit","PreToolUse","PostToolUse","PostToolUseFailure","PermissionRequest","Notification","Stop","StopFailure","Interrupt","SubagentStart","SubagentStop","SessionEnd"]'

# Takes our hooks out, then adds them back unless removing, so running twice never doubles them.
# Other people's hooks stay, and only what taking ours out leaves empty is dropped.
# This is jq code, so Bash has to leave every $ in it alone
# shellcheck disable=SC2016
filter='
def ours: type == "object" and (.command | type == "string" and contains($mark));
def unhook:
  if (.hooks | type) == "object" then
    reduce (.hooks | keys_unsorted[]) as $e (.;
      if (.hooks[$e]? | type) == "array" then
        .hooks[$e] as $old
        | [$old[] | if type == "object" and (.hooks | type) == "array" and any(.hooks[]; ours)
                    then .hooks |= map(select(ours | not)) | select(.hooks != [])
                    else . end] as $new
        | if $new == $old then .
          elif $new != [] then .hooks[$e] = $new
          else del(.hooks[$e]) | if .hooks == {} then del(.hooks) else . end
          end
      else . end)
  else . end;
unhook
| if $remove == 1 then . else
    reduce $events[] as $e (.; .hooks[$e] += [{hooks: [{type: "command", command: $cmd, timeout: (if $e == "PermissionRequest" then 3600 else 5 end)}]}])
  end'

# The settings as they are now. A missing or empty file counts as {}
read_settings() {
  local src="$file"
  [ -f "$src" ] || src=/dev/null
  /usr/bin/jq -s 'if length == 0 then {} elif length == 1 and (.[0] | type) == "object" then .[0] else error("no") end' "$src" 2>/dev/null
}

change() {
  /usr/bin/jq --arg mark "$mark" --arg cmd "$hook" --argjson events "$events" --argjson remove "$remove" "$filter" <<< "$1" 2>/dev/null
}

# Sets old and new, and stops if the file can't be changed safely
plan_settings() {
  old=$(read_settings) || die "$settings isn't valid JSON, please fix it first. Nothing was changed."
  new=$(change "$old") || die "The hooks in $settings aren't in the usual shape, please fix them first. Nothing was changed."
}

write_settings() {
  plan_settings
  [ "$new" != "$old" ] || return 0
  # One copy from before the first install
  if [ "$remove" = 0 ] && [ -f "$file" ] && [ ! -e "$settings.claude-live-backup" ] && ! grep -qF "$mark" "$file"; then
    cp -p "$file" "$settings.claude-live-backup"
  fi
  # No backup means there was no file before the first install
  if [ "$remove" = 1 ] && [ "$new" = "{}" ] && [ ! -L "$settings" ] && [ ! -e "$settings.claude-live-backup" ]; then
    rm -f "$file"; return 0
  fi
  # Write next to it and move over, so it is never half written. cp -p keeps the permissions
  mkdir -p "$(dirname "$file")"
  tmp=$(mktemp "$file.XXXXXX")
  [ ! -f "$file" ] || cp -p "$file" "$tmp"
  printf '%s\n' "$new" > "$tmp"
  mv -f "$tmp" "$file"
}

quit_app() {
  [ -n "$live" ] || return 0
  # A plain quit lets it take its pill down, or macOS keeps an empty one up
  if pkill -x "Claude Live"; then
    for _ in {1..100}; do pgrep -xq "Claude Live" || break; sleep 0.1; done
    ! pgrep -xq "Claude Live" || die "Claude Live didn't quit. Quit it yourself, then run this again."
  fi
  # The old widget can linger. By path, so no other app's widget is touched
  pkill -f "Claude Live.app/Contents/PlugIns/" || true
}

# True for macOS versions and SDKs from 27.3 on
new_enough() {
  local major minor
  IFS=. read -r major minor _ <<< "$1"
  [ "${major:-0}" -gt 27 ] || { [ "${major:-0}" -eq 27 ] && [ "${minor:-0}" -ge 3 ]; }
}

find_xcode() {
  local found dev
  if ! xcodebuild -version > /dev/null 2>&1; then
    # xcode-select may point at the Command Line Tools, so look for the app and use it just for this run
    dev=
    while read -r found; do
      if [ -x "$found/Contents/Developer/usr/bin/xcodebuild" ]; then dev="$found/Contents/Developer"; break; fi
    done < <(mdfind 'kMDItemCFBundleIdentifier == "com.apple.dt.Xcode"' 2>/dev/null; printf '%s\n' /Applications/Xcode*.app)
    [ -n "$dev" ] || die "Claude Live needs the full Xcode, so get it from the App Store, open it once and run this again. Nothing was changed."
    export DEVELOPER_DIR="$dev"
  fi
  # Both need an admin, so they are yours to run
  dev="${DEVELOPER_DIR:-$(xcode-select -p)}"
  xcodebuild -license check > /dev/null 2>&1 \
    || die "Xcode's license isn't accepted yet, so nothing was changed. Run this again after: sudo \"$dev/usr/bin/xcodebuild\" -license"
  xcodebuild -checkFirstLaunchStatus > /dev/null 2>&1 \
    || die "Xcode hasn't finished setting up, so nothing was changed. Run this again after: sudo \"$dev/usr/bin/xcodebuild\" -runFirstLaunch"
  new_enough "$(xcrun --sdk macosx --show-sdk-version 2>/dev/null)" \
    || die "This Xcode is too old to build for macOS 27.3, so update it and run this again. Nothing was changed."
}

[ "$(id -u)" != 0 ] || die "Please run this as yourself, without sudo. Nothing was changed."
if [ "$remove" = 0 ]; then
  version=$(sw_vers -productVersion)
  new_enough "$version" || die "Claude Live needs macOS 27.3 or newer, and this Mac has $version. Nothing was changed."
  find_xcode
fi

# Follow a link, so the real file gets written and the link stays
file="$settings"
for _ in {1..20}; do
  [ -L "$file" ] || break
  to=$(readlink "$file")
  case "$to" in /*) file="$to" ;; *) file="$(dirname "$file")/$to" ;; esac
done
[ ! -L "$file" ] || die "$settings is a link that goes in circles. Nothing was changed."
if [ -e "$file" ]; then
  [ -f "$file" ] && [ -r "$file" ] && [ -w "$file" ] || die "Can't read and write $settings. Nothing was changed."
fi
if [ -e "$file" ] || [ "$remove" = 0 ]; then
  dir=$(dirname "$file")
  while [ ! -e "$dir" ]; do dir=$(dirname "$dir"); done
  [ -d "$dir" ] && [ -w "$dir" ] || die "Can't write to the folder of $settings. Nothing was changed."
fi
plan_settings

# Deleting a folder needs write access to it and to every folder inside, and nothing locked.
# Better to find out now than to stop half way through
for copy in "$app" "$staged" "$previous"; do
  [ -e "$copy" ] || continue
  stuck=$(/usr/bin/find "$copy" \( -type d ! -exec test -w {} \; -o -flags +uchg,schg \) -print 2>/dev/null) && [ -z "$stuck" ] && [ -w "$apps" ] \
    || die "Can't delete or move $copy, so check its owner and permissions and that it isn't locked. Nothing was changed."
done

tmp=
cleanup() {
  # Stopped half way through a swap: the old app goes back
  if [ -d "$previous" ] && [ ! -e "$app" ]; then mv "$previous" "$app"; fi
  rm -rf "$staged" "$previous"
  [ -z "$tmp" ] || rm -f "$tmp"
}
trap cleanup EXIT

if [ "$remove" = 1 ]; then
  write_settings # Hooks first, so nothing starts the app again
  quit_app
  if [ -n "$live" ]; then
    for copy in "$app" "$built"; do [ ! -d "$copy" ] || "$lsregister" -u "$copy" > /dev/null 2>&1 || true; done
  fi
  rm -rf "$app" "$staged" "$previous"
  if [ -n "$live" ]; then
    rm -rf "$HOME/Library/Application Support/Claude Live"
    defaults delete dev.ascent.claudelive > /dev/null 2>&1 || true
  fi
  echo "Removed."
  exit 0
fi

echo "Building Claude Live, this takes a minute..."
./build.sh || die "The build failed, the reason is above. Nothing was installed or changed."
[ -d "$built" ] || die "The build left no app behind. Nothing was installed or changed."

# Copy next to the old one first, so there is always a whole app to fall back on
mkdir -p "$apps" 2>/dev/null || die "Couldn't make the folder $apps. Nothing was changed."
cleanup
ditto "$built" "$staged" || die "Couldn't copy the app to $apps. Nothing was changed."
first=1; [ ! -d "$app" ] || first=
quit_app
[ -n "$first" ] || mv "$app" "$previous" || die "Couldn't move the old app aside. Nothing was changed."
mv "$staged" "$app" || die "Couldn't put the new app in place. Nothing was changed."
rm -rf "$previous"

write_settings

if [ -n "$live" ]; then
  # The copy in build/ has the same id, and macOS should only know the installed one
  "$lsregister" -u "$built" > /dev/null 2>&1 || true
  rm -rf "$built"
  # Opening it normally shows the settings window, which you only want the first time
  if [ -n "$first" ]; then open "$app" || echo "Couldn't start it, so open Claude Live from $apps yourself."
  else open -g "$app" --args --quiet || echo "Couldn't start it, so open Claude Live from $apps yourself."
  fi
fi
echo "Installed. It shows up with your next Claude Code prompt (chats that are already open may need a restart)."
echo "To remove it, run: ./install.sh --remove"
