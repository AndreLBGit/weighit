# WeighIt Kiosk Setup — Merged Guide (x86 Ubuntu + ARM PineTab2)

One guide for converting any tablet into a WeighIt food-pantry kiosk. Covers both
platforms built so far. Read the "Platform differences" table first, then follow the
path for your hardware. The traps that cost real time are flagged **GOTCHA**.

Builds documented:
- **Getac F110 G2** — x86 (Broadwell i5), Ubuntu 24.04, GNOME/GDM, miniforge. (Jun 2026)
- **PineTab2** — ARM, Arch-based, XFCE/LightDM, miniconda. (Nov 2025)

---

## Platform differences (translate these when porting)

| Thing            | Getac (x86 Ubuntu)        | PineTab2 (ARM Arch)       |
|------------------|---------------------------|---------------------------|
| User             | `slfp`                    | `alarm`                   |
| Hostname         | `slfp-F110G2`             | `scale` (→ `scale.local`) |
| Repo path        | `~/code/weighit`          | `~/weighit`               |
| Conda            | `miniforge3`              | `miniconda3`              |
| Conda env        | `weighit`                 | `foodlog`                 |
| Package manager  | `apt`                     | `pacman`                  |
| Display manager  | GDM (`/etc/gdm3/custom.conf`) | LightDM (`/etc/lightdm/lightdm.conf`) |
| Desktop          | GNOME (Wayland)           | XFCE (X11)                |
| Kiosk browser    | **Chromium (.deb only!)** | **Firefox**               |

The single most important row is the browser. See GOTCHA 1.

---

## The install order that works

1. Write Ubuntu/distro USB (Rufus on Windows, or Startup Disk Creator).
2. **Boot the USB:** on a Windows tablet, the painless route is
   Settings → System → Recovery → Advanced startup → Use a device.
   Avoids POST-key guessing *and* the keyboard-vs-USB-stick port conflict.
3. Install: "Erase disk", whole disk, enable autologin if offered.
4. **Before wiping anything**, in the live session confirm: touchscreen works,
   and `lsusb` sees the scale.

---

## GOTCHA 1 — Browser choice is platform-specific and opposite per platform

**x86 Ubuntu (Getac): DO NOT use snap Chromium.**
Snap Chromium processes run under confinement and **cannot be killed by your own
user** — `pkill` returns "Permission denied" even with `-9`. This silently breaks
the in-app shutdown button: tapping Close Application leaves Chromium up, and only
Alt+F4 closes it — useless on a keyboard-less kiosk.

Fix — replace snap with the .deb:
```bash
sudo snap remove chromium
sudo add-apt-repository ppa:xtradeb/apps -y
sudo apt update && sudo apt install -y chromium
which chromium   # must be /usr/bin/chromium, NOT /snap/bin/chromium
```
Now Chromium is a normal, killable process and the shutdown button works.

**ARM PineTab2: use Firefox.** Chromium is heavy on ARM and has GPU issues there.
No snap problem on Arch, so Firefox kiosk is the clean choice.

**GOTCHA 1b — Chromium keyring prompt.** The .deb Chromium prompts to unlock the
login keyring on launch (autologin never unlocks it). Add `--password-store=basic`
to the chromium flags in the launcher.

**GOTCHA 1c — don't kill the wrong browser.** If you use Firefox as the kiosk on a
machine where you *also* browse in Firefox, the shutdown `pkill firefox` kills your
other windows too. Keep the kiosk browser distinct from your dev browser. (On the
Getac: Chromium = kiosk, Firefox = dev/reading. Shutdown kills only chromium.)

---

## GOTCHA 2 — The scale: two independent problems

### 2a. Wrong USB IDs hardcoded in the code
The repo shipped with `0x1018:0x1006` (a *different* Dymo model from an older build).
The Getac's scale is a **Dymo S250 = `0x0922:0x8009`**. Different scale = different ID.

- Check the real ID: `lsusb | grep -i dymo`
- Fix the IDs in **both** `test_scale.py` **and** `src/weigh/` wherever
  `VENDOR_ID` / `PRODUCT_ID` / `idVendor` appear.

### 2b. Permissions — and which udev rule depends on the hidapi backend
"scale not found" / "open failed" is almost always permissions, not hardware
(confirm the device is present first with `lsusb`).

**Diagnostic that nails which rule you need:**
```bash
python -c "import hid; print([d['path'] for d in hid.enumerate(0x0922,0x8009)])"
```
- Path looks like `b'1-2.4:1.0'` → **libusb backend** → use a **USB-subsystem** rule
- Path looks like `b'/dev/hidraw6'` → **hidraw backend** → use a **hidraw** rule

USB-subsystem rule (what the Getac needed):
```bash
echo 'SUBSYSTEM=="usb", ATTRS{idVendor}=="0922", ATTRS{idProduct}=="8009", MODE="0660", GROUP="plugdev"' \
  | sudo tee /etc/udev/rules.d/61-dymo-usb.rules
sudo udevadm control --reload-rules && sudo udevadm trigger
```
Then **unplug/replug** the scale. Add your user to `plugdev`
(`sudo usermod -aG plugdev $USER`) — takes effect on next login/reboot.
Verify access landed: `ls -l /dev/hidraw*` (the scale's node should be group `plugdev`,
`crw-rw----`). `groups | grep plugdev` must list it in your *active* session.

---

## GOTCHA 3 — Email secrets (.streamlit/secrets.toml)

- The file is **gitignored**, so it does NOT arrive with a fresh clone. Copy from
  `secrets.toml.example` and fill in real values.
- Gmail requires an **App Password** (myaccount.google.com/apppasswords), not the
  account password. Needs 2FA on the account. Google shows the 16-char value **once** —
  save it immediately.
- **535 BadCredentials trap:** Streamlit reads secrets relative to the launch dir AND
  from `~/.streamlit/`. A stale/misplaced copy in the wrong location silently shadows
  the right one. If the *same* file works on machine A but 535s on machine B, you are
  reading the wrong file on B. Verify which file the running app actually loads.
- Pull a known-good file from another machine:
  ```bash
  scp alarm@scale.local:~/weighit/.streamlit/secrets.toml ~/code/weighit/.streamlit/secrets.toml
  ```
  (`.local` needs avahi running on both ends.)

---

## Database

Defaults to `~/weighit/weigh.db` regardless of repo location — good, it survives a
repo wipe. The directory must exist or SQLite throws "unable to open database file":
```bash
mkdir -p ~/weighit
```
Override location with the `WEIGHIT_DB_PATH` env var if needed. Schema auto-initializes
on first run; no manual migrate needed for a fresh DB.

---

## Kiosk hygiene — disable lock / blank / sleep

GNOME (Getac):
```bash
gsettings set org.gnome.desktop.screensaver lock-enabled false
gsettings set org.gnome.desktop.session idle-delay 0
gsettings set org.gnome.desktop.screensaver idle-activation-enabled false
gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type 'nothing'
gsettings set org.gnome.settings-daemon.plugins.power sleep-inactive-battery-type 'nothing'
```
XFCE (PineTab2):
```bash
xset s off; xset -dpms; xset s noblank
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/blank-on-ac -s 0
xfconf-query -c xfce4-power-manager -p /xfce4-power-manager/dpms-on-ac-off -s 0
```

Autologin:
- GDM: `/etc/gdm3/custom.conf` → `[daemon]` → `AutomaticLoginEnable=true`, `AutomaticLogin=<user>`
- LightDM: `/etc/lightdm/lightdm.conf` → `[Seat:*]` → `autologin-user=<user>`, `autologin-session=xfce`

---

## Display orientation

Settings → Displays → Orientation. On Wayland the touch matrix rotates with the display
automatically. For a fixed mount, **lock** orientation (don't auto-rotate) so volunteers
can't accidentally flip it. (Accelerometer auto-rotate is available via
`iio-sensor-proxy` + `monitor-sensor`, but you usually want it OFF for a mounted kiosk.)

---

## Two launcher models

**Desktop-icon launcher** (what the Getac uses): a `.desktop` file calls `launch.sh`,
which starts Streamlit then the kiosk browser. Simple, tap-to-start. Does NOT auto-recover
on crash.

**systemd user service** (better for production): auto-restarts on crash/power-cycle.
```ini
# ~/.config/systemd/user/weighit-kiosk.service
[Unit]
Description=WeighIt Food Pantry Kiosk
After=graphical-session.target
Wants=network-online.target

[Service]
Type=simple
Environment="PYTHONPATH=%h/code/weighit/src"
ExecStart=%h/code/weighit/launch.sh
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
```
```bash
systemctl --user daemon-reload
systemctl --user enable --now weighit-kiosk
loginctl enable-linger $USER   # run before/without interactive login
```
Recommendation: use the systemd service for the real deployment; keep the desktop icon
for manual testing.

---

## Clean shutdown button (the saga, distilled)

The in-app "Close Application" button must kill the *kiosk browser* then itself. The
ONLY reason this is hard is GOTCHA 1 (snap confinement). With non-snap Chromium it's
straightforward — kill chromium, confirm it's gone, then stop Streamlit:
```python
import subprocess
subprocess.run(["pkill", "-9", "-f", "chromium"])
for _ in range(40):
    if subprocess.run(["pgrep","-f","chromium"], stdout=subprocess.DEVNULL).returncode != 0:
        break
    time.sleep(0.1)
os.kill(os.getpid(), signal.SIGTERM)
```
Verify clean: after tapping, `pgrep -af chromium` and `pgrep -af "streamlit run"` both empty.
**Always test from a clean boot** — un-killable snap ghosts from earlier tries pollute the test.

---

## Maintenance

```bash
journalctl --user -u weighit-kiosk -f      # logs (systemd model)
systemctl --user restart weighit-kiosk     # restart
cd ~/code/weighit && git pull && systemctl --user restart weighit-kiosk   # update
```

---

## TODO — the script that makes tablet #3 trivial

Write `configure_kiosk.sh` that is **parameterized** (header vars like
`KIOSK_USER`/`WEIGHIT_DIR`/`CONDA_ENV`/`BROWSER`) and **branches on platform**:
- x86 Ubuntu: remove snap chromium → install .deb chromium; USB-subsystem udev rule;
  gsettings lock/blank disables; GDM autologin.
- ARM Arch: Firefox; pacman deps; xfconf blank disables; LightDM autologin.
Fold in: udev rule, the scale-ID check, secrets reminder, systemd service install.
Then the next build is ~15 minutes instead of a day.
