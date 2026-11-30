#!/bin/sh
set -eu

card=XIAOMIMONDRIAN
test "$(cat "/proc/asound/$card/id")" = "$card"

while IFS='|' read -r control value; do
    amixer -c "$card" -q cset "name=$control" "$value"
done <<'CONTROLS'
ADC1_MIXER Switch|1
ADC1 Switch|1
TX0 MODE|ADC_NORMAL
ADC1 Volume|8
ADC4_MIXER Switch|0
ADC4 Switch|0
TX DEC0 MUX|SWR_MIC
TX SMIC MUX0|SWR_MIC0
TX_AIF1_CAP Mixer DEC0|1
TX_DEC0 Volume|84
TX SMIC MUX1|ZERO
TX_AIF1_CAP Mixer DEC1|0
MultiMedia2 Mixer TX_CODEC_DMA_TX_3|1
CONTROLS
