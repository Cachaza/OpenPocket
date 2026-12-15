#!/bin/bash
set -euo pipefail
file="$1"
ffprobe -v error -select_streams v:0 -count_frames -show_entries stream=codec_name,width,height,pix_fmt,color_range,color_space,color_transfer,color_primaries,avg_frame_rate,duration,bit_rate,nb_frames,nb_read_frames -of default=nw=1 "$file"
ffprobe -v error -select_streams v:0 -show_frames -show_entries frame=best_effort_timestamp_time -of csv=p=0 "$file" | awk -F, '/^[0-9]/ {if(n && $1<=prev) bad++;if(n && $1-prev>gap)gap=$1-prev;prev=$1;n++} END{print "decoded",n,"nonincreasing",bad+0,"max gap",gap; if (!n || bad) exit 1}'
ffmpeg -v error -xerror -i "$file" -map 0:v:0 -fps_mode passthrough -enc_time_base demux -f null -
ffprobe -v error -select_streams v -show_entries packet=dts_time -of csv=p=0 "$file" | awk 'NR>1 && $1<=prev {bad++} {prev=$1} END{print "DTS packets", NR, "nonincreasing",bad+0; if (!NR || bad) exit 1}'
echo "decode OK"
