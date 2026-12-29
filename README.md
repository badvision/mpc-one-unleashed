# MPC One Unleashed

Custom firmware for the Akai **MPC One (Gen1, RK3288, MPC OS 3.x)** that adds Wi-Fi, Bluetooth
MIDI, root SSH, and a web admin interface on top of the stock OEM update image.

## About / verified status

- **Wi-Fi — verified working.** USB dongle (Edimax EW-7811Un / RTL8188CUS) auto-connects at boot
  via ConnMan; tested on hardware (DHCP, internet, SSH over Wi-Fi). Credential can be baked into
  the image or overridden from the SD card (`/media/MPC-SD/wifi.conf`).
- **Bluetooth MIDI — experimental.** Kernel patched for `CONFIG_BT_HCIBTUSB` so a CSR8510-class
  USB dongle works; BlueZ exposes BT-MIDI as ALSA sequencer ports. Not yet device-tested end to end.
- **Admin interface — working.** HTTP server on port **8443** (`/opt/mpc-addins/admin/mpc-admin`):
  BT scan/pair/unpair, ALSA seq client list, journal tail, reboot, and service toggles
  (ssh, webserver, network-midi, script-runner, eth/usb mux).
- **Root SSH — working.** `sshd` enabled in the image; `root@<ip>` with a build-time password.
- **VST2 — official, no patch.** MPC OS 3.10.1+ loads third-party VST2 from a `VST2 Plugins/` folder.

Custom MPC One (Gen1, RK3288, MPC OS 3.x) firmware: Bluetooth MIDI in, Wi-Fi via USB dongle,
OEM-update tracking, VST2 via official support, root SSH, and an admin web page.

## Goals

1. **Bluetooth MIDI** over a USB BT dongle (CSR8510 A10 class) — kernel rebuild, option 2.
2. **Wi-Fi** over a USB dongle (Edimax EW-7811Un, RTL8188CUS) — rootfs-only, managed by ConnMan.
3. **Stay on OEM releases** — track Akai's Gen1 firmware drops, rebase the patch on each.
4. **VST2** — no patch needed: MPC OS 3.10.1+ supports third-party VST2 natively
   (Preferences › Enhancements › External Plugin Support, `VST2 Plugins/` folder on any drive).
   See https://github.com/open-mpc/mpc-vst-plugins for the catalog/Plugin Manager.

## Verified facts (from inMusic's az0x-open-source, branch mpc-g1/3.10, fetched 2026-12-19)

- Kernel 6.18.44-az01: `CONFIG_BT=y`, `BT_HIDP=y`, `BT_HCIUART=m`, `BT_HCIUART_BCM=y`, `RFKILL=y`.
- **No `CONFIG_BT_HCIBTUSB`** → USB dongles need the kernel patch in `patches/`.
- **No `CONFIG_USB_ACM`** → ESP32 CDC-serial bridges also need a rebuild.
- MPC One board file `rk3288-az01-acva.dtsi` disables `&bcm` (BCM43438), `&uart0`, `&sdio0`: no BT/WiFi chip on board.
- Image ships bluez5 5.72 + connman + dbus; `SND_SEQUENCER=y`, `SND_USB_AUDIO=y` → BlueZ MIDI shows up as ALSA seq ports.
- CSR8510 A10 needs no external firmware file (firmware lives in the chip).
- Firmware image pipeline: TheKikGen `mpcimg2` (MPC-LiveXplore `imgmaker/`): `-r` extracts rootfs, `-m` rebuilds;
  kernel partition is separate (check `mpcimg2 -i` output on first run).
- Repack template: https://github.com/WillCMcC/mpcaudio (MPC One 3.9.1 Gen1 add-in + image builder).

## Layout

- `patches/bt-usb-defconfig.patch` — add `CONFIG_BT_HCIBTUSB=y` to `arch/arm/configs/az01_defconfig`.
- `scripts/track-oem.sh` — poll Akai's Gen1 firmware page-data (Gatsby SPA); record new image URL in `pins/oem.txt`.
- `scripts/build-kernel.sh` — fetch az0x kernel source, apply patch, cross-build zImage (armhf).
- `scripts/build-firmware.sh` — official image → rootfs extract → install add-ins → repack.
- `addin/bt-midi/` — systemd unit + pairing script; BlueZ exposes BT-MIDI as ALSA seq ports.
- `addin/connman-run.service` — foreground connmand (packaged unit exits spuriously); rfkill unblock; ordered before `acvs.service`.
- `addin/wifi-sd.service` — oneshot: `/media/MPC-SD/wifi.conf` (`SSID=`/`PSK=`) → `/var/lib/connman/wifi.config` at boot.
- `addin/admin/mpc-admin.c` — HTTP admin page on :8443 (BT scan/pair, ALSA seq list, journal, reboot, service toggles).
- `wifi.conf` (gitignored) — `SSID=`/`PSK=` baked into the image's ConnMan config.

## Wi-Fi (ConnMan)

- Provisioning is ConnMan's official `*.config` format in `/var/lib/connman/wifi.config`
  (`[global]` + `[service_wifi]` with `Type = wifi`, `Name`, `Security = psk`, `Passphrase`).
  ConnMan watches it, matches the scanned SSID, auto-connects, and reaches `State="online"`.
- The MPC UI talks to `net.connman` over D-Bus; on MPC One Gen1 the Preferences UI only shows the
  Ethernet tab, but the Activations tab and the network stack see the Wi-Fi connection.
- SD-card override: put `wifi.conf` on the MPC-SD stick to rewrite the credential at boot.

## Remote Screen (MPC OS 3.10.1+)

- TCP port **7447**, protocol v2 ("RSCR"). Auth: PBKDF2-SHA256(password, "remote-screen/v1", 10000)
  + HMAC challenge. Frames are rect updates (RAW/LZ4/ZSTD/SOLID/JPEG), 1280×800.
- Client: `work/rscreen.py` (from sd88me/mpc-virtual-controller). Quick capture:
  `python3 -c "import sys;sys.path.insert(0,'work');from rscreen import RemoteScreen;c=RemoteScreen('192.168.6.247','<pw>');c.start();import time;time.sleep(4);c.frame.save('/tmp/mpc-remote.png');c.stop()"`

## Build (Linux box, armhf cross toolchain, or Docker)

```sh
scripts/track-oem.sh            # pins latest Gen1 image
scripts/build-kernel.sh         # patched zImage
scripts/build-firmware.sh       # repacked update image
# copy image to FAT32 stick: Menu › Preferences › Info › Update › USB Drive Update
```

Docker (no host toolchain needed):

```sh
docker build -t mpc-one-build .
docker run --rm --privileged -v "$PWD:/w" mpc-one-build \
  sh -c 'cd /w; MPCIMG2=/w/out/mpcimg2 sh scripts/build-firmware.sh'
```

## Flashing the firmware

1. Copy `out/MPC-<ver>-bt-update.img` to a **FAT32 SD card** (the only `.img` on the card; the
   updater picks it automatically and the filename must carry the canonical version).
2. On the MPC: **Preferences › About › SD Card Update** (the SD-card update entry on the About
   page). The device reboots into the updater and flashes.

:::warning Back up first
Back up any important **projects, settings, and presets** before flashing — a bad flash can leave
the device non-bootable, and the recovery path below restores the factory image, not your data.
:::

### Recovery if it won't boot

If the device becomes non-bootable, do the **three-finger salute**: hold **Full Level**, **Browse**,
and **C/G**, then (still holding them) press the **power** button. If it still doesn't indicate
update mode, unplug the device, plug it back in, and try again. The three-button combo is
device-specific — refer to InMusic's documentation for other models. Once in update mode, use the
**MPC Firmware tool** to load the factory OEM firmware image. This restores the stock OS; your
add-ins and Wi-Fi config are gone until you reflash.

## Why there are no binaries

The update image is **built from Akai's own OEM firmware**, not redistributed here. Two reasons:

1. **Licensing.** The rootfs, kernel source, and `MPC` binary come from inMusic's open-source drop
   (`inmusic-software/az0x-open-source`, branch `mpc-g1/3.10`) and the OEM `.img` from Akai's
   firmware page. Repacking them into a new image keeps those terms; shipping a prebuilt binary
   would mean re-licensing someone else's blob.
2. **Reproducibility.** The image is a deterministic function of (OEM pin + this repo). Building it
   yourself guarantees the result matches the source you can read, and lets you rebase on a new OEM
   release in one command (`track-oem.sh` → `build-kernel.sh` → `build-firmware.sh`).

Build it with the Docker one-liner below; the only artifact you download from Akai is the OEM image
that `track-oem.sh` pins.

## Rebase on OEM update

`track-oem.sh` flags a new image; rerun `build-kernel.sh` + `build-firmware.sh` against the new pin.
The patch is one defconfig line, so rebase cost is ~zero; the add-ins are rootfs-only and survive kernel swaps.
