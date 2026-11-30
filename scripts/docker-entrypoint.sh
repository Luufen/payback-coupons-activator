#!/bin/sh
# Runs inside xvfb-run (DISPLAY and XAUTHORITY are set), then executes the container command.
# With VNC_PASSWORD set, x11vnc shares the virtual screen on port 5900, so a person can watch the browser
# and complete a 2FA prompt or a Turnstile checkbox by hand (e.g. on the first login with a new profile).
set -e

if [ -n "$VNC_PASSWORD" ]; then
  PASSWD_FILE=$(mktemp)
  x11vnc -storepasswd "$VNC_PASSWORD" "$PASSWD_FILE" >/dev/null 2>&1
  x11vnc -display "$DISPLAY" -auth "$XAUTHORITY" -rfbauth "$PASSWD_FILE" -rfbport 5900 \
    -forever -shared -quiet -bg -o /tmp/x11vnc.log
  echo "VNC: virtueller Bildschirm auf Port 5900 freigegeben."
fi

exec "$@"
