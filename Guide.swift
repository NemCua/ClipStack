// Cửa sổ "Cách dùng & phím tắt": danh sách chức năng, video minh hoạ chạy lặp, giải thích và ô đổi phím tắt.
import AppKit
import SwiftUI
import AVKit

/// Một dòng hướng dẫn: phím / thao tác (có thể trống) + việc nó làm. "{key}" = phím tắt đang dùng của mục.
struct Tip: Hashable { let k: String; let t: String }
func tips(_ pairs: [(String, String)]) -> [Tip] { pairs.map { Tip(k: $0.0, t: $0.1) } }

struct GuideItem: Identifiable {
    let id: String          // trùng tên phím tắt / tên video
    let group: String
    let title: String
    let symbol: String
    let detail: String
    let tips: [Tip]
    var shortcut: Bool { Shortcuts.def(id) != nil }
    /// Video minh hoạ: cùng tên với id, hoặc video gộp nhiều tính năng
    var clip: String { ["finder-new": "finder-menu", "finder-zip": "finder-menu", "finder-convert": "finder-menu",
                        "finder-share": "finder-menu"][id] ?? id }
    var video: Bool { Bundle.main.url(forResource: clip, withExtension: "mp4", subdirectory: "Demo") != nil }
}

let guideGroups = ["Bắt đầu", "Phím tắt", "Chuột phải trong Finder", "Finder", "Cửa sổ & ứng dụng", "Tiện ích khác"]

let guideItems: [GuideItem] = [
    .init(id: "tour", group: "Bắt đầu", title: "Xem nhanh mọi tính năng", symbol: "play.rectangle",
          detail: "Video tổng quan chưa tới hai phút. Chọn từng mục bên trái để xem kỹ hơn và đổi phím tắt.", tips: []),
    // MARK: phím tắt
    .init(id: "history", group: "Phím tắt", title: "Lịch sử đã chép", symbol: "list.clipboard",
          detail: "Chữ và ảnh bạn chép được giữ lại (tối đa 200 mục, không tính mục đã ghim) để dán lại bất cứ lúc nào.",
          tips: tips([("{key}", "Mở / đóng bảng lịch sử"), ("Gõ chữ", "Tìm trong lịch sử"), ("↑ ↓", "Chọn mục"),
                      ("↩", "Dán vào chỗ đang gõ (mục có định dạng thì dán giữ định dạng)"), ("⌘↩", "Dán chữ trơn, bỏ định dạng"),
                      ("⇧↩", "Dán rồi xoá khỏi lịch sử. Với ảnh chụp màn hình: bỏ luôn file gốc vào Thùng rác"),
                      ("⌘1 … ⌘9", "Dán nhanh mục thứ 1 … 9"), ("⌘P", "Ghim / bỏ ghim. Mục ghim không bị đẩy ra và giữ lại khi xoá lịch sử"),
                      ("⌘⌫", "Xoá mục đang chọn"), ("⌘A", "Chọn hết mục đang hiện → ⌫ xoá hết (giữ mục ghim), Esc bỏ chọn"),
                      ("⌘C ⌘C", "Chép hai lần liền: lưu kèm định dạng (font, màu, đậm…)"),
                      ("Chuột phải", "Dán · Hiện mã QR · Xoá"), ("Nút QR", "Hiện mã QR của mục chữ để quét bằng điện thoại"),
                      ("Nút chia sẻ (ảnh)", "Tải ảnh lên tmpfiles.org, chép link và hiện QR. Tự xoá sau 24 giờ; chuột phải nút để chọn 1 giờ / 6 giờ / 24 giờ / 2 ngày. Ai có link đều xem được"),
                      ("Esc", "Đóng bảng"),
                      ("", "Bỏ qua mật khẩu chép từ trình quản lý mật khẩu (1Password…)"),
                      ("", "Chưa cấp quyền Trợ năng thì chỉ chép, bạn tự nhấn ⌘V"),
                      ("Menu 📋", "Xóa lịch sử (giữ mục đã ghim)")])),
    .init(id: "clip2copy", group: "Phím tắt", title: "Clipboard 2: chép", symbol: "doc.on.doc",
          detail: "Clipboard thứ hai, riêng với clipboard của macOS. Bôi đen chữ rồi nhấn phím tắt: chữ vào Clipboard 2, ⌘C / ⌘V vẫn như cũ.",
          tips: tips([("{key}", "Chép chữ đang bôi đen vào Clipboard 2 (thay nội dung cũ)"),
                      ("Menu 📋 → Clipboard 2", "Xem đoạn đang lưu, xoá Clipboard 2"),
                      ("Lưu lại", "Tắt máy / mở lại app vẫn còn")])),
    .init(id: "clip2type", group: "Phím tắt", title: "Clipboard 2: gõ ra", symbol: "keyboard",
          detail: "Bật chế độ gõ: bấm phím nào cũng gõ ra lần lượt từng ký tự đã lưu trong Clipboard 2, như đang tự gõ.",
          tips: tips([("{key}", "Bật / tắt chế độ gõ, không hiện thông báo. Đang bật thì thanh menu hiện cụm đang gõ, vd (chúng),"),
                      ("`", "Tắt chế độ gõ, bàn phím gõ lại như thường. Phần chưa gõ giữ lại, lần sau bật tiếp từ đó"),
                      (Shortcuts.label("clip2restart"), "Gõ lại từ đầu bản đầy đủ"),
                      ("Gõ hết", "Tự tắt, Clipboard 2 nạp lại nguyên bản để gõ lại từ đầu"),
                      ("Tách dấu", "Bật sẵn, như gõ Telex: chữ cái trước, rồi mỗi dấu một lần bấm ở cuối chữ theo thứ tự đ → mũ (â ê ô) → trăng (ă) → móc (ơ ư) → dấu thanh. CHÚNG = 6 lần, những = n h u n g + móc + ngã = 7 lần, được = 7 lần"),
                      ("Phím ⌘ / ⌃", "Vẫn dùng bình thường (⌘S, ⌘Tab…). Mũi tên, Esc, F1–F12 cũng đi thẳng"),
                      ("Bộ gõ tiếng Việt", "Tự chuyển tạm sang bàn phím ABC cho chữ ra đúng, tắt thì trả lại"),
                      ("Cần quyền", "Trợ năng")])),
    .init(id: "clip2restart", group: "Phím tắt", title: "Clipboard 2: gõ lại từ đầu", symbol: "arrow.counterclockwise",
          detail: "Clipboard 2 lưu hai bản: bản đầy đủ lúc chép và phần còn lại chưa gõ. Phím này bật chế độ gõ từ đầu bản đầy đủ.",
          tips: tips([("{key}", "Gõ lại từ đầu (đang gõ dở cũng quay về đầu)"),
                      (Shortcuts.label("clip2type"), "Gõ tiếp từ chỗ đã dừng"),
                      ("`", "Tắt chế độ gõ")])),
    .init(id: "translate", group: "Phím tắt", title: "Dịch chữ đang bôi đen", symbol: "character.bubble",
          detail: "Dịch Anh ↔ Việt bằng bộ dịch có sẵn của macOS, chạy ngay trên máy.",
          tips: tips([("{key}", "Có chữ bôi đen: điền sẵn và dịch luôn. Không bôi đen: mở hộp trống để gõ / dán"),
                      ("Nút ⇄", "Đổi chiều dịch Anh → Việt / Việt → Anh"), ("Gõ", "Sửa chữ bên trái, tự dịch lại sau 0,5 giây"),
                      ("Chép bản dịch", "Chép kết quả"), ("Kéo hộp", "Kéo đi chỗ khác thì hộp ở lại, bấm ra ngoài không tự tắt"),
                      ("Lần đầu", "Máy chưa có gói Anh ↔ Việt thì hiện nút Tải gói dịch (vài trăm MB, tải một lần)")])),
    .init(id: "ocr", group: "Phím tắt", title: "Quét chữ trên màn hình", symbol: "text.viewfinder",
          detail: "Lấy chữ từ bất cứ thứ gì đang hiện trên màn hình: ảnh, video, PDF scan, phần mềm không cho bôi đen.",
          tips: tips([("{key}", "Bắt đầu, con trỏ thành dấu ngắm"), ("Kéo chuột", "Chọn vùng có chữ"),
                      ("Phím cách", "Chọn nguyên một cửa sổ thay vì kéo"), ("Esc", "Huỷ"),
                      ("Cửa sổ kết quả", "Sửa chữ nếu nhận sai, bôi đen + ⌘C để chép một phần"),
                      ("Chép tất cả", "Chép toàn bộ chữ"), ("Dịch", "Gửi sang hộp dịch (phần đang bôi đen, hoặc tất cả)"),
                      ("Esc", "Đóng kết quả, quay lại app đang dùng"),
                      ("", "Nhận diện bằng Vision của macOS trên máy, không gửi đi đâu. Cần quyền Ghi màn hình (cấp xong phải mở lại ClipStack)")])),
    .init(id: "qr", group: "Phím tắt", title: "Mã QR", symbol: "qrcode.viewfinder",
          detail: "Đọc mã QR trên màn hình, tạo mã QR, và mở web đang chạy trên máy bằng iPhone.",
          tips: tips([("{key}", "Kéo chọn quanh mã QR đang hiện → xem nội dung, Mở link hoặc Chép nội dung"),
                      ("Menu 📋 → Mã QR", "Tạo QR từ clipboard"),
                      ("Mở web trên iPhone", "Liệt kê các server đang mở cổng trên máy (dev server…). Bấm để hiện QR theo địa chỉ mạng LAN, iPhone cùng Wi-Fi quét là mở. 🟢 iPhone vào được · 🟠 server chỉ nghe trên máy này"),
                      ("Thẻ QR", "Kéo đi đâu cũng được; nút ⤢ đưa ra giữa màn hình để người khác quét")])),
    .init(id: "color", group: "Phím tắt", title: "Lấy màu trên màn hình", symbol: "eyedropper",
          detail: "Hiện kính lúp của macOS, bấm vào điểm nào lấy màu ở điểm đó.",
          tips: tips([("{key}", "Mở kính lúp"), ("Bấm chuột", "Lấy màu, mã HEX (vd #7B5CFA) được chép sẵn để dán"), ("Esc", "Huỷ")])),
    .init(id: "notes", group: "Phím tắt", title: "Ghi chú nhanh", symbol: "note.text",
          detail: "Nhiều ghi chú chữ thường, tự lưu. Mỗi ghi chú là một file .txt trong ~/Library/Application Support/ClipStack/notes, app nào cũng mở được.",
          tips: tips([("{key}", "Hiện / ẩn bảng ghi chú"), ("⌘N", "Ghi chú mới"), ("⌘Z", "Hoàn tác"), ("Esc", "Ẩn"),
                      ("Nút xoá", "Xoá ghi chú đang mở (vào Thùng rác, lấy lại được)"),
                      ("", "Ghi chú trống tự bỏ. Cửa sổ nhớ vị trí và kích thước lần trước")])),
    .init(id: "eject", group: "Phím tắt", title: "Tháo ổ cắm ngoài", symbol: "eject",
          detail: "Eject an toàn: đợi ổ ghi xong và không còn app nào mở file trên ổ, đẩy hết dữ liệu xuống ổ rồi mới tháo. Không theo hẹn giờ.",
          tips: tips([("{key}", "Một ổ: tháo luôn khi xong. Nhiều ổ: hiện danh sách, bấm Eject ở ổ cần tháo"),
                      ("Thẻ chờ", "Hiện \"Chờ để Eject\" tới khi ổ rảnh; × để huỷ"),
                      ("Menu 📋 → Ổ cắm ngoài", "Danh sách ổ, Eject khi ghi xong"),
                      ("Chuột phải ổ trong Finder", "Eject khi ghi xong (cả ở thanh bên)")])),
    .init(id: "move", group: "Phím tắt", title: "Chuyển file sang ổ ngoài", symbol: "arrow.right.doc.on.clipboard",
          detail: "Chuyển các mục đang chọn trong Finder sang ổ cắm ngoài, như kéo thả giữ ⌘ nhưng an toàn hơn.",
          tips: tips([("Chọn + {key}", "Bấm chọn 1 hay nhiều file / thư mục trong Finder rồi nhấn phím"),
                      ("Một ổ / nhiều ổ", "Một ổ thì chuyển luôn, nhiều ổ thì chọn ổ"),
                      ("", "Kiểm tra đủ chỗ trống trước. Chép giữ nguyên ngày tạo, quyền, thẻ màu"),
                      ("", "Chép xong và kiểm tra đủ dung lượng mới xoá bản gốc"),
                      ("", "Trùng tên trên ổ thì thêm (2), (3)…"),
                      ("×", "Dừng: phần chép dở bị bỏ, bản gốc còn nguyên"),
                      ("Xong", "Finder mở sẵn các mục trên ổ, thẻ có nút Eject"),
                      ("Quyền", "Cần Điều khiển Finder và quyền truy cập ổ di động")])),
    .init(id: "monitor", group: "Phím tắt", title: "Bảng tiện ích (CPU, lịch, pin…)", symbol: "gauge.with.dots.needle.50percent",
          detail: "Bảng nổi ở góc trên bên phải, đi theo qua mọi màn hình Desktop và cả app toàn màn hình.",
          tips: tips([("{key}", "Hiện / ẩn bảng"), ("Kéo", "Đổi chỗ, nhớ vị trí. Menu 📋 → Đưa bảng theo dõi về góc phải"),
                      ("Nút −", "Thu nhỏ thành vòng tròn (viền là % CPU, khi hẹn giờ là thời gian còn lại); bấm để mở lại"),
                      ("Tab Hệ thống", "CPU, RAM (tính giống Giám sát hoạt động, gộp cả tiến trình phụ của app), ổ đĩa"),
                      ("Danh sách", "Xếp theo Tốn CPU / Tốn RAM / Cổng mở (server nào đang nghe cổng nào); nút để tắt tiến trình"),
                      ("Tab Hẹn giờ", "Hẹn giờ, báo thức, bấm giờ"), ("Tab Lịch", "Lịch tháng có âm lịch Việt Nam, nút Hôm nay"),
                      ("Tab Pin", "% pin, đang sạc, sức khoẻ pin, app tốn năng lượng nhất (nút thoát app). Báo khi pin còn 20% / sạc tới 80%"),
                      ("Cảnh báo", "CPU ≥ 90%, RAM ≥ 90%, ổ đĩa ≥ 95% → hiện khung cảnh báo, kể cả khi bảng đang ẩn (bật / tắt trong menu 📋)")])),
    .init(id: "timer", group: "Phím tắt", title: "Hẹn giờ / báo thức / bấm giờ", symbol: "timer",
          detail: "Nằm trong bảng tiện ích. Đóng bảng vẫn chạy, tắt rồi mở lại ClipStack vẫn nhớ.",
          tips: tips([("{key}", "Mở thẻ hẹn giờ. Đang reo thì nhấn để tắt chuông"),
                      ("Hẹn giờ", "Chọn nhanh hoặc nhập số; ô số có ▲▼, cuộn chuột / vuốt trên số để đổi"),
                      ("Báo thức", "Đặt giờ:phút; đã qua giờ đó thì báo ngày mai"), ("Bấm giờ", "Bấm, tạm dừng, ghi vòng"),
                      ("Thanh menu", "Giờ còn lại hiện cạnh biểu tượng 📋"),
                      ("Hết giờ", "Chuông to lặp lại (tự im sau 3 phút). ↩ / Esc / phím cách để tắt; Thêm 1 phút / Thêm 5 phút"),
                      ("Menu 📋", "Tắt chuông hẹn giờ")])),
    .init(id: "quit", group: "Phím tắt", title: "Chặn ⌘Q bấm nhầm", symbol: "hand.raised",
          detail: "Tránh mất việc vì lỡ tay tắt app.",
          tips: tips([("⌘Q", "Lần đầu chỉ hiện lời nhắc"), ("⌘Q lần nữa", "Trong 1,5 giây mới thoát thật"),
                      ("Menu 📋", "Chặn ⌘Q nhầm: bật / tắt")])),

    // MARK: chuột phải Finder
    .init(id: "finder-new", group: "Chuột phải trong Finder", title: "Tạo file & đường dẫn", symbol: "doc.badge.plus",
          detail: "Chuột phải vào chỗ trống trong thư mục hoặc vào file. Cần bật Menu chuột phải Finder trong cửa sổ Cấp quyền.",
          tips: tips([("Tạo file mới", "txt, md, py, js, json, html, css, swift, csv… ngay trong thư mục đang mở"),
                      ("Mở Terminal tại đây", "Terminal mở sẵn ở thư mục"),
                      ("Sao chép đường dẫn", "Của file, của thư mục chứa, hoặc của thư mục đang mở")])),
    .init(id: "finder-zip", group: "Chuột phải trong Finder", title: "Nén / giải nén", symbol: "doc.zipper",
          detail: "Kết quả nằm cạnh file gốc, file gốc giữ nguyên. Có thanh tiến trình và nút × để huỷ.",
          tips: tips([("Nén thành .zip", "Một hay nhiều mục; giữ đúng tên tiếng Việt, mở được trên Windows"),
                      ("Giải nén tại đây", ".zip .rar .7z .tar .tar.gz .tgz .tar.bz2 .tar.xz")])),
    .init(id: "finder-convert", group: "Chuột phải trong Finder", title: "Chuyển đổi file", symbol: "arrow.triangle.2.circlepath",
          detail: "Chạy trên máy, file mới nằm cạnh file gốc.",
          tips: tips([("Chuyển sang Word (.docx)", "Từ PDF: giữ font, cỡ, đậm / nghiêng, màu, ảnh; trang scan thì quét chữ. Bảng biểu phức tạp có thể lệch"),
                      ("Chuyển sang PDF", "Từ .docx .doc .rtf .odt, không cần cài Word"),
                      ("Ảnh / video", "Chuyển sang PNG / JPEG / WebP / MP4 (ảnh HEIC, video MOV từ iPhone) — nằm ở mục Tác vụ nhanh / Dịch vụ")])),
    .init(id: "finder-pdf", group: "Chuột phải trong Finder", title: "Sửa trang PDF", symbol: "doc.richtext",
          detail: "Mở từ chuột phải file PDF hoặc menu 📋 → Sửa trang PDF…",
          tips: tips([("Trang", "Xoá, chèn (từ PDF / ảnh / trang trắng), xoay, nhân đôi, kéo đổi thứ tự, tách trang ra file mới"),
                      ("Nội dung", "Thêm chữ, che trắng, tô màu"),
                      ("Lưu", "Lưu đè thì bản gốc được bỏ vào Thùng rác trước (lấy lại được); hoặc Lưu thành… file khác")])),
    .init(id: "finder-share", group: "Chuột phải trong Finder", title: "Chia sẻ link tạm", symbol: "link",
          detail: "Gửi file cho người khác bằng link, không cần đăng nhập.",
          tips: tips([("Chia sẻ link (tự xóa sau…)", "Chọn 1 giờ / 6 giờ / 24 giờ / 2 ngày → tải lên tmpfiles.org, chép link và hiện mã QR"),
                      ("Lưu ý", "Ai có link đều tải được, đừng gửi file riêng tư")])),

    // MARK: Finder
    .init(id: "finder-tweaks", group: "Finder", title: "Finder giống Windows", symbol: "macwindow",
          detail: "Bật / tắt từng cái trong menu 📋. Chỉ chạy khi Finder đang ở phía trước.",
          tips: tips([("Enter", "Mở file / vào thư mục (macOS mặc định là đổi tên). Đang gõ đổi tên, tìm kiếm thì Enter vẫn như cũ"),
                      ("Dừng chuột trên file", "Hiện ô thông tin: dung lượng, số mục, kích thước ảnh, thời lượng video, ngày sửa")])),
    .init(id: "finder-3d", group: "Finder", title: "Xem nhanh & file 3D", symbol: "cube",
          detail: "Bổ sung cho Quick Look (phím cách) và ảnh thu nhỏ của Finder.",
          tips: tips([("Phím cách", "Xem 3D .glb .gltf .fbx (xoay được), font .woff .woff2, file code lạ (.sql .scss .cs .dart .toml…), video .webm .mkv"),
                      ("Ảnh thu nhỏ", "File 3D hiện hình mô hình thay vì icon chung"),
                      ("Nhấn đúp / Mở bằng", "Mở .glb .gltf .fbx bằng ClipStack để xoay xem")])),
    .init(id: "drive", group: "Finder", title: "Canh ổ cắm ngoài", symbol: "externaldrive.badge.checkmark",
          detail: "Tự bật khi cắm ổ ngoài (SSD, USB…).",
          tips: tips([("Biểu tượng trên thanh menu", "Xanh: rút an toàn được · Cam: đang ghi. Tự đẩy dữ liệu xuống ổ sau mỗi lần ghi"),
                      ("Bấm biểu tượng", "Trạng thái, app nào đang dùng ổ, dung lượng trống, Eject khi ghi xong"),
                      ("Chép / đọc lớn", "Từ 20 MB trở lên hiện thẻ tiến trình kèm tốc độ; xong có nút Eject"),
                      ("Thẻ", "Kéo đi đâu cũng được, nhớ vị trí; thẻ xong ở lại tới khi bấm"),
                      ("Tuỳ chọn", "Tự Eject khi gập máy / máy ngủ (mặc định tắt)")])),

    // MARK: cửa sổ
    .init(id: "dock", group: "Cửa sổ & ứng dụng", title: "Xem trước cửa sổ trên Dock", symbol: "dock.rectangle",
          detail: "Giống thanh tác vụ Windows. Bật / tắt trong menu 📋.",
          tips: tips([("Rê chuột lên icon", "Hiện ảnh các cửa sổ của app"), ("Bấm ảnh", "Mở đúng cửa sổ đó"),
                      ("×", "Đóng cửa sổ"), ("+ Cửa sổ mới", "Mở thêm cửa sổ mới của app"),
                      ("", "Cửa sổ đang thu nhỏ có nhãn \"đã thu nhỏ\". Chưa có quyền Ghi màn hình thì chỉ hiện tên cửa sổ")])),
    .init(id: "switcher", group: "Cửa sổ & ứng dụng", title: "⌘Tab có ảnh cửa sổ", symbol: "rectangle.on.rectangle",
          detail: "Thay ⌘Tab chỉ có icon của macOS bằng bảng ảnh từng cửa sổ. Bật / tắt trong menu 📋.",
          tips: tips([("Giữ ⌘ + Tab", "Chọn cửa sổ tiếp theo"), ("⇧Tab / ←", "Lùi lại"), ("↑ ↓", "Đổi hàng"),
                      ("Nhả ⌘", "Chuyển tới cửa sổ đang chọn"), ("Esc", "Huỷ"), ("Bấm chuột", "Chọn bằng chuột"),
                      ("⌘Tab nhanh", "Bấm rồi nhả ngay: về cửa sổ vừa dùng, không hiện bảng")])),

    // MARK: khác
    .init(id: "snippets", group: "Tiện ích khác", title: "Gõ tắt", symbol: "text.badge.plus",
          detail: "Menu 📋 → Gõ tắt… Gõ chữ tắt ở bất kỳ đâu sẽ được thay bằng nội dung đã đặt.",
          tips: tips([(";mail", "Ví dụ: gõ ;mail → tự thay bằng địa chỉ email đã đặt"),
                      ("{date} {time}", "Chèn ngày / giờ hiện tại vào nội dung"),
                      ("Mẹo", "Bắt đầu chữ tắt bằng dấu ; để không bị thay nhầm khi gõ bình thường"),
                      ("Bật gõ tắt", "Bật / tắt cả tính năng"), ("", "Không chạy trong ô mật khẩu")])),
    .init(id: "awake", group: "Tiện ích khác", title: "Giữ máy thức", symbol: "cup.and.saucer",
          detail: "Menu 📋 → Giữ máy thức. Không cho máy ngủ trong một khoảng thời gian, không tốn CPU.",
          tips: tips([("Thời gian", "15 phút · 30 phút · 1 giờ · 2 giờ · 5 giờ · Cho đến khi tắt"),
                      ("Giữ cả màn hình sáng", "Màn hình không tắt, máy không tự khoá"),
                      ("Gập nắp", "Máy vẫn ngủ, trừ khi đang cắm màn hình ngoài"), ("Tắt giữ máy thức", "Dừng ngay")])),
    .init(id: "setup", group: "Tiện ích khác", title: "Cấp quyền & khởi động", symbol: "lock.shield",
          detail: "Bật quyền trong Cài đặt hệ thống như video. Nút bên dưới mở cửa sổ Cấp quyền: xem quyền nào đã có, bấm để mở đúng trang.",
          tips: tips([("Trợ năng", "Quyền riêng tư & Bảo mật → Trợ năng → bật ClipStack: tự dán, gõ tắt, Dock, ⌘Tab, Enter trong Finder"),
                      ("Bản ghi màn hình", "Quyền riêng tư & Bảo mật → Bản ghi âm thanh hệ thống & màn hình → bật ClipStack → Thoát & mở lại: quét chữ, QR, ảnh cửa sổ"),
                      ("Menu Finder", "Cài đặt chung → Mục đăng nhập & Phần mở rộng → ⓘ cạnh ClipStack Finder → bật"),
                      ("Tự động hóa", "Khi macOS hỏi ClipStack điều khiển Finder: bấm Cho phép (để chuyển file sang ổ ngoài)"),
                      ("Mở cùng máy", "ClipStack tự chạy khi đăng nhập (bật / tắt trong menu 📋)"),
                      ("Cách dùng & đổi phím tắt…", "Mở lại cửa sổ này")])),
]

// MARK: - Video chạy lặp

final class LoopPlayer: ObservableObject {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    func play(_ id: String) {
        player.removeAllItems(); looper = nil
        guard let url = Bundle.main.url(forResource: id, withExtension: "mp4", subdirectory: "Demo") else { return }
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        player.isMuted = true
        player.play()
    }
    func stop() { player.pause() }
}

struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.player = player
        v.controlsStyle = .none
        v.videoGravity = .resizeAspect
        return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) {}
}

// MARK: - Ô ghi phím tắt

struct ShortcutRecorder: View {
    let name: String
    @State private var recording = false
    @State private var monitor: Any?
    @State private var message: String?
    @State private var version = 0   // ép vẽ lại sau khi đổi

    var body: some View {
        let editable = Shortcuts.def(name)?.editable ?? false
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button { recording ? stop() : start() } label: {
                    Text(recording ? "Nhấn tổ hợp phím mới…" : Shortcuts.label(name))
                        .font(.system(size: recording ? 13 : 17, weight: .semibold, design: .rounded))
                        .frame(minWidth: 170, minHeight: 34)
                        .padding(.horizontal, 10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(recording ? 0.04 : 0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(recording ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .disabled(!editable)
                if editable && !Shortcuts.isDefault(name) {
                    Button("Mặc định") { message = Shortcuts.set(name, nil, reset: true); version += 1 }
                }
                if editable && Shortcuts.combo(name) != nil && !recording {
                    Button("Tắt") { message = Shortcuts.set(name, nil); version += 1 }
                }
            }
            Text(message ?? (recording ? "Esc để huỷ" : editable ? "Bấm vào ô để đổi phím tắt" : "Phím này cố định"))
                .font(.system(size: 11))
                .foregroundStyle(message != nil ? Color.orange : Color.secondary)
        }
        .id(version)
        .onChange(of: name) { stop(); message = nil }
        .onDisappear { stop() }
    }

    private func start() {
        message = nil
        recording = true
        Shortcuts.pause(true)   // để bấm tổ hợp cũ không chạy chức năng
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }   // Esc
            let c = Combo.from(e)
            if c.mods == 0 { message = "Cần có ⌘, ⌥ hoặc ⌃"; return nil }
            stop()
            message = Shortcuts.set(name, c)
            version += 1
            return nil
        }
    }
    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        if recording { recording = false; Shortcuts.pause(false) }
    }
}

// MARK: - Cửa sổ

struct GuideView: View {
    var start = guideItems[0].id
    @State private var sel = guideItems[0].id
    @StateObject private var lp = LoopPlayer()
    @State private var tick = 0

    var body: some View {
        let item = guideItems.first { $0.id == sel } ?? guideItems[0]
        HStack(spacing: 0) {
            List(selection: $sel) {
                ForEach(guideGroups, id: \.self) { g in
                    Section(g) { ForEach(guideItems.filter { $0.group == g }) { row($0) } }
                }
            }
            .listStyle(.sidebar)
            .frame(width: 290)
            .id(tick)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if item.video {
                        PlayerView(player: lp.player)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .background(Color.black)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(item.title).font(.system(size: 22, weight: .bold))
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: item.symbol).font(.system(size: 30)).foregroundStyle(Color.accentColor).frame(width: 44)
                            Text(item.title).font(.system(size: 22, weight: .bold))
                        }
                    }
                    Text(item.detail).font(.system(size: 13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    GuideActions(id: item.id)
                    if item.shortcut {
                        HStack(alignment: .top) {
                            Text("Phím tắt").font(.system(size: 13, weight: .semibold)).frame(width: 70, alignment: .leading).padding(.top, 8)
                            ShortcutRecorder(name: item.id)
                        }
                    }
                    GuideSettingsView(id: item.id).id(item.id)
                    if !item.tips.isEmpty { VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(item.tips.enumerated()), id: \.offset) { i, tip in
                            tipRow(tip, item)
                            if i < item.tips.count - 1 { Divider() }
                        }
                    }
                    .padding(.horizontal, 12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04))) }
                }
                .padding(22)
                .id(tick)
            }
            .frame(width: 640)
        }
        .frame(height: 700)
        .onAppear { sel = start; lp.play((guideItems.first { $0.id == start } ?? item).clip) }
        .onChange(of: sel) { lp.play((guideItems.first { $0.id == sel } ?? item).clip) }
        .onDisappear { lp.stop() }
        .onReceive(NotificationCenter.default.publisher(for: .shortcutsChanged)) { _ in tick += 1 }
    }

    private func tipRow(_ tip: Tip, _ item: GuideItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Group {
                if tip.k.isEmpty {
                    Text("•").foregroundStyle(.secondary)
                } else {
                    Text(tip.k.replacingOccurrences(of: "{key}", with: Shortcuts.label(item.id)))
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                }
            }
            .frame(width: 170, alignment: .leading)
            Text(tip.t).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }

    private func row(_ i: GuideItem) -> some View {
        HStack {
            Image(systemName: i.symbol).frame(width: 22)
            Text(i.title).lineLimit(1)
            Spacer()
            if i.shortcut {
                Text(Shortcuts.label(i.id)).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
            }
        }
        .tag(i.id)
    }
}

final class GuideWindow: NSObject, NSWindowDelegate {
    static let shared = GuideWindow()
    private var window: NSWindow?

    /// Lần đầu (sau cửa sổ cấp quyền) thì tự mở
    static func showIfFirstRun() {
        guard !UserDefaults.standard.bool(forKey: "guideShown") else { return }
        UserDefaults.standard.set(true, forKey: "guideShown")
        shared.show()
    }

    func show(page: String? = nil) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 930, height: 700),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "ClipStack · Cách dùng & phím tắt"
            w.isReleasedWhenClosed = false
            w.delegate = self
            window = w
        }
        // tạo lại nội dung mỗi lần mở để video chạy lại từ đầu
        window?.contentView = NSHostingView(rootView: GuideView(start: guideItems.contains { $0.id == page } ? page! : guideItems[0].id))
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ n: Notification) { window?.contentView = nil }   // dừng video
}

// MARK: - Dùng & chỉnh ngay trong cửa sổ

/// Cầu nối tới các đối tượng của app (AppDelegate gắn vào lúc mở app)
enum GuideHooks {
    /// Nút "Mở ngay": id mục → các nút (chữ, biểu tượng, việc làm)
    static var open: [String: [(String, String, () -> Void)]] = [:]
    /// Công tắc: khoá → (chữ, đọc, ghi)
    static var flags: [String: (String, () -> Bool, (Bool) -> Void)] = [:]
    static var snippets: SnippetStore?
    static var keepAwake: KeepAwake?
}

/// Mục nào có những tuỳ chỉnh gì. "share" = thời gian link tự xoá, "snippetList" = bảng gõ tắt, "awake" = giữ máy thức
let guideSettings: [String: [String]] = [
    "history": ["share"], "finder-share": ["share"],
    "monitor": ["alerts", "battLow", "battHigh"],
    "eject": ["ejectOnSleep"], "drive": ["ejectOnSleep"],
    "quit": ["quitGuard"],
    "finder-tweaks": ["finderEnter", "finderHover"],
    "dock": ["dock"], "switcher": ["cmdTab"],
    "snippets": ["snippets", "snippetList"],
    "awake": ["awakeScreen", "awake"],
    "setup": ["login"],
    "clip2type": ["clip2tone"],
]

struct GuideActions: View {
    let id: String
    var body: some View {
        if let list = GuideHooks.open[id], !list.isEmpty {
            HStack(spacing: 8) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, a in
                    Button { a.2() } label: { Label(a.0, systemImage: a.1) }
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

struct GuideSettingsView: View {
    let id: String
    @State private var tick = 0
    @State private var shareTime = LinkShare.defaultTime

    var body: some View {
        let keys = guideSettings[id] ?? []
        if !keys.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tuỳ chỉnh").font(.system(size: 13, weight: .semibold))
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(keys, id: \.self) { k in item(k) }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
            }
            .id(tick)
        }
    }

    @ViewBuilder private func item(_ k: String) -> some View {
        if let f = GuideHooks.flags[k] {
            Toggle(f.0, isOn: Binding(get: f.1, set: { f.2($0); tick += 1 })).toggleStyle(.switch)
        } else if k == "share" {
            Picker("Link chia sẻ tự xoá sau", selection: $shareTime) {
                ForEach(LinkShare.times, id: \.code) { Text($0.name).tag($0.code) }
            }
            .pickerStyle(.segmented)
            .onChange(of: shareTime) { LinkShare.defaultTime = shareTime }
        } else if k == "snippetList", let store = GuideHooks.snippets {
            SnippetEditor(store: store)
        } else if k == "awake", let ka = GuideHooks.keepAwake {
            VStack(alignment: .leading, spacing: 8) {
                Text(ka.active ? "Đang giữ máy thức · \(ka.remainingText)" : "Đang tắt")
                    .font(.system(size: 12)).foregroundStyle(ka.active ? Color.green : .secondary)
                HStack(spacing: 6) {
                    ForEach(KeepAwake.choices, id: \.0) { c in
                        Button(c.0) { ka.start(minutes: c.1); tick += 1 }
                    }
                }
                if ka.active { Button("Tắt giữ máy thức") { ka.stop(); tick += 1 } }
            }
        }
    }
}

/// Thêm / sửa / xoá gõ tắt ngay trong cửa sổ Cách dùng (lưu tự động)
struct SnippetEditor: View {
    @ObservedObject var store: SnippetStore
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Chữ tắt").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
                Text("Thay bằng").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Button { store.items.append(Snippet(trigger: ";", text: "")) } label: { Label("Thêm", systemImage: "plus") }
            }
            ForEach($store.items) { $s in
                HStack(alignment: .top, spacing: 8) {
                    TextField(";mail", text: $s.trigger).font(.system(size: 13, design: .monospaced)).frame(width: 120)
                    TextField("Nội dung thay thế · {date} ngày, {time} giờ", text: $s.text, axis: .vertical).lineLimit(1...4)
                    Button { store.items.removeAll { $0.id == s.id } } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Xoá").padding(.top, 4)
                }
                .textFieldStyle(.roundedBorder)
            }
            if store.items.isEmpty { Text("Chưa có chữ tắt nào · bấm Thêm").font(.system(size: 12)).foregroundStyle(.secondary) }
        }
    }
}
