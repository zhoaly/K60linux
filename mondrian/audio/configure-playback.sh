#!/bin/sh
set -eu

card=XIAOMIMONDRIAN
test "$(cat "/proc/asound/$card/id")" = "$card"
for amp in Amp0 Amp1; do
    amixer -q -c "$card" cset "name=$amp Profile Set" Music
    amixer -q -c "$card" cset "name=$amp PCM Playback Volume" 192
done
amixer -q -c "$card" cset 'name=TERTIARY_TDM_RX_0 Audio Mixer MultiMedia1' 1
