<p align="center"><img src="assets/logo.png" width="160" alt="Logo ClipStack"></p>

<h1 align="center">ClipStack</h1>

<p align="center">Bộ tiện ích nằm trên thanh menu macOS: lịch sử bộ nhớ tạm như <b>Win+V</b>, kèm hàng chục công cụ nhỏ cho Finder, PDF, Word, ổ cắm ngoài, dịch, quét chữ…<br>Chạy hoàn toàn trên máy, không cần tài khoản, không gửi dữ liệu đi đâu (trừ khi bạn tự bấm "Chia sẻ link").</p>

---

## Yêu cầu

| | |
|---|---|
| Máy | Mac chip Apple (M1, M2, M3, M4…). Chưa chạy trên Mac chip Intel. |
| Hệ điều hành | macOS 15 Sequoia trở lên. Dịch nhanh hơn trên macOS 26. |
| Dung lượng | khoảng 10 MB |
| Không bắt buộc | [LibreOffice](https://www.libreoffice.org) — Word → PDF giống bản gốc hơn (không có thì dùng bộ chuyển có sẵn). |
| | Gói ngôn ngữ Anh – Việt của macOS (ClipStack tự hỏi tải khi dịch lần đầu). |

## Cài đặt (người dùng)

1. Mở file `ClipStack-1.0.dmg`, kéo **ClipStack** vào thư mục **Ứng dụng**.
2. Lần đầu mở: **chuột phải ClipStack → Mở → Mở**.
   macOS vẫn chặn thì vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, kéo xuống, bấm **Vẫn mở**.
   (Do bản này chưa được Apple công chứng — xem phần *Phát hành* bên dưới.)
3. Biểu tượng 📋 xuất hiện trên thanh menu. Bật **Mở cùng máy khi đăng nhập** trong menu 📋 nếu muốn.
4. Bật menu chuột phải trong Finder: **Cài đặt hệ thống → Cài đặt chung → Mục đăng nhập & Phần mở rộng → Phần mở rộng → ⓘ cạnh ClipStack Finder → bật**.
5. Lần đầu mở, cửa sổ **Cấp quyền** hiện ra: bấm “Cấp quyền” ở từng dòng (mở lại từ menu 📋 → Cấp quyền & cài đặt ban đầu…):

| Quyền | Dùng cho |
|---|---|
| Trợ năng | tự dán (↩ trong ⌘⇧V), gõ tắt, xem trước cửa sổ trên Dock, ⌘Tab, Finder Enter để mở |
| Ghi màn hình | ảnh xem trước cửa sổ, quét chữ / QR trên màn hình |
| Tệp và thư mục → Ổ đĩa di động, Tải về… | chuyển file sang ổ cắm ngoài (⇧⌘M) |
| Điều khiển Finder | biết mục đang chọn trong Finder (⇧⌘M) |

## Tính năng

### Phím tắt

| Phím | Việc |
|---|---|
| **⌘⇧V** | Lịch sử bộ nhớ tạm: ↑↓ chọn · ↩ dán · ⌘1–9 dán nhanh · ⌘P ghim · ⌘⌫ xóa · ⌘C hai lần = lưu kèm định dạng |
| **⇧⌘C** | Chép chữ đang bôi đen vào **Clipboard 2** (riêng, không đụng clipboard của macOS) |
| **⇧⌘X** | Bật chế độ gõ: bấm phím nào cũng gõ ra lần lượt từng ký tự trong Clipboard 2, mỗi dấu tiếng Việt một lần bấm như Telex (những = 7 lần) · thanh menu hiện cụm đang gõ · **`** để tắt, phần chưa gõ được giữ lại; **⇧⌘X** lần sau gõ tiếp từ chỗ dừng |
| **⌥⌘O** | Gõ lại Clipboard 2 từ đầu (Clipboard 2 lưu cả bản đầy đủ lẫn phần còn lại) |
| **⇧⌘T** | Dịch chữ đang bôi đen (Anh ↔ Việt, trên máy) |
| **⇧⌘R** | Quét chữ trên màn hình (kéo chọn vùng → chép chữ) |
| **⇧⌘H** | Bảng theo dõi CPU / RAM / pin / lịch âm / hẹn giờ |
| **⇧⌘E** | Eject ổ cắm ngoài khi ghi xong (nhiều ổ → bảng chọn) |
| **⇧⌘M** | Chuyển mục đang chọn trong Finder sang ổ cắm ngoài |
| **⌥⌘N** | Ghi chú nhanh |
| **⌃⌥Q** | Quét mã QR trên màn hình |
| **⌃⌥C** | Lấy màu trên màn hình (chép mã HEX) |
| **⌃⌥H** | Hẹn giờ / bấm giờ |

Đây là phím mặc định. Đổi hoặc tắt từng phím trong menu 📋 → **Cách dùng & đổi phím tắt…**: mỗi chức năng có video minh hoạ ngắn, lời giải thích và ô bấm để ghi phím mới (ClipStack báo nếu trùng phím khác). Cửa sổ này tự mở một lần sau cửa sổ Cấp quyền.

### Chuột phải trong Finder

- **Tạo file mới** (txt, md, py, js, json, html, css, swift, csv…), chép đường dẫn, mở Terminal tại đây
- **Nén thành .zip / Giải nén tại đây** (zip, rar, 7z, tar…) — có thanh tiến trình và nút hủy
- **PDF:** sửa trang (xóa, chèn, xoay, nhân đôi, đổi thứ tự, tách; thêm chữ, che trắng, tô màu) · chuyển sang Word (giữ chữ, định dạng, ảnh; trang scan thì OCR)
- **Word → PDF** (docx, doc, rtf, odt)
- **Ảnh / video:** chuyển PNG, JPEG, WebP, MP4 · tách nền · phóng to ×2 ×4 ×8
- **Chia sẻ link tạm thời** kèm mã QR
- **Ổ cắm ngoài:** Eject khi ghi xong

### Ổ cắm ngoài (SSD, USB)

- Biểu tượng ổ trên thanh menu: **xanh** = rút an toàn, **cam** = đang ghi
- Chép / đọc nhiều dữ liệu → thẻ tiến trình tự hiện (đã chép bao nhiêu, tốc độ); xong có nút **Eject**
- Tùy chọn tự Eject khi gập máy

### Khác

- Rê chuột lên icon Dock → xem trước cửa sổ, ô **+** mở cửa sổ mới
- ⌘Tab có ảnh xem trước từng cửa sổ · chặn ⌘Q bấm nhầm
- Giữ máy thức (thay Amphetamine / caffeinate)
- Gõ tắt: gõ `;mail` ở đâu cũng thay bằng nội dung đã đặt
- Cảnh báo khi CPU / RAM / ổ đĩa quá tải
- Xem trước bằng phím cách: mô hình 3D (.glb .gltf .fbx), font web, file code lạ
- Finder: Enter để mở file, dừng chuột trên file để xem dung lượng / kích thước

## Gỡ cài đặt

1. Menu 📋 → **Thoát ClipStack**.
2. Bỏ vào Thùng rác: `ClipStack.app` (thư mục Ứng dụng) và `~/Applications/ClipStack Finder.app`.
3. Dữ liệu (lịch sử, ghi chú, gõ tắt) nằm ở `~/Library/Application Support/ClipStack` — xóa nếu không cần nữa.

---

## Dành cho người phát triển

### Build và cài vào máy mình

```bash
./build.sh
open ~/Applications/ClipStack.app
```

Cần Xcode hoặc Command Line Tools (`xcode-select --install`). Không dùng project Xcode: `build.sh` gọi thẳng `swiftc`.
Có chứng chỉ **Apple Development** trong Keychain thì build lại không phải cấp quyền lại.

### Đóng gói để gửi người khác

```bash
./package.sh                 # → dist/ClipStack-1.0.dmg
VERSION=1.1 ./package.sh     # đặt số phiên bản
```

### Phát hành không bị macOS chặn

Người nhận chỉ mở thẳng được (không phải "Vẫn mở") khi app được ký **Developer ID** và **Apple công chứng**.
Cần tham gia [Apple Developer Program](https://developer.apple.com/programs/) (99 USD/năm), rồi:

```bash
xcrun notarytool store-credentials clipstack-notary   # nhập Apple ID, Team ID, mật khẩu dành riêng cho ứng dụng (một lần)
DEVELOPER_ID="Developer ID Application: Tên Bạn (TEAMID)" NOTARY_PROFILE=clipstack-notary ./package.sh
```

### Cấu trúc

| File | Nội dung |
|---|---|
| `main.swift` | menu 📋, lịch sử bộ nhớ tạm, phím tắt, đường dẫn `clipstack://` |
| `FinderExtension.swift` | menu chuột phải Finder (chạy trong hộp cát, nhờ app chính làm qua `clipstack://`) |
| `TaskProgress.swift` | thẻ tiến trình dùng chung (góc trên phải, kéo được, nút − ×, nút hành động) |
| `DriveEject.swift`, `MoveToDrive.swift` | ổ cắm ngoài: canh ổ, Eject khi xong, ⇧⌘M |
| `Archive.swift` | nén / giải nén |
| `PDFEditor.swift`, `DocConvert.swift` | sửa PDF, PDF ↔ Word |
| `Translate.swift`, `OCR.swift`, `QR.swift` | dịch, quét chữ, mã QR |
| `DockPreview.swift`, `Switcher.swift` | xem trước cửa sổ Dock, ⌘Tab |
| `GLTF.swift`, `FBX.swift`, `Viewer3D.swift`, `*Extension.swift` | xem trước 3D, Quick Look |
| `Clip2.swift` | Clipboard 2 và chế độ gõ ra từng ký tự |
| `Shortcuts.swift` | bảng phím tắt: mặc định, đổi, lưu, chữ trong menu tự cập nhật |
| `Guide.swift` | cửa sổ Cách dùng: video, giải thích, ô đổi phím |
| `tools/make-icon.swift` | vẽ logo → `assets/logo.png`, `assets/AppIcon.icns` |
| `tools/demo/` | khuôn dựng video hướng dẫn → `assets/demo/*.mp4` |

### Dựng lại video hướng dẫn

Mỗi phím tắt là một khối `Demo(...)` trong `tools/demo/Scenes.swift`; phần dùng chung (nền, phím bấm, phụ đề, cửa sổ, con trỏ…) nằm trong `tools/demo/Kit.swift`. Cần `ffmpeg` (`brew install ffmpeg`).

```bash
./tools/demo/render.sh          # tất cả, xếp hàng, tối đa 70% số nhân CPU (JOBS=3 để đổi)
./tools/demo/render.sh ocr qr   # chỉ vài video
./tools/demo/tour.sh            # ghép video tổng quan assets/demo/tour.mp4 từ các video trên
```

Video gộp nhiều tính năng và video cho phần không có phím tắt (Finder, Dock, ⌘Tab, ổ ngoài, gõ tắt) nằm trong `tools/demo/Scenes2.swift`; cùng id với `Scenes.swift` thì bản ở `Scenes2` được dùng.

`build.sh` nén `assets/demo/*.mp4` xuống 720p (lưu đệm ở `.cache/demo720/`, chỉ nén lại video đã đổi) rồi chép vào app, khoảng 7 MB. Không có `ffmpeg` thì chép bản gốc.

Mở thẳng một trang hướng dẫn: `open clipstack://guide/<id>`, ví dụ `snippets`, `monitor`, `timer` (id lấy từ `guideItems` trong `Guide.swift`).

### Vẽ lại logo

```bash
swift tools/make-icon.swift assets/logo.png
mkdir icon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s assets/logo.png --out icon.iconset/icon_${s}x${s}.png
  sips -z $((s*2)) $((s*2)) assets/logo.png --out icon.iconset/icon_${s}x${s}@2x.png
done
iconutil -c icns icon.iconset -o assets/AppIcon.icns && rm -r icon.iconset
```
