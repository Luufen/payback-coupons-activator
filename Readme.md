# PayBack Coupons Activator

The software is a coupon activation tool that automates the process of redeeming coupons on [PayBack](https://payback.de). Provide your login credentials and run the script — it logs in and activates every available coupon automatically, no manual clicking or selection required.

## Installation

For usage of the project you need [Node](https://nodejs.org/en/download/) & [npm](https://docs.npmjs.com/downloading-and-installing-node-js-and-npm) installed on your machine.
The minimal required version of [Node](https://nodejs.org/en/download/) is 24 and for [npm](https://docs.npmjs.com/downloading-and-installing-node-js-and-npm) is 11.

```sh
cd payback-coupons-activator
npm install
npx patchright install chrome
```

The browser is driven by [`patchright`](https://www.npmjs.com/package/patchright) and needs **real Google Chrome** (installed by the command above). For full stealth it runs **headful** by default, so the machine needs a display (a normal desktop session, WSLg on WSL2, or a virtual one such as `Xvfb`). The [Docker](#docker) image brings its own virtual display.

## Usage

### Preparing

Copy `.env` to `.env.local` and replace the variables with your own data.

```bash
cp .env .env.local
```

```bash
mode="production"
userEmailOrId="TYPE_YOUR_ID_OR_EMAIL"
userPassword="TYPE_YOUR_PASSWORD"
TELEGRAM_BOT_TOKEN="YOUR_TELEGRAM_BOT_TOKEN"
TELEGRAM_CHAT_ID="YOUR_TELEGRAM_CHAT_ID"
```

| Variable             | Description                                                                                      |
| -------------------- | ------------------------------------------------------------------------------------------------ |
| `mode`               | `production` enables Playwright's `forbidOnly` check; it does not switch the browser to headless |
| `userEmailOrId`      | Your PayBack email or customer number                                                            |
| `userPassword`       | Your PayBack password                                                                            |
| `TELEGRAM_BOT_TOKEN` | Telegram Bot API token (optional, from [@BotFather](https://t.me/BotFather))                     |
| `TELEGRAM_CHAT_ID`   | Your Telegram chat ID (optional, for notifications)                                              |

### Run

```sh
npm run activatePaybackCoupons
```

The run opens a visible Chrome window, logs in (skipped when the persistent profile still has a valid session) and activates every coupon on the coupon page one by one. To work around PayBack throttling after many clicks, the coupon page is **reloaded after every 50 activations**; the total count carries over across reloads. A coupon that cannot be activated (click timeout, or it stays "not activated") is logged and skipped, not retried. A run with ~150 coupons takes roughly 5 minutes; Playwright's per-test timeout is 10 minutes.

If you don't need to watch it, leave the window open but untouched — **closing it aborts the run**. Don't re-run immediately after a failure: rapid back-to-back logins trigger harder bot challenges on PayBack's side (`retries` is fixed at 0 for the same reason).

### Docker

Runs the activator in a container, without a visible window. Chrome stays headful, on a virtual display (`xvfb-run`, 1920x1080). The image contains no secrets: `.dockerignore` lets in only the code, and `compose.yaml` passes `.env` and `.env.local` at runtime (same order as the npm script, `.env.local` wins). The named volume `payback-state` keeps the Chrome profile (Cloudflare trust, PayBack session) and the run state between runs.

```sh
docker compose build
docker compose run --rm activator                                                    # activate coupons (default mode)
docker compose run --rm -e HEADLESS=1 activator                                      # headless Chrome (opt-in)
docker compose run --rm activator npx playwright test src/__smoke__/stealth.spec.ts  # smoke test
```

- Prefer the default mode. Headless Chrome reports `HeadlessChrome` in its user agent. In a real run, Cloudflare issued it no Turnstile token, so the login failed.
- In a normal run nobody sees the screen, so nobody can solve a Turnstile or 2FA by hand. If Cloudflare does not issue the token automatically, the run fails. For the first login (see below), set `VNC_PASSWORD` to watch the screen.
- Compose expands `$` in unquoted and double-quoted values of the env files, Node does not. Put a value that contains `$` in single quotes.
- Failure evidence lands on the host: a screenshot (`failure.png`) and the Playwright trace in `test-results/`, the HTML report in `playwright-report/`. Create both folders before the first run (`mkdir -p test-results playwright-report`). A folder that Docker creates belongs to root, and the container cannot write to it.

#### First login: watch the screen over VNC

The `payback-state` volume starts with an empty Chrome profile. PayBack may treat it as a new device and ask for 2FA, which an unattended run cannot answer (it waits 5 minutes, then fails). Your desktop profile cannot be copied over: Chrome encrypts its cookies with a key from the operating system. Run the first login with `VNC_PASSWORD` set instead. The container then shares its virtual screen on port 5900:

```sh
docker compose run --rm -p 127.0.0.1:5900:5900 -e VNC_PASSWORD='choose-one' activator
```

Connect a VNC viewer to `localhost:5900` (from another computer: `ssh -L 5900:localhost:5900 <server>` first) and complete the 2FA prompt or the Turnstile checkbox in the browser. VNC traffic is not encrypted and its password check is weak, so publish the port only on `127.0.0.1` and reach it through SSH. After a successful login the session stays in the volume, and later runs need no VNC.

### Home server (e.g. Proxmox)

- **Use a VM, not an LXC container.** Docker in an unprivileged LXC needs `nesting`/`keyctl` and breaks in odd ways, and Chrome makes it worse. A Debian VM with 2 vCPU, 2–4 GB RAM and Docker Engine is enough.
- **x86_64 only.** Google Chrome has no Linux ARM64 build.
- **A home IP helps.** Cloudflare trusts a residential German IP far more than a VPS or data-center IP.
- **Run it on one machine only.** Two machines with their own profiles mean two logins from two places. Turn off the old schedule when the server takes over.

Setup on the VM:

```sh
git clone <this repo> ~/payback-coupons-activator && cd ~/payback-coupons-activator
cp .env .env.local                  # then fill in the credentials (and Telegram, optional)
mkdir -p test-results playwright-report
docker compose build
docker compose run --rm -p 127.0.0.1:5900:5900 -e VNC_PASSWORD='choose-one' activator   # first login, see above
```

### Schedule (cron)

`scripts/cron/payback-activate.sh` wraps one run for cron: no two runs at once and none within 45 minutes of the last one, up to 3 retries 15 minutes apart, a Telegram message with the number of activated coupons, an error message only after the last attempt, and the status in `~/.local/state/payback-activate/last-run.txt`. It reads these variables:

| Variable       | Meaning                                                                                   |
| -------------- | ----------------------------------------------------------------------------------------- |
| `PROJECT`      | Path of the checkout (with `.env.local`; in Docker mode also `compose.yaml`)              |
| `RUNNER`       | `npm` (default: Chrome on the host under `xvfb-run`) or `docker` (`docker compose run`)   |
| `START_JITTER` | Random start delay of 0 to N seconds (default 0), so runs do not start at the same minute |

**Run it once or twice a day, not every hour.** New coupons appear a few times a week, and every run is another login-shaped visit that PayBack can count. Example (`crontab -e` on the VM), starting at a random time between 08:00–09:30 and 19:00–20:30:

```cron
0 8,19 * * * RUNNER=docker PROJECT=$HOME/payback-coupons-activator START_JITTER=5400 sh $HOME/payback-coupons-activator/scripts/cron/payback-activate.sh
```

The user running cron must be allowed to use Docker (member of the `docker` group). Self-checks without network: `sh scripts/cron/retry.test.sh` and `sh scripts/cron/send_telegram.test.sh`.

### Risk of an account ban

This tool only gets past Cloudflare's bot check at login. PayBack still sees what the account does: many coupon activations in a row, at regular times. Automated access is probably against PayBack's terms, and PayBack can lock the account at any time. The activator lowers the footprint where it can (persistent profile instead of a new login each run, a random 0.5–1.5 s pause between clicks, a random start time in cron, at most 4 attempts per scheduled run), but it cannot rule out a ban. Use it at your own risk.

### Telegram notifications

Optional — skipped silently when `TELEGRAM_BOT_TOKEN` / `TELEGRAM_CHAT_ID` are unset. The activator itself sends only one message: a prompt to solve the Turnstile checkbox manually in the browser window. Result and error notifications are the job of whatever schedules the run (e.g. a cron wrapper that counts the `Coupon N aktiviert` log lines). After every notification the bot also deletes any messages sent to it from chat IDs other than `TELEGRAM_CHAT_ID`.

### Debugging

Use IDE breakpoints. `npm run activatePaybackCoupons:debug` (Playwright Inspector) is **incompatible with Patchright**: the Inspector's CDP usage conflicts with Patchright's CDP patch.

### Bot detection & CAPTCHA handling

PayBack's login is gated by a Cloudflare Turnstile widget. The browser runs via [`patchright`](https://www.npmjs.com/package/patchright), an undetected Playwright fork that closes the CDP automation leak Cloudflare uses to flag bots — this makes Cloudflare score the session as trustworthy and **auto-issue the Turnstile token**, no challenge-solving needed. If a token isn't auto-issued, the script gives the widget a few seconds to render and then clicks the checkbox (up to 3 attempts) as a fallback. If that also fails, you get a Telegram notice (when configured) and 2 minutes to solve the widget manually in the open browser window; if no token appears, the run throws.

The Chrome profile is persistent (`~/.payback-coupons-activator/chrome-profile`), so Cloudflare trust and a still-valid PayBack session carry over between runs; login is skipped when the session is active. Delete that directory only if the profile gets corrupted.

## Development

```sh
npm run check:oxlint     # lint
npm run check:prettier   # format check
npm run lint:oxlint      # lint + autofix
npm run lint:prettier    # format write
npm run smoke            # smoke tests in src/__smoke__/ (browser fixture stealth check)
npm run smoke:headed
```

Smoke tests are not part of the regular run. The stealth test visits `bot.sannysoft.com` and needs network access. Failed runs leave a screenshot (`failure.png`) and a Playwright trace in `test-results/` and an HTML report in `playwright-report/`.

Husky runs `lint-staged` on commit and `commitlint` on the message, so commits must follow [Conventional Commits](https://www.conventionalcommits.org/). The GitHub Actions workflow (`.github/workflows/playwright.yml`) runs Oxlint and Prettier on pushes and pull requests to `main`; it does not run the coupon activation or the smoke tests.

## Contributing

[Pull-Request](https://github.com/alex-messer/payback-coupons-activator/pulls) are welcome.

For major changes, please open an [Issue](https://github.com/alex-messer/payback-coupons-activator/issues) first to discuss what you would like to change.

## Fork

- [KirDe](https://github.com/KirDE/payback-coupon-activator-userjs) for Browser usage with [tampermonkey](https://www.tampermonkey.net/) or Greasemonkey.

## License

[The Unlicense](https://choosealicense.com/licenses/unlicense/)
