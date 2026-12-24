# POCO M5s idle power saver

The phone used to die after a few hours locked on battery (on 2026-12-22 the
log showed `phosh: Battery is Empty` and `logind: The system will power off
now!` at 20:13, which took the bot/premium server down with it). Two reasons:

* **suspend does not work** — a suspend attempt reaches "Disabling non-boot
  CPUs" and then aborts with `Wakeup pending` (`suspend_stats`: `fail=1`,
  `last_failed_errno=-16`). The wakeup sources that keep firing are
  `wmtFuncCtrl`/`MT662x` (WCN/WiFi), `tcpm-source-psy-mt6360-tcpc.5.auto`,
  `mt6360-chg.2.auto`, `mt6359_fg` and `mt6359-rtc`.
* **the CPUs never idle low-power** — `cpuidle` reports `current_driver=none`
  because `mt6785.dtsi` has no `cpu-idle-states`, and
  `sleep-inactive-battery-type` was `nothing` with `idle-delay=0`, so a locked
  phone stayed fully awake.

`idle-power` does what is left at the software level, on a 30 s tick:

* while the panel is blank (`bl_power == 4`) it clamps every CPU policy's
  `scaling_max_freq` to `cpuinfo_min_freq`, so the SoC runs at its lowest OPP.
  The kernel here offers only `ondemand userspace performance schedutil`, so
  there is no `powersave` governor to pin — clamping the max frequency is the
  equivalent. The original limit is saved in `/var/lib/idle-power/policyN.max`;
* when the panel is lit again it restores the saved `scaling_max_freq`;
* at or below **15 %** on battery it syncs and powers off cleanly, so ext4 is
  not left dirty by a 0 % hard cut.

It never touches WiFi, mobile data or the charger — `poco-charge-limit` owns
the charger and `NetworkManager` owns the radios.

## Install on the phone

```sh
install -Dm755 tools/idle-power/idle-power /usr/local/sbin/idle-power
install -Dm644 tools/idle-power/idle-power.service /etc/systemd/system/idle-power.service
systemctl daemon-reload
systemctl enable --now idle-power.service
```

Optional config in `/etc/idle-power.conf`:

```sh
LOW=15    # clean shutdown threshold, %
```

For the screen to actually go blank on its own (phosh only blanks on idle
timeout), set the session idle delay for the desktop user:

```sh
DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
  sudo -u Java-Deb gsettings set org.gnome.desktop.session idle-delay 90
```

## Test

`tests/run-tests.sh` runs the script with `--once` against a fake panel,
`cpufreq` tree and `/sys/class/power_supply`, with `DO_POWEROFF=0`, and checks
the frequency clamp/restore round trip and the shutdown decision.
