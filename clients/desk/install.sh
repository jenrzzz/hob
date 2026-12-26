#!/bin/sh
# Installs the desk helper on a Mac, for the person signed in to it:
#   curl -fsS __HOB_URL__/desk/install.sh | sh
#   curl -fsS __HOB_URL__/desk/install.sh | sh -s remove
# It asks for a code from the Hob app: More, My day, Add a computer.
set -eu

url='__HOB_URL__'
label=place.amber.hob.desk
folder="$HOME/Library/Application Support/hob-desk"
agent="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"

[ "$(uname)" = Darwin ] || { echo "This is for a Mac. For Windows, see the Hob app." >&2; exit 1; }

if [ "${1:-}" = remove ]; then
  launchctl bootout "$domain/$label" 2>/dev/null || true
  rm -f "$agent" "$folder/desk.js" "$folder/config.json" "$folder/auth" "$folder/desk.log"
  rmdir "$folder" 2>/dev/null || true
  echo "Removed. Remove this Mac in the Hob app too."
  exit 0
fi

name="$(scutil --get LocalHostName 2>/dev/null || hostname -s)"
mkdir -p "$folder" "$HOME/Library/LaunchAgents"
chmod 700 "$folder"
curl -fsS "$url/desk/desk.js" -o "$folder/desk.js.new"
mv "$folder/desk.js.new" "$folder/desk.js"

# Already paired: this is an update, unless a code is given.
if [ ! -s "$folder/auth" ] || [ -n "${HOB_CODE:-}" ]; then
  code="${HOB_CODE:-}"
  if [ -z "$code" ]; then
    printf 'Code from the Hob app: ' > /dev/tty
    read -r code < /dev/tty
  fi
  code="$(printf %s "$code" | tr -cd 'A-Za-z0-9')"
  answer="$(curl -sS -m 20 -H 'Content-Type: application/json' --data-binary @- "$url/v1/computers/pair" <<JSON
{"code":"$code","name":"$name","platform":"macos"}
JSON
)"
  token="$(printf %s "$answer" | sed -n 's/.*"token":"\([a-z0-9_]*\)".*/\1/p')"
  [ -n "$token" ] || { echo "hob said no: $answer" >&2; exit 1; }
  (umask 077; printf 'Authorization: Bearer %s\n' "$token" > "$folder/auth"; printf '{"url":"%s"}\n' "$url" > "$folder/config.json")
fi

cat > "$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/osascript</string>
    <string>-l</string><string>JavaScript</string>
    <string>$folder/desk.js</string>
    <string>$folder</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>ProcessType</key><string>Background</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>StandardErrorPath</key><string>$folder/desk.log</string>
</dict>
</plist>
PLIST

launchctl bootout "$domain/$label" 2>/dev/null || true
# bootout returns before the old one has gone.
tries=0
until launchctl bootstrap "$domain" "$agent" 2>/dev/null; do
  tries=$((tries + 1))
  [ "$tries" -lt 10 ] || { echo "launchd would not start it: try again, or sign out and in" >&2; exit 1; }
  sleep 1
done
echo "$name now tells hob which app is in front, while your presence or log is on."
echo "Its log: $folder/desk.log"
