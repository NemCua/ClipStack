#!/bin/zsh
# Build ClipStack.app và cài vào ~/Applications
set -e
cd "$(dirname "$0")"
APP=build/ClipStack.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -target arm64-apple-macos15.0 \
  -o "$APP/Contents/MacOS/ClipStack" main.swift Monitor.swift OCR.swift Alerts.swift Spaces.swift KeepAwake.swift Notes.swift Tools.swift Translate.swift QR.swift Snippets.swift \
  Meshopt.swift GLTF.swift FBX.swift Viewer3D.swift OpenFiles.swift Timer.swift CalendarView.swift Battery.swift Share.swift PDFEditor.swift DocConvert.swift TaskProgress.swift Archive.swift DriveEject.swift MoveToDrive.swift Permissions.swift Shortcuts.swift Guide.swift NewFile.swift DockPreview.swift Switcher.swift AppMemory.swift FinderTweaks.swift

# Tiện ích Quick Look (phím cách trong Finder): glb/gltf, font web, file code lạ
EXT="$APP/Contents/PlugIns/ClipStackPreview.appex"
mkdir -p "$EXT/Contents/MacOS"
swiftc -O -swift-version 5 -target arm64-apple-macos15.0 -application-extension -module-name ClipStackPreview \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -o "$EXT/Contents/MacOS/ClipStackPreview" PreviewExtension.swift Meshopt.swift GLTF.swift FBX.swift Viewer3D.swift
cat > "$EXT/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.clipstack.preview</string>
  <key>CFBundleName</key><string>ClipStack Xem trước</string>
  <key>CFBundleDisplayName</key><string>ClipStack Xem trước</string>
  <key>CFBundleExecutable</key><string>ClipStackPreview</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSExtension</key>
  <dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.quicklook.preview</string>
    <key>NSExtensionPrincipalClass</key><string>PreviewViewController</string>
    <key>NSExtensionAttributes</key>
    <dict>
      <key>QLIsDataBasedPreview</key><false/>
      <key>QLSupportsSearchableItems</key><false/>
      <key>QLSupportedContentTypes</key>
      <array>
        <string>org.khronos.glb</string>
        <string>org.khronos.gltf</string>
        <string>local.clipstack.source</string>
        <string>local.clipstack.webfont</string>
        <string>public.tscn</string>
        <string>public.res</string>
        <string>public.godot</string>
        <string>com.autodesk.fbx</string>
        <string>com.autodesk.mac.fbx</string>
        <string>org.webmproject.webm</string>
        <string>local.clipstack.mkv</string>
      </array>
    </dict>
  </dict>
</dict>
</plist>
PLIST
# Ảnh thu nhỏ 3D trong Finder
THUMB="$APP/Contents/PlugIns/ClipStackThumbnail.appex"
mkdir -p "$THUMB/Contents/MacOS"
swiftc -O -swift-version 5 -target arm64-apple-macos15.0 -application-extension -module-name ClipStackThumbnail \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -o "$THUMB/Contents/MacOS/ClipStackThumbnail" ThumbnailExtension.swift Meshopt.swift GLTF.swift FBX.swift Viewer3D.swift
cat > "$THUMB/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.clipstack.thumbnail</string>
  <key>CFBundleName</key><string>ClipStack Ảnh thu nhỏ</string>
  <key>CFBundleDisplayName</key><string>ClipStack Ảnh thu nhỏ</string>
  <key>CFBundleExecutable</key><string>ClipStackThumbnail</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSExtension</key>
  <dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.quicklook.thumbnail</string>
    <key>NSExtensionPrincipalClass</key><string>ThumbnailProvider</string>
    <key>NSExtensionAttributes</key>
    <dict>
      <key>QLThumbnailMinimumDimension</key><integer>16</integer>
      <key>QLSupportedContentTypes</key>
      <array>
        <string>org.khronos.glb</string>
        <string>org.khronos.gltf</string>
        <string>com.autodesk.fbx</string>
        <string>com.autodesk.mac.fbx</string>
      </array>
    </dict>
  </dict>
</dict>
</plist>
PLIST
# Tiện ích Finder (chuột phải → Tạo file mới, chép đường dẫn, mở Terminal) nằm trong app nhỏ riêng "ClipStack Finder.app".
# Để riêng vì mỗi lần ClipStack mở lên / cài lại, macOS khởi động lại tiện ích nằm trong nó
# và các cửa sổ Finder đang mở mất mục chuột phải cho tới khi vào lại thư mục.
FHOST="build/ClipStack Finder.app"
FSX="$FHOST/Contents/PlugIns/ClipStackFinder.appex"
mkdir -p "$FSX/Contents/MacOS" "$FHOST/Contents/MacOS"
printf 'import Foundation\nexit(0)   // chỉ để chứa tiện ích Finder, không chạy gì\n' > build/finderhost.swift
swiftc -O -target arm64-apple-macos15.0 -o "$FHOST/Contents/MacOS/ClipStackFinderHost" build/finderhost.swift
cat > "$FHOST/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.clipstack.fs</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleName</key><string>ClipStack Finder</string>
  <key>CFBundleExecutable</key><string>ClipStackFinderHost</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>LSBackgroundOnly</key><true/>
</dict>
</plist>
PLIST
swiftc -O -swift-version 5 -target arm64-apple-macos15.0 -application-extension -module-name ClipStackFinder \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -o "$FSX/Contents/MacOS/ClipStackFinder" FinderExtension.swift NewFile.swift
cat > "$FSX/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.clipstack.fs.menu</string>
  <key>CFBundleName</key><string>ClipStack Finder</string>
  <key>CFBundleDisplayName</key><string>ClipStack — Tạo file mới</string>
  <key>CFBundleExecutable</key><string>ClipStackFinder</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSExtension</key>
  <dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.FinderSync</string>
    <key>NSExtensionPrincipalClass</key><string>FinderSync</string>
    <key>NSExtensionAttributes</key><dict/>
  </dict>
</dict>
</plist>
PLIST
cat > build/finder.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.app-sandbox</key><true/>
</dict>
</plist>
PLIST
cat > build/preview.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.files.user-selected.read-only</key><true/>
  <!-- WebKit (phát .webm) cần kết nối tới tiến trình mạng của chính nó; không tải gì từ Internet -->
  <key>com.apple.security.network.client</key><true/>
  <!-- cho .gltf đọc file .bin / ảnh đi kèm cùng thư mục -->
  <key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key>
  <array><string>/</string></array>
</dict>
</plist>
PLIST

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.clipstack</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>vi</string>
  <key>CFBundleAllowMixedLocalizations</key><true/>
  <key>CFBundleName</key><string>ClipStack</string>
  <key>CFBundleExecutable</key><string>ClipStack</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSRemovableVolumesUsageDescription</key><string>ClipStack chép và chuyển file sang ổ cắm ngoài (⇧⌘M).</string>
  <key>NSDownloadsFolderUsageDescription</key><string>ClipStack chuyển file bạn chọn trong Tải về sang ổ cắm ngoài.</string>
  <key>NSDesktopFolderUsageDescription</key><string>ClipStack chuyển file bạn chọn trên Màn hình nền sang ổ cắm ngoài.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>ClipStack chuyển file bạn chọn trong Tài liệu sang ổ cắm ngoài.</string>
  <key>NSAppleEventsUsageDescription</key><string>ClipStack hỏi Finder mục bạn đang chọn để chuyển sang ổ cắm ngoài (⇧⌘M).</string>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>local.clipstack</string>
    <key>CFBundleURLSchemes</key><array><string>clipstack</string></array>
  </dict></array>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Mô hình 3D glTF</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Default</string>
      <key>LSItemContentTypes</key><array><string>org.khronos.glb</string><string>org.khronos.gltf</string><string>com.autodesk.fbx</string><string>com.autodesk.mac.fbx</string></array>
    </dict>
  </array>
  <key>UTImportedTypeDeclarations</key>
  <array>
    <dict>
      <key>UTTypeIdentifier</key><string>local.clipstack.source</string>
      <key>UTTypeDescription</key><string>Mã nguồn / cấu hình</string>
      <key>UTTypeConformsTo</key><array><string>public.source-code</string><string>public.plain-text</string></array>
      <key>UTTypeTagSpecification</key>
      <dict>
        <key>public.filename-extension</key>
        <array>
          <string>sql</string><string>scss</string><string>sass</string><string>less</string><string>dart</string>
          <string>cs</string><string>map</string><string>import</string><string>cfg</string><string>env</string>
          <string>toml</string><string>ini</string><string>conf</string><string>kt</string><string>kts</string>
          <string>go</string><string>rs</string><string>lua</string><string>vue</string><string>svelte</string>
          <string>jsx</string><string>gradle</string><string>properties</string><string>lock</string>
          <string>gitignore</string><string>prisma</string><string>graphql</string><string>gql</string>
          <string>jsonc</string><string>json5</string><string>astro</string><string>ejs</string><string>hbs</string>
          <string>glsl</string><string>vert</string><string>frag</string><string>hlsl</string><string>wgsl</string>
          <string>shader</string><string>cginc</string><string>mdx</string><string>bat</string><string>ps1</string>
          <string>dockerfile</string><string>tf</string><string>nix</string><string>zig</string><string>scene</string>
        </array>
      </dict>
    </dict>
    <dict>
      <key>UTTypeIdentifier</key><string>local.clipstack.mkv</string>
      <key>UTTypeDescription</key><string>Video Matroska</string>
      <key>UTTypeConformsTo</key><array><string>public.movie</string></array>
      <key>UTTypeTagSpecification</key>
      <dict><key>public.filename-extension</key><array><string>mkv</string></array></dict>
    </dict>
    <dict>
      <key>UTTypeIdentifier</key><string>local.clipstack.webfont</string>
      <key>UTTypeDescription</key><string>Font web</string>
      <key>UTTypeConformsTo</key><array><string>public.data</string><string>public.content</string></array>
      <key>UTTypeTagSpecification</key>
      <dict><key>public.filename-extension</key><array><string>woff</string><string>woff2</string></array></dict>
    </dict>
  </array>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Chuyển sang PNG</string></dict>
      <key>NSMessage</key><string>toPNG</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Chuyển sang JPEG</string></dict>
      <key>NSMessage</key><string>toJPEG</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Chuyển sang WebP</string></dict>
      <key>NSMessage</key><string>toWebP</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Tách nền (PNG trong suốt)</string></dict>
      <key>NSMessage</key><string>removeBG</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Phóng to ×2 (mịn)</string></dict>
      <key>NSMessage</key><string>up2</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Phóng to ×4 (mịn)</string></dict>
      <key>NSMessage</key><string>up4</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Phóng to ×2 (giữ nét pixel)</string></dict>
      <key>NSMessage</key><string>px2</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Phóng to ×4 (giữ nét pixel)</string></dict>
      <key>NSMessage</key><string>px4</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Phóng to ×8 (giữ nét pixel)</string></dict>
      <key>NSMessage</key><string>px8</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Chuyển sang MP4</string></dict>
      <key>NSMessage</key><string>toMP4</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.movie</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Chuyển sang MP4 (H.264, máy nào cũng mở)</string></dict>
      <key>NSMessage</key><string>toMP4H264</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.movie</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

# Logo (vẽ bằng tools/make-icon.swift)
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Video trong cửa sổ Cách dùng: bản 720p (nhẹ ~1/3, cửa sổ chỉ rộng ~600 điểm), lưu đệm ở .cache để build lại không nén lại
mkdir -p "$APP/Contents/Resources/Demo" .cache/demo720
if command -v ffmpeg >/dev/null; then
  for f in assets/demo/*.mp4; do
    o=".cache/demo720/$(basename "$f")"
    if [[ ! -f "$o" || "$f" -nt "$o" ]]; then echo "$f"; fi
  done | xargs -P 5 -I{} sh -c 'nice -n 10 ffmpeg -loglevel error -y -threads 1 -i "{}" -vf scale=1280:-2 -c:v libx264 -preset slow -crf 27 -pix_fmt yuv420p -movflags +faststart ".cache/demo720/$(basename "{}")"'
  cp .cache/demo720/*.mp4 "$APP/Contents/Resources/Demo/"
else
  cp assets/demo/*.mp4 "$APP/Contents/Resources/Demo/"
fi
rm -f "$APP/Contents/Resources/Demo/intro.mp4"
mkdir -p "$FHOST/Contents/Resources"; cp assets/AppIcon.icns "$FHOST/Contents/Resources/AppIcon.icns"

# Ký bằng chứng chỉ Apple Development (nếu có) để quyền Trợ năng không mất sau mỗi lần build lại.
# Ký ad-hoc (-) thì macOS gắn quyền vào mã băm, build lại là mất.
# Tiện ích Finder không đổi thì không đụng tới bản đang cài
FSX_HASH=$(cat "$FSX/Contents/MacOS/ClipStackFinder" "$FSX/Contents/Info.plist" build/finder.entitlements \
  "$FHOST/Contents/MacOS/ClipStackFinderHost" "$FHOST/Contents/Info.plist" | shasum -a 256 | cut -d' ' -f1)
INST_FHOST=~/Applications/"ClipStack Finder.app"
KEEP_FSX=0
[[ -f "$INST_FHOST/Contents/Resources/srchash" && "$(cat "$INST_FHOST/Contents/Resources/srchash")" == "$FSX_HASH" ]] && KEEP_FSX=1
mkdir -p "$FHOST/Contents/Resources"; echo "$FSX_HASH" > "$FHOST/Contents/Resources/srchash"

# SIGN_ID=- (package.sh dùng): ký ad-hoc, không nhúng tên/email trong chứng chỉ vào bản gửi người khác
IDENTITY=${SIGN_ID:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')}
if [[ -n "$IDENTITY" ]]; then
  codesign --force -s "$IDENTITY" --entitlements build/preview.entitlements "$EXT"
  codesign --force -s "$IDENTITY" --entitlements build/preview.entitlements "$THUMB"
  codesign --force -s "$IDENTITY" --entitlements build/finder.entitlements "$FSX"
  codesign --force -s "$IDENTITY" "$FHOST"
  codesign --force -s "$IDENTITY" "$APP"
else
  echo "Không có chứng chỉ Apple Development, ký ad-hoc (build lại sẽ phải cấp quyền lại)"
  codesign --force -s - --entitlements build/preview.entitlements "$EXT"
  codesign --force -s - --entitlements build/preview.entitlements "$THUMB"
  codesign --force -s - --entitlements build/finder.entitlements "$FSX"
  codesign --force -s - "$FHOST"
  codesign --force -s - "$APP"
fi

# Kèm một bản "ClipStack Finder.app" trong ClipStack.app: máy khác chỉ cần kéo ClipStack vào Ứng dụng,
# lần đầu mở app tự chép tiện ích Finder ra ~/Applications (xem ensureFinderExtension trong main.swift)
# (để dạng .zip: app nằm nguyên trong gói có thể bị macOS đăng ký trùng tiện ích)
rm -f "$APP/Contents/Resources/ClipStackFinder.zip"
ditto -c -k --keepParent "$FHOST" "$APP/Contents/Resources/ClipStackFinder.zip"
codesign --force -s "${IDENTITY:--}" "$APP"

# ./package.sh gọi với NO_INSTALL=1: chỉ build, không cài vào máy này
[[ -n "$NO_INSTALL" ]] && { echo "Đã build: $APP"; exit 0; }

mkdir -p ~/Applications
pkill -x ClipStack 2>/dev/null || true
# Info.plist của app đổi (mục chuột phải, loại file, đường dẫn clipstack://) thì mới cần đăng ký lại với hệ thống
PLIST_CHANGED=1
cmp -s "$APP/Contents/Info.plist" ~/Applications/ClipStack.app/Contents/Info.plist && PLIST_CHANGED=0
rsync -a --delete --checksum "$APP/" ~/Applications/ClipStack.app/
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [[ $PLIST_CHANGED == 1 ]]; then
  $LSREG -f ~/Applications/ClipStack.app
  /System/Library/CoreServices/pbs -update
fi
if [[ $KEEP_FSX == 0 ]]; then
  rm -rf "$INST_FHOST"
  cp -R "$FHOST" ~/Applications/
  $LSREG -f "$INST_FHOST"
  pluginkit -a "$INST_FHOST/Contents/PlugIns/ClipStackFinder.appex" 2>/dev/null || true
  # tắt rồi bật lại để Finder bỏ tiến trình cũ, chạy bản vừa build (tự tắt tiến trình thì Finder không mở lại)
  pluginkit -e ignore -i local.clipstack.fs.menu 2>/dev/null || true
  sleep 1
  pluginkit -e use -i local.clipstack.fs.menu 2>/dev/null || true
  pluginkit -e ignore -i local.clipstack.finder 2>/dev/null || true   # bản cũ nằm trong ClipStack.app
else
  echo "Tiện ích Finder không đổi: giữ nguyên"
fi
# Đăng ký tiện ích xem trước (phím cách) và làm mới Quick Look
pluginkit -a ~/Applications/ClipStack.app/Contents/PlugIns/ClipStackPreview.appex 2>/dev/null || true
pluginkit -a ~/Applications/ClipStack.app/Contents/PlugIns/ClipStackThumbnail.appex 2>/dev/null || true
pluginkit -e use -i local.clipstack.preview 2>/dev/null || true
pluginkit -e use -i local.clipstack.thumbnail 2>/dev/null || true
qlmanage -r >/dev/null 2>&1 || true
echo "Đã cài: ~/Applications/ClipStack.app"
