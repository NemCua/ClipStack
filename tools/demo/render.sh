#!/bin/bash
# Dựng video hướng dẫn: ./tools/demo/render.sh            (tất cả)
#                       ./tools/demo/render.sh ocr qr      (chỉ vài cái)
# Xếp hàng, chạy song song tối đa 70% số nhân CPU (đổi bằng JOBS=3 ./tools/demo/render.sh). Ra: assets/demo/<id>.mp4
set -e
cd "$(dirname "$0")/../.."
BIN=build/demo-render
mkdir -p build assets/demo
if [[ ! -x $BIN || -n $(find tools/demo -name '*.swift' -newer $BIN) ]]; then
  echo "Biên dịch khuôn video…"
  swiftc -O -parse-as-library tools/demo/Kit.swift tools/demo/Scenes.swift tools/demo/Scenes2.swift -o $BIN
fi
JOBS=${JOBS:-$(( $(sysctl -n hw.ncpu) * 7 / 10 ))}; (( JOBS < 1 )) && JOBS=1
IDS=${*:-$($BIN --list | grep -v '^intro$')}
echo "Hàng đợi: $(echo $IDS | wc -w | tr -d ' ') video · $JOBS video cùng lúc"
printf '%s\n' $IDS | xargs -P "$JOBS" -I{} nice -n 10 $BIN {} assets/demo/{}.mp4
