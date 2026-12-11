#!/bin/zsh
# Đóng gói ClipStack thành file .dmg để gửi người khác: ./package.sh  →  dist/ClipStack-<phiên bản>.dmg
# Không cài gì vào máy này.
#
# Mặc định ký ad-hoc (không lộ tên/email trong chứng chỉ của bạn): máy khác mở lần đầu phải
# "Mở bằng chuột phải" hoặc Cài đặt → Quyền riêng tư & Bảo mật → "Vẫn mở" (xem README).
#
# Có tài khoản Apple Developer (99 USD/năm) thì đặt hai biến sau để ký Developer ID + công chứng (notarize),
# người nhận mở thẳng không bị chặn:
#   DEVELOPER_ID="Developer ID Application: Tên (TEAMID)"
#   NOTARY_PROFILE="tên-hồ-sơ"   # tạo một lần: xcrun notarytool store-credentials tên-hồ-sơ
set -e
cd "$(dirname "$0")"
VERSION=${VERSION:-1.0}

# ký ad-hoc: chứng chỉ Apple Development có tên + email của bạn, không nên gửi kèm
NO_INSTALL=1 SIGN_ID=- ./build.sh
APP=build/ClipStack.app
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"

if [[ -n "$DEVELOPER_ID" ]]; then
  echo "Ký Developer ID…"
  for x in "$APP"/Contents/PlugIns/*.appex; do
    codesign --force --options runtime --timestamp -s "$DEVELOPER_ID" --entitlements build/preview.entitlements "$x"
  done
  # tiện ích Finder kèm trong app: giải nén, ký lại, nén lại
  rm -rf build/fh && mkdir build/fh && ditto -x -k "$APP/Contents/Resources/ClipStackFinder.zip" build/fh
  codesign --force --options runtime --timestamp -s "$DEVELOPER_ID" --entitlements build/finder.entitlements \
    "build/fh/ClipStack Finder.app/Contents/PlugIns/ClipStackFinder.appex"
  codesign --force --options runtime --timestamp -s "$DEVELOPER_ID" "build/fh/ClipStack Finder.app"
  rm "$APP/Contents/Resources/ClipStackFinder.zip"
  ditto -c -k --keepParent "build/fh/ClipStack Finder.app" "$APP/Contents/Resources/ClipStackFinder.zip"
  cat > build/app.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.automation.apple-events</key><true/>
</dict></plist>
PLIST
  codesign --force --options runtime --timestamp -s "$DEVELOPER_ID" --entitlements build/app.entitlements "$APP"
else
  codesign --force -s - "$APP"     # Info.plist vừa đổi phiên bản: ký lại (ad-hoc)
fi
codesign --verify --deep --strict "$APP"

# Nội dung đĩa: ClipStack.app + lối tắt tới thư mục Ứng dụng + hướng dẫn
STAGE=build/dmg
rm -rf "$STAGE" && mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Ứng dụng"
cat > "$STAGE/Đọc trước khi cài.txt" <<'TXT'
CÀI CLIPSTACK

1. Kéo ClipStack vào thư mục "Ứng dụng" bên cạnh.
2. Mở thư mục Ứng dụng, bấm chuột phải ClipStack → Mở → Mở.
   (Nếu macOS vẫn chặn: Cài đặt hệ thống → Quyền riêng tư & Bảo mật → kéo xuống → "Vẫn mở".)
3. Biểu tượng 📋 hiện trên thanh menu là xong. Nhấn ⌘⇧V để mở lịch sử bộ nhớ tạm.
   Mở lại ClipStack (hoặc menu 📋 → Cách dùng & đổi phím tắt…) để xem video hướng dẫn,
   dùng thẳng các tính năng và đổi phím tắt.
4. Cấp quyền khi được hỏi (menu 📋 có các mục "Cấp quyền…"):
   (Cài đặt hệ thống → Quyền riêng tư & Bảo mật; có video hướng dẫn trong ClipStack, mục Cấp quyền)
   - Trợ năng: tự dán, gõ tắt, xem trước cửa sổ trên Dock, ⌘Tab
   - Bản ghi âm thanh hệ thống & màn hình: ảnh xem trước cửa sổ, quét chữ / QR trên màn hình
5. Menu chuột phải trong Finder: Cài đặt hệ thống → Cài đặt chung → Mục đăng nhập & Phần mở rộng
   → mục Phần mở rộng, bấm ⓘ cạnh "ClipStack Finder" → bật → Xong.

Yêu cầu: máy Mac chip Apple (M1 trở lên), macOS 15 Sequoia trở lên.
TXT

mkdir -p dist
DMG="dist/ClipStack-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "ClipStack $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null

if [[ -n "$DEVELOPER_ID" ]]; then
  codesign --force --timestamp -s "$DEVELOPER_ID" "$DMG"
  if [[ -n "$NOTARY_PROFILE" ]]; then
    echo "Gửi Apple công chứng (vài phút)…"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi
echo "Xong: $DMG ($(du -h "$DMG" | cut -f1))"
