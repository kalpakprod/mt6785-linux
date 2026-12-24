# MediaTek DRM display on POCO M5s (rosemary)

The MT6785 MediaTek DRM/KMS driver drives the S6E8FC0 DSI panel directly
(`mediatek-drm` + `mtk_dsi` + `phy-mtk-mipi-dsi-drv`).  `simpledrm` is only a
boot-time placeholder: `aperture_remove_all_conflicting_devices()` unregisters
it when `mediatek-drm` binds, so the DRM minor of the real KMS device is not
stable (it was `card2` on the first boot).

## Install on the phone

```sh
install -Dm644 tools/display-drm/99-mediatek-drm.rules /etc/udev/rules.d/99-mediatek-drm.rules
install -Dm644 tools/display-drm/phosh-display.conf /etc/systemd/system/phosh.service.d/display.conf
install -Dm644 tools/display-drm/display-modules.conf /etc/modules-load.d/display.conf
udevadm control --reload-rules
systemctl daemon-reload
```

The kernel must have `CONFIG_DRM_MEDIATEK=y` (plus the panel and MIPI-TX PHY
drivers) and the command line keeps `clk_ignore_unused`, `pd_ignore_unused` and
`regulator_ignore_unused` until the display power domains are fully handed
over.

## Check

```sh
ls -l /dev/dri/mediatek-card
cat /sys/class/drm/card*-DSI-1/status
journalctl -b -u phosh.service | grep -E 'mediatek|DSI-1'
dmesg | grep -E 'mediatek-drm|sync_state'
```
