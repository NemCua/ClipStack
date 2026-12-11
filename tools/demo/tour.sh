#!/bin/bash
# Ghép video tổng quan từ các video đã dựng: assets/demo/tour.mp4
# Mỗi dòng: id  giây-bắt-đầu  độ-dài   (đoạn hay nhất của từng video)
set -e
cd "$(dirname "$0")/../.."
[[ -f assets/demo/intro.mp4 ]] || ./tools/demo/render.sh intro
SEGS="intro 0 3
setup 0.6 5.4
history 3.4 3.5
history 7.6 3.2
translate 3.4 3.5
ocr 3.4 5
qr 3.4 4.5
color 3.4 3.5
notes 3.4 4
eject 3.4 4.5
move 3.4 3.5
monitor 3.4 9.2
timer 3.4 4
quit 3.4 4
finder-menu 0.6 3.2
finder-menu 4.4 3.4
finder-menu 11.0 2.8
finder-tweaks 0.6 7
dock 0.6 8
switcher 0.8 6.5
drive 0.4 9.8
snippets 0.6 6.6"
args=(); filt=""; n=0
while read id ss len; do
  args+=(-ss "$ss" -t "$len" -i "assets/demo/$id.mp4")
  out=$(echo "$len - 0.25" | bc)
  filt+="[$n:v]setpts=PTS-STARTPTS,fade=t=in:st=0:d=0.25,fade=t=out:st=$out:d=0.25[v$n];"
  n=$((n+1))
done <<< "$SEGS"
for ((i=0;i<n;i++)); do filt+="[v$i]"; done
filt+="concat=n=$n:v=1:a=0[out]"
JOBS=${JOBS:-$(( $(sysctl -n hw.ncpu) * 7 / 10 ))}
nice -n 10 ffmpeg -y -loglevel error "${args[@]}" -filter_complex "$filt" -map "[out]" -threads "$JOBS" \
  -c:v libx264 -preset slow -crf 22 -pix_fmt yuv420p -movflags +faststart assets/demo/tour.mp4
echo "✓ tour: $(ffprobe -v error -show_entries format=duration -of csv=p=0 assets/demo/tour.mp4 | cut -d. -f1) giây"
