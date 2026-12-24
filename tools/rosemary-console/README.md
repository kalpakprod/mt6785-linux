# POCO M5s (rosemary) TTY1 console, power key and shell dashboard

This directory packages the non-desktop (phosh-free) console setup used on the
POCO M5s mainline Debian install:

* **Landscape TTY1, medium text** — `CONFIG_FRAMEBUFFER_CONSOLE_ROTATION=y`
  and `fbcon-rotate.service` set `rotate_all=1` and load
  `Lat15-Terminus24x12.psf.gz` before `getty@tty1` starts, giving a 200x45
  console.  `console-setup` keeps `FONTFACE="Terminus"` / `FONTSIZE="12x24"`.
  The kernel must be booted with `clk_ignore_unused pd_ignore_unused
  regulator_ignore_unused` and the display running with DRM (see
  `tools/display-drm`).  The boot image on `boot_b` must contain an
  **Image.gz** (a raw `Image` fails to boot via LK).
* **Auto-login + fastfetch** — `getty-tty1-autologin.conf` logs in `root` on
  TTY1, and the `bashrc-tty1-fastfetch` block runs `fastfetch` once per login
  when stdout is `/dev/tty1`.
* **Power button = screen blank/wake** — `99-powerkey.conf` tells logind to
  ignore short presses (long press still powers off).  `power-key.service` runs
  `power-key`, which reads the `mtk-pmic-keys` evdev node (`KEY_POWER`),
  toggles `bl_power` between 0 and 4, calls `idle-power --once` (so the CPUs are
  clamped to their lowest OPP while the panel is dark), and on wake redraws
  `fastfetch` + prompt on TTY1 when an interactive shell is in the foreground.
  No suspend is used.
* **`hp-status`** — one-shot text summary: `fastfetch`, thermal zones,
  `mt6359_fg` fuel gauge, `mt6360-chg.2.auto` charger and `nmcli` device state.
* **`hp-menu`** (`menu` symlink) — full-screen Python curses UI:
  * main menu (10 items) shows live WiFi / mobile data radio ON/OFF badges and
    what each is connected to (SSID/operator, IP, signal, default route);
  * WiFi screen: status summary, radio on/off, scan + masked password prompt +
    connect (or manual SSID), disconnect; scan list supports PageUp/PageDown;
  * mobile data screen: status summary and two distinct actions —
    1. turn the WWAN radio/modem off/on (`nmcli radio wwan on|off`), or
    2. turn mobile data off while keeping the radio registered/ON
       (`nmcli device disconnect wwan1at0`, and reconnect with
       `nmcli device connect wwan1at0`; the label switches to "Hidupkan data
       seluler (radio tetap ON, sambungkan)" when data is disconnected);
  * monitor screen: live `fastfetch` / `hp-status` refreshed every 2 s with
    `live_monitor`; exit with `q`, `Esc`, or `Ctrl+C`;
  * battery screen: live capacity bar, mV/mA/W, coulomb counter, charger state,
    battery and CPU temperature;
  * Sistem & Diagnostik: info sistem (CPU freq/governor, memori, thermal, disk,
    baterai, jaringan), `dmesg`, `journalctl -b`, ping test, and info jaringan
    (IP, route, nmcli, Tailscale, DNS). Output opens in a scrollable viewer with
    PageUp/PageDown, Up/Down, Home/End, `r` reload, `q`/`Esc` back;
  * Matikan Layar: writes `bl_power=4` and calls `idle-power --once`; press the
    power button to wake and return to the menu;
  * Mode Pesawat: turns WiFi + WWAN radios off/on together with confirmation;
  * reboot / shutdown with confirmation, and exit back to fastfetch + prompt.
  * Dialogs clear their interior before drawing so background text does not
    bleed through; main menu navigation supports arrows, PageUp/PageDown and
    digit shortcuts (`1`-`9`, `0`), with `r` refresh and `q` exit.

## Install on the phone

```sh
install -Dm755 tools/rosemary-console/power-key /usr/local/sbin/power-key
install -Dm644 tools/rosemary-console/power-key.service /etc/systemd/system/power-key.service
install -Dm644 tools/rosemary-console/99-powerkey.conf /etc/systemd/logind.conf.d/99-powerkey.conf

install -Dm644 tools/rosemary-console/fbcon-rotate.service /etc/systemd/system/fbcon-rotate.service
install -Dm644 tools/rosemary-console/console-setup /etc/default/console-setup

install -Dm644 tools/rosemary-console/getty-tty1-autologin.conf \
  /etc/systemd/system/getty@tty1.service.d/autologin.conf
cat tools/rosemary-console/bashrc-tty1-fastfetch >> /root/.bashrc

install -Dm755 tools/rosemary-console/hp-status /usr/local/bin/hp-status
install -Dm755 tools/rosemary-console/hp-menu /usr/local/bin/hp-menu
ln -sf /usr/local/bin/hp-menu /usr/local/bin/menu

systemctl daemon-reload
systemctl enable --now fbcon-rotate.service power-key.service
systemctl restart systemd-logind getty@tty1
```

Requirements: `python3`, `network-manager` (`nmcli`), `modemmanager` (`mmcli`),
`fastfetch`, `procps`, `util-linux` (`dmesg`), `systemd` (`journalctl`),
`iproute2` (`ip`), `iputils-ping` (`ping`), console fonts (`console-setup` /
`kbd`), and `tools/idle-power/idle-power` at `/usr/local/sbin/idle-power`.
`tailscale` is optional (only used by the network info viewer).
`hp-menu` assumes the WiFi interface is `wlan0` and the modem/wwan interfaces
are `wwan1at0` (AT/NM device) and `wwan0` (net).

## Test

```sh
hp-menu --dump          # print gathered WiFi/WWAN/routes/power state
menu                    # full-screen UI; q exits back to the TTY1 prompt
journalctl -u power-key -f
```

Inside `menu`: arrows or PageUp/PageDown select, Enter/digits open, `r`
refreshes and `q` exits. In the monitor, press `q`/`Esc`/`Ctrl+C` to return to
the menu. In the diagnostics log/info viewer, PageUp/PageDown scroll a page,
Up/Down scroll a line, Home/End jump to top/bottom, `r` reloads and `q`/`Esc`
returns. Confirm popups accept `y`/`n` (or `Esc`/`q` to cancel).

Press the power button once to blank the panel and again to wake it; the wake
path logs `power-key: fastfetch refreshed on tty1` (or skips refresh when the
foreground task is not a shell, e.g. while `menu` is open).
