#!/bin/sh
# End-to-end self-check for the retry logic in payback-activate.sh.
# Fakes xvfb-run, docker, sleep and curl on PATH, uses a temp HOME and a temp PROJECT with a dummy token: no network, no real run.
# Run: sh scripts/cron/retry.test.sh
WRAPPER="$(dirname "$0")/payback-activate.sh"
FAIL=0
check() { [ "$2" = "$3" ] && echo "ok   $1" || { echo "FAIL $1: expected '$3', got '$2'"; FAIL=1; }; }

# scenario <name> <plan>: plan = one line per attempt, "<exit code> <number of activated coupons>"
# Optional S_RUNNER / S_JITTER set RUNNER / START_JITTER for the wrapper.
# Results: RC, ATTEMPTS, MESSAGES, STATUS, CALLS (one line per runner call: "<command> <args>"), SLEEPS (one per sleep).
scenario() {
  T=$(mktemp -d)
  mkdir -p "$T/bin" "$T/home" "$T/project"
  printf 'TELEGRAM_BOT_TOKEN=dummy\nTELEGRAM_CHAT_ID=42\n' > "$T/project/.env.local"
  printf '%s\n' "$2" > "$T/plan"
  cat > "$T/bin/xvfb-run" <<EOF
#!/bin/sh
echo "\$(basename "\$0") \$*" >> "$T/calls"
n=\$(( \$(cat "$T/count" 2>/dev/null || echo 0) + 1 )); echo \$n > "$T/count"
set -- \$(sed -n "\${n}p" "$T/plan")
i=0; while [ \$i -lt \$2 ]; do i=\$((i + 1)); echo "Coupon \$i aktiviert (0 übrig): id\$i"; done
[ \$1 -ne 0 ] && echo "Error: Timeout waiting for password step (attempt \$n)"
exit \$1
EOF
  cat > "$T/bin/curl" <<EOF
#!/bin/sh
for a; do case \$a in text=*) printf '%s\n' "\${a#text=}" >> "$T/messages";; esac; done
printf '{"ok":true}\n200'
EOF
  cp "$T/bin/xvfb-run" "$T/bin/docker"
  printf '#!/bin/sh
echo "$1" >> "%s/sleeps"
' "$T" > "$T/bin/sleep"
  chmod +x "$T/bin/xvfb-run" "$T/bin/docker" "$T/bin/sleep" "$T/bin/curl"
  HOME="$T/home" PROJECT="$T/project" RUNNER="${S_RUNNER:-}" START_JITTER="${S_JITTER:-0}" RETRY_DELAY=7     PATH="$T/bin:$PATH" sh "$WRAPPER"
  RC=$?
  CALLS=$(cat "$T/calls" 2>/dev/null)
  SLEEPS=$(cat "$T/sleeps" 2>/dev/null)
  unset S_RUNNER S_JITTER
  ATTEMPTS=$(cat "$T/count" 2>/dev/null)
  MESSAGES=$(cat "$T/messages" 2>/dev/null)
  STATUS=$(cat "$T/home/.local/state/payback-activate/last-run.txt")
  rm -rf "$T"
}

scenario "all fail" "1 0
1 2
1 0
1 0"
check "all fail: 4 attempts" "$ATTEMPTS" "4"
check "all fail: exit 1" "$RC" "1"
check "all fail: one failure message with total and last error" "$MESSAGES" "PAYBACK Coupon-Job: alle 4 Versuche fehlgeschlagen (letzter Exit 1). Bis dahin 2 Coupons aktiviert.
Fehler: Error: Timeout waiting for password step (attempt 4)"
check "all fail: status" "${STATUS#* | }" "fehler: Versuch 4/4, Exit 1, 2 Coupons aktiviert, Bot-Nachricht HTTP 200"

scenario "second succeeds" "1 3
0 5"
check "retry ok: stops after 2 attempts" "$ATTEMPTS" "2"
check "retry ok: exit 0" "$RC" "0"
check "retry ok: success message counts both attempts, no failure message" "$MESSAGES" "8 PAYBACK Coupons wurden aktiviert."
check "retry ok: status" "${STATUS#* | }" "ok: Versuch 2/4, 8 Coupons aktiviert, Bot-Nachricht HTTP 200"

scenario "first ok, nothing to do" "0 0"
check "no coupons: 1 attempt" "$ATTEMPTS" "1"
check "no coupons: no message" "$MESSAGES" ""
check "no coupons: status" "${STATUS#* | }" "ok: Versuch 1/4, keine neuen Coupons aktiviert"
check "npm runner: xvfb-run + npm" "$CALLS" "xvfb-run -a npm run activatePaybackCoupons"
check "no jitter: no sleep" "$SLEEPS" ""

S_RUNNER=docker scenario "docker runner" "1 1
0 2"
check "docker: compose run without TTY, once per attempt" "$CALLS" "docker compose run --rm -T activator
docker compose run --rm -T activator"
check "docker: retry delay between attempts" "$SLEEPS" "7"
check "docker: success message" "$MESSAGES" "3 PAYBACK Coupons wurden aktiviert."

S_JITTER=600 scenario "jitter" "0 0"
check "jitter: one start sleep below 600 s" "$(echo "$SLEEPS" | awk '$1 >= 0 && $1 < 600 { n++ } END { print n }')" "1"
check "jitter: then the run" "$ATTEMPTS" "1"

S_RUNNER=podman scenario "unknown runner" "0 0"
check "unknown runner: exit 1" "$RC" "1"
check "unknown runner: no run" "$CALLS" ""
check "unknown runner: status" "${STATUS#* | }" "fehler: unbekannter RUNNER 'podman' (npm|docker)"

exit $FAIL
