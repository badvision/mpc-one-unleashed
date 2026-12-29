#!/bin/sh
# Power on and pair/trust a BT-MIDI device; BlueZ 5.72 then exposes it as ALSA seq ports.
# Usage: pair.sh [MAC]  — without MAC, trusts any device already paired.
set -eu
MAC=${1:-}
bluetoothctl power on
if [ -n "$MAC" ]; then
  bluetoothctl pair "$MAC"
  bluetoothctl trust "$MAC"
fi
# MIDI ports appear under /snd/seq as soon as a MIDI-profile device connects.
exit 0