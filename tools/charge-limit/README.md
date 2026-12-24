# POCO M5s charge limiter

Userspace limiter for the MT6360 charger on rosemary (`mt6360-chg.2.auto`):

* stop charging at **88 %** (`capacity >= 88` -> write `inhibit-charge` to
  `charge_behaviour`)
* resume charging at **40 %** (`capacity <= 40` -> write `auto`)
* between 40 % and 88 % keep the last state, stored in
  `/var/lib/poco-charge-limit/state`, so the charger does not cycle on one
  threshold and a reboot keeps the hysteresis
* the battery percentage comes from `mt6359_fg` (the MT6359 fuel gauge with a
  live OCV rest anchor), never from the voltage-only `fuel-gauge` stand-in.
* it also programs the MT6360 charge parameters on every pass: the chip powers
  up at ICHG 500 mA / CV 4.35 V (slow charging), while the vendor tree for this
  phone uses **2 A** charge current, **4.30 V** CV and a **2 A** input limit.
  The 4.30 V CV is the hard backstop for 88 %: the OCV table puts 4.30 V at
  ~88 % (4.3164 V = 90 %, 4.2565 V = 85 %). A 4.45 V CV let the pack reach
  98 % because the gauge counter under-counted during charge and only
  re-anchored at rest. Those writes are skipped when the
  value already matches; the charger's MIVR loop protects weak USB sources.

## Install on the phone

```sh
install -Dm755 tools/charge-limit/poco-charge-limit /usr/local/sbin/poco-charge-limit
install -Dm644 tools/charge-limit/poco-charge-limit.service /etc/systemd/system/poco-charge-limit.service
systemctl daemon-reload
systemctl enable --now poco-charge-limit.service
```

Thresholds can be overridden in `/etc/poco-charge-limit.conf`:

```sh
HIGH=88
LOW=40
ICHG=2000000    # charge current, uA
CV=4300000      # charge voltage, uV
AICR=2000000    # input current limit, uA
```

## Test

`tests/run-tests.sh` runs the script with `--once` against a fake
`/sys/class/power_supply` and checks the 88/40 hysteresis, the gauge supply
choice and the bracketed kernel `charge_behaviour` format.
