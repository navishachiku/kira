#!/usr/bin/env bash
# 在 iPhone Duo 模拟器里按姿态截取主要页面（示例数据见 integration_test/duo_capture_app.dart）。
# 用法：duo_capture.sh <Runner.app> <输出目录>；需要 HINGE_DEVICE 与 hinge 命令。
set -euo pipefail

APP=$1
OUT=$2
BUNDLE_ID=io.github.caolib.kira
CONTROL="http://127.0.0.1:${DUO_PORT:-47127}"
SCENES=(home search ranking detail profile settings dialog reader-scroll reader reader-toolbar)
: "${HINGE_DEVICE:?HINGE_DEVICE is required}"
mkdir -p "$OUT"

state() { curl --silent --show-error --fail --max-time 10 "$CONTROL/__state"; }

# 折叠角度 / 设备方向 / 期望：屏宽 宽高关系 半折 竖排侧
# 内屏的自然方向与外屏差 90°：设备竖持时内屏是横向。
pose() {
  local name=$1 fold=$2 orientation=$3 expected=$4 actual=""
  echo "::group::pose $name"
  hinge orient "$orientation"
  hinge "$fold" --wait
  for _ in $(seq 30); do
    actual=$(state | jq -r '"\(.viewSize) \(.halfOpened) \(.barEdge)"' || true)
    [[ "$actual" == "$expected" ]] && break
    sleep 0.5
  done
  state | tee "$OUT/$name.json"
  echo
  hinge posture
  echo "::endgroup::"
  if [[ "$actual" != "$expected" ]]; then
    echo "::error::$name: expected [$expected], app reports [$actual]"
    MISMATCH=1
  fi
}

shoot() {
  local name=$1 scene
  # 先截切换姿态后未重新导航的页面，确认状态保留。
  sleep 1
  hinge screenshot "$OUT/$name-0-after-fold.png"
  for scene in "${SCENES[@]}"; do
    curl --silent --show-error --fail --max-time 20 "$CONTROL/__scene?name=$scene"
    sleep 1.5
    hinge screenshot "$OUT/$name-$scene.png"
  done
  echo
}

MISMATCH=0
xcrun simctl install "$HINGE_DEVICE" "$APP"
xcrun simctl launch "$HINGE_DEVICE" "$BUNDLE_ID"
for _ in $(seq 60); do
  state > /dev/null 2>&1 && break
  sleep 1
done
state
sleep 3

pose closed-portrait close portrait 'Size(466.0, 678.0) false right'
curl --silent --fail --max-time 20 "$CONTROL/__scene?name=detail"
shoot closed-portrait
pose closed-landscape close landscape-left 'Size(678.0, 466.0) false left'
shoot closed-landscape
pose book half portrait 'Size(951.0, 669.0) true right'
shoot book
pose open-landscape open portrait 'Size(951.0, 669.0) false right'
shoot open-landscape
pose open-portrait open landscape-left 'Size(669.0, 951.0) false null'
shoot open-portrait

echo "captured $(find "$OUT" -name '*.png' | wc -l) screenshots"
exit "$MISMATCH"
