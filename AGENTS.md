# AGENTS.md

## Display / DRM

The MT6785 rosemary board now boots MediaTek DRM (`mediatek-drm`, `DSI-1`,
1080x2400@60) and phoc uses the stable udev symlink `/dev/dri/mediatek-card`
(see `tools/display-drm/`). Keep `clk_ignore_unused`, `pd_ignore_unused`, and
`regulator_ignore_unused` on the kernel command line until the display power
domains and clocks are fully handed over.

Reference MediaTek DRM commit:
https://github.com/sysretq0/advan-x1-linux/commit/1b857e6b018c28125b242205c670c8f2cd0d09d5

## Build note

The `dtbs` target currently fails on the unrelated `mt6785-xiaomi-begonia-*`
device trees (`dither0_out` not found). Build `Image modules` and the rosemary
DTB separately when validating changes.

## Charge control

`poco-charge-limit` (`tools/charge-limit/`) stops charging at 88 % by writing
`inhibit-charge` to the MT6360 `charge_behaviour`, resumes at 40 % with `auto`,
and reads capacity from `mt6359_fg`. Do not source the percentage from the
voltage-only `fuel-gauge` supply.
