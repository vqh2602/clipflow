const translate = (() => {
  const english = {
    "9 tính năng mới": "9 new features",
    "9 tính năng": "9 new",
    "mới.": "features.",
    "Chọn một chương để xem cách dùng. Video minh họa bằng dữ liệu mẫu trên bản macOS Native đang phát triển.": "Choose a chapter to see how it works. This illustrated preview uses sample data from the upcoming native Mac build.",
    "Video minh họa 9 tính năng mới": "A tour of nine new features",
    "Nhấn ⌃ V để mở bảng nhanh. Với một thẻ, bấm chuột phải. Với nhiều thẻ, bật Chọn nhiều rồi bấm mũi tên cạnh Dán tất cả.": "Press ⌃ V for Quick Paste. Right-click one card, or use Select Multiple and click the arrow beside Paste All.",
    "ClipFlow — Lịch sử clipboard trên Mac":
      "ClipFlow — Clipboard history for Mac",
    "Tìm lại văn bản, màu sắc, ảnh và liên kết đã sao chép. Mở ClipFlow bằng Control + V hoặc ngay trên notch của Mac.":
      "Find text, colors, images and links you’ve copied. Open ClipFlow with Control + V or from your Mac’s notch.",
    "Công cụ": "Tools",
    "Giao diện": "Themes",
    "Video tổng quan": "Videos",
    "Thư viện": "Library",
    "Hướng dẫn": "Guide",
    "Hỏi đáp": "FAQ",
    "Tải về": "Download",
    "Trình đơn": "Menu",
    "ClipFlow 4.0.0 cho macOS": "ClipFlow 4.0.0 for macOS",
    "Sao chép một lần.": "Copy once.",
    "Dán lại tùy thích.": "Paste anytime.",
    "ClipFlow giữ lại văn bản, hình ảnh và liên kết bạn đã chép.":
      "ClipFlow remembers the text, images and links you copy.",
    Nhấn: "Press",
    "để tìm và dán ngay trong ứng dụng đang dùng.":
      "to find and paste them in the app you’re using.",
    "Tải miễn phí cho Mac": "Download free for Mac",
    "Xem demo": "Watch demo",
    "Dùng thử clipboard với dữ liệu mẫu": "Try the clipboard with sample data",
    "Lọc clipboard": "Filter clipboard",
    "Tất cả": "All",
    "Đã ghim": "Pinned",
    Ảnh: "Images",
    "Văn bản": "Text",
    "Tìm trong clipboard": "Search clipboard",
    "Tìm trong clipboard mẫu": "Search the sample clipboard",
    "Ảnh bờ biển": "Beach photo",
    "Sao chép ảnh bờ biển": "Copy beach photo",
    "Sóng biển nhìn từ trên cao": "Ocean waves seen from above",
    "Vừa xong": "Just now",
    "Ghi chú": "Notes",
    "Chuyến đi Đà Lạt": "Trip to Đà Lạt",
    "Hẹn cả nhóm ở quán cà phê lúc 9 giờ sáng thứ Bảy nhé!":
      "Let’s meet at the café at 9 a.m. on Saturday!",
    "2 phút": "2 min ago",
    "Mã màu": "Color code",
    "5 phút": "5 min ago",
    "Đoạn mã": "Code snippet",
    "8 phút": "8 min ago",
    "Thử chọn một thẻ để sao chép": "Select a card to copy it",
    "Tám tiện ích": "Eight widgets",
    "ngay trên notch.": "right on your notch.",
    "Rê chuột lên mép trên màn hình hoặc nhấn Option + Space. Chọn một tiện ích để xem video và bấm vào từng bước để xem lại thao tác.":
      "Move your pointer to the top of the screen or press Option + Space. Pick a widget to watch its demo, then select any step to replay it.",
    "Tiện ích Touch Notch": "Touch Notch widgets",
    "Phát video": "Play video",
    "Phát lại": "Replay",
    "Vị trí phát video": "Playback position",
    "Toàn màn hình": "Full screen",
    "Xem từng thao tác": "Jump to a step",
    "Trong Cài đặt → Touch Notch, chọn màn hình, bật từng tiện ích, dùng kiểu Dynamic Island hoặc đặt tự thu gọn. Video dựng từ giao diện ClipFlow với dữ liệu mẫu. Các thao tác phát nhạc, dán, trả lời AI, tải tệp và dịch được mô phỏng.":
      "In Settings → Touch Notch, choose a display, enable widgets, switch to the Dynamic Island layout or set the panel to collapse automatically. These videos show ClipFlow in Vietnamese with sample data. Music playback, pasting, AI replies, uploads and translation are simulated.",
    "Công cụ clipboard": "Clipboard tools",
    "Chỉnh xong": "Edit first.",
    "rồi dán.": "Then paste.",
    "Nhấn chuột phải vào thẻ trong ClipFlow để mở các lệnh theo loại nội dung. Bạn có thể thử bên dưới với dữ liệu mẫu hoặc nhập văn bản. Trang xử lý ngay trong trình duyệt.":
      "Right-click a card in ClipFlow to see tools for its content type. Try the samples below or enter your own text. Everything here runs in your browser.",
    "Loại nội dung": "Content type",
    "Tự thử": "Try it yourself",
    "Nội dung gốc": "Original",
    "09:00 · Thứ Bảy": "09:00 · Saturday",
    "Mã đặt chỗ": "Booking code",
    "Chọn mã màu": "Choose a color",
    "Kết quả": "Result",
    "Đặt lại mẫu": "Reset sample",
    "Sao chép kết quả": "Copy result",
    "Giao diện · Chủ đề chính": "Appearance · Main theme",
    "Chọn cảnh": "Pick a scene",
    "cho riêng bạn.": "that suits you.",
    "Xem cả ba cửa sổ ClipFlow đổi nền cùng lúc. Chọn một cửa sổ để phóng to hoặc chọn tên chủ đề để tua đến cảnh đó.":
      "Watch all three ClipFlow windows change backgrounds together. Select a window to zoom in or a theme to jump to that scene.",
    "Phóng to từng cửa sổ": "Zoom in on a window",
    "Xem từng chủ đề": "Jump to a theme",
    "Video ghép từ giao diện ClipFlow 3.0.7 trên macOS với dữ liệu mẫu. Mỗi cảnh dùng một màu nhấn được chọn riêng.":
      "This video combines views of ClipFlow 3.0.7 on macOS with sample data. Each scene has a handpicked accent color.",
    "Tự phối giao diện": "Customize your look",
    "Thử 8 hình nền động có sẵn của ClipFlow trên bảng mô phỏng. Trong app, bạn còn có thể dùng video MP4 hoặc MOV của riêng mình.":
      "Preview all eight animated backgrounds here. In ClipFlow, you can also use your own MP4 or MOV video.",
    "Hẹn cả nhóm lúc 9 giờ nhé!": "See you all at 9!",
    "Văn bản · Messages": "Text · Messages",
    "Suối rừng": "Forest Stream",
    "Hình ảnh · Photos": "Image · Photos",
    "Màu sắc · Figma": "Color · Figma",
    "Chế độ": "Mode",
    "Theo hệ thống": "System",
    Sáng: "Light",
    Tối: "Dark",
    "Kiểu giao diện": "Style",
    "Cổ điển": "Classic",
    "Kính mờ": "Frosted Glass",
    "Tốc độ nền": "Playback speed",
    "0,5×": "0.5×",
    "0,75×": "0.75×",
    "1,25×": "1.25×",
    "Độ hiện nền": "Opacity",
    "Độ sáng": "Brightness",
    "Độ mờ": "Blur",
    "70 màu nhấn": "70 accent colors",
    "Chọn màu nhấn": "Choose an accent color",
    "Chọn cảnh nền": "Choose a background",
    "Trong Cài đặt → Tổng quan, bạn có thể chỉnh độ trong suốt, cường độ và màu kính, chọn chuyển động mượt, đàn hồi hoặc tắt hiệu ứng. Touch Notch có tùy chọn nền và độ trong riêng.":
      "In Settings → General, adjust transparency, glass intensity and tint. Choose smooth or spring animations, or turn them off. Touch Notch has its own background and opacity settings.",
    "Khám phá ClipFlow": "Explore ClipFlow",
    "Xem thử": "Watch",
    "ClipFlow.": "ClipFlow in action.",
    "Lịch sử": "History",
    "Mở Touch Notch, lọc các mục đã ghim, hẹn giờ và thêm ghi chú":
      "Open Touch Notch, filter pinned items, set a timer and add a note",
    "Xem mục đã ghim, bắt đầu phiên tập trung và lưu ghi chú.":
      "View pinned items, start a focus session and save a note.",
    "Xem các mục và tìm Đà Lạt trong lịch sử ClipFlow":
      "Browse clips and search for Đà Lạt in ClipFlow history",
    "Tìm trong lịch sử.": "Search your history.",
    "Gõ “Đà Lạt” để tìm lại lời hẹn và lịch trình.":
      "Type “Đà Lạt” to find your meeting details and itinerary.",
    "Thư viện và cài đặt": "Library and settings",
    "Còn gì trong": "What else can",
    "ClipFlow?": "ClipFlow do?",
    "Văn bản, mã nguồn và tính toán": "Text, code and calculations",
    "ClipFlow nhận diện văn bản, mã nguồn, JSON, emoji, số điện thoại và email. Mở Chỉnh sửa để sửa nội dung gốc hoặc dùng Chuyển đổi để sao chép kết quả riêng. Bạn có thể đổi kiểu chữ, chuẩn hóa dữ liệu bảng, khôi phục danh sách, tính biểu thức, chuyển thời gian Unix và dịch văn bản.":
      "ClipFlow recognizes text, source code, JSON, emoji, phone numbers and email addresses. Use Edit to change the original or Transform to copy a separate result. Change case, clean up tables, rebuild lists, evaluate expressions, convert Unix timestamps and translate text.",
    "Chỉnh ảnh, OCR và chia sẻ ảnh": "Image editing, OCR and sharing",
    "Phóng to, vẽ, thêm chữ, khoanh vùng, đánh số và hoàn tác trong trình sửa ảnh. Chữ trích xuất bằng Vision được lưu cùng ảnh, tách riêng với ghi chú. Bạn có thể tìm theo chữ trong ảnh hoặc dán dưới dạng văn bản thuần. Sau khi sửa ảnh, hãy chạy lại OCR.":
      "Zoom, draw, add text, outline regions, number steps and undo changes. ClipFlow saves text extracted by Vision alongside the image, separately from your notes. Search for words in an image or paste them as plain text. Run OCR again after editing the image.",
    "Nếu muốn lấy URL, cấu hình ImgBB hoặc FreeImage.host trong Cài đặt → Clipboard. Khi bạn xác nhận tải lên, ảnh được gửi tới dịch vụ đã chọn. Ảnh trong Vault không được gửi.":
      "To share an image by URL, set up ImgBB or FreeImage.host in Settings → Clipboard. After you confirm the upload, ClipFlow sends the image to the selected service. Images in the Vault stay private.",
    "Tìm kiếm và bộ sưu tập": "Search and collections",
    "Ghim mẫu trả lời, thêm ghi chú hoặc gom thẻ theo dự án. Tìm theo loại, ngày, ứng dụng, tên miền và thư mục. Ví dụ,":
      "Pin common replies, add notes or group cards by project. Search by type, date, app, domain or folder. For example,",
    "chỉ hiện các liên kết GitHub đã ghim. Bảng dán nhanh cũng cho phép tạm dừng ghi và lọc nhiều loại cùng lúc.":
      "shows only pinned GitHub links. Quick Paste also lets you pause recording and filter by multiple types at once.",
    "AI và lịch sử trò chuyện": "AI and chat history",
    "Thử “Tìm các link GitHub hôm qua”, rồi “ghim 2 cái đầu”. ClipFlow tìm theo mẫu lệnh trên máy và cho xem trước thay đổi. Để tóm tắt, sửa câu hoặc giải thích mã, chọn mô hình GGUF cục bộ hoặc Apple Intelligence trên máy tương thích chạy macOS 26 trở lên. Bạn có thể ghim, đổi tên và mở lại các cuộc trò chuyện đã lưu.":
      "Try “Find yesterday’s GitHub links” followed by “Pin the first two.” ClipFlow matches commands locally and previews changes. To summarize, edit writing or explain code, use a local GGUF model or Apple Intelligence on a compatible Mac running macOS 26 or later. Pin, rename and reopen saved chats anytime.",
    "Kho riêng tư và bộ lọc": "Vault and privacy filters",
    "Vault bảo vệ các mục bằng mật khẩu riêng. Lịch sử thường không được mã hóa. Bạn có thể loại trừ ứng dụng, bật bộ lọc dữ liệu nhạy cảm và ẩn cửa sổ khi chia sẻ màn hình. Bộ lọc có thể bỏ sót thông tin.":
      "The Vault protects items with a separate password. Regular history is unencrypted. Exclude apps, enable sensitive data filters and hide windows during screen sharing. Filters can miss sensitive information.",
    "Tệp và đồng bộ nội bộ": "Files and local sync",
    "Dùng Quick Look để xem tệp còn trên máy, mở vị trí trong Finder hoặc dán đường dẫn. Khi ghép đôi hai máy trên cùng mạng, kiểm tra mã 6 chữ số. Chọn gửi thủ công, đồng bộ lịch sử hoặc chỉ gửi mục đã ghim.":
      "Preview local files with Quick Look, reveal them in Finder or paste their paths. When pairing two Macs on the same network, verify the six-digit code. Send items manually, sync your history or share only pinned items.",
    "Phím tắt và ngôn ngữ": "Shortcuts and languages",
    "Thay tổ hợp mở Quick Paste, Touch Notch, tìm kiếm, ghim và xóa trong Cài đặt → Phím tắt. Có sáu ngôn ngữ giao diện gồm tiếng Việt, Anh, Đức, Nhật, Hàn và Trung giản thể. Một số tùy chọn còn dùng tiếng Anh.":
      "Customize shortcuts for Quick Paste, Touch Notch, search, pinning and deletion in Settings → Shortcuts. ClipFlow supports Vietnamese, English, German, Japanese, Korean and Simplified Chinese. Some options appear only in English.",
    "Sao lưu và dung lượng": "Backups and storage",
    "Đặt số mục, dung lượng và thời gian lưu tối đa. Xuất tệp":
      "Set limits on item count, storage and retention time. Export a password-protected",
    "có mật khẩu để chuyển lịch sử, ảnh, ghim và bộ sưu tập. Bản sao này không chứa nội dung Vault, khóa API hoặc mô hình AI.":
      "file to transfer history, images, pins and collections. Backups exclude Vault contents, API keys and AI models.",
    "Mới trong 4.0.0 · Chọn nhiều thẻ, khóa bảng và MCP":
      "New in 4.0.0 · Multiple selection, collection locks and MCP",
    "Chọn nhiều thẻ để sao chép, dán hoặc kéo cùng lúc trong Quick Paste và Touch Notch. Khóa bảng bằng mật khẩu hoặc Touch ID để hạn chế truy cập qua giao diện, dữ liệu vẫn lưu ở dạng thông thường.":
      "Select several cards to copy, paste or drag together in Quick Paste and Touch Notch. Lock the panel with a password or Touch ID to restrict access through the interface. The underlying data remains unencrypted.",
    "MCP cho phép công cụ như Codex và Cursor tìm văn bản clipboard qua kết nối cục bộ chỉ đọc. Tính năng mặc định tắt. Công cụ kết nối có thể chuyển kết quả đến nhà cung cấp AI.":
      "MCP lets tools like Codex and Cursor search clipboard text over a local, read-only connection. It’s off by default. Connected tools may send results to their AI provider.",
    "Dán nhanh với": "Paste with",
    "Bật ghi lịch sử": "Turn on history",
    "Mở ClipFlow, bật theo dõi clipboard rồi sao chép vài đoạn văn bản bằng ⌘ C.":
      "Open ClipFlow, enable clipboard monitoring and copy some text with ⌘ C.",
    "Chọn nội dung": "Choose a clip",
    "Đặt con trỏ vào nơi cần dán và nhấn ⌃ V. Gõ":
      "Place the cursor where you want to paste and press ⌃ V. Type",
    "để tìm liên kết hoặc": "to find links or",
    "để lọc theo ứng dụng.": "to filter by app.",
    "Nhấn Enter": "Press Enter",
    "Dùng ← và → để chọn thẻ rồi nhấn Enter. Bạn cũng có thể dùng ⌘ 1 đến ⌘ 9 để chọn theo số thứ tự.":
      "Use ← and → to select a card, then press Enter. You can also press ⌘ 1 through ⌘ 9 to pick a card by number.",
    "Câu hỏi": "Frequently asked",
    "thường gặp.": "questions.",
    "ClipFlow có cần MacBook có notch không?":
      "Do I need a MacBook with a notch?",
    "Không. Bạn vẫn mở được bảng dán nhanh bằng Control + V trên máy Mac chạy macOS 14 trở lên.":
      "No. Press Control + V to open Quick Paste on any Mac running macOS 14 or later.",
    "Vì sao tôi chọn thẻ nhưng chưa thấy nội dung được dán?":
      "Why doesn’t my clip paste when I select a card?",
    "Để dán tự động, hãy cho phép ClipFlow trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Trợ năng. Nếu chưa cấp quyền, nhấn ⌘ V sau khi chọn thẻ.":
      "For automatic pasting, allow ClipFlow in System Settings → Privacy & Security → Accessibility. Without that permission, press ⌘ V after selecting a card.",
    "Lịch sử clipboard được lưu ở đâu?":
      "Where is my clipboard history stored?",
    "Lịch sử thông thường được lưu cục bộ trên Mac và không được mã hóa. Hãy loại trừ ứng dụng chứa thông tin nhạy cảm trong cài đặt và dùng Vault cho các mục cần bảo vệ. Mật khẩu Vault không thể khôi phục.":
      "ClipFlow stores regular history locally on your Mac without encryption. Exclude apps that handle sensitive data in Settings and use the Vault for private items. You can’t recover a forgotten Vault password.",
    "Cài đặt ClipFlow thế nào?": "How do I install ClipFlow?",
    "Nhấn Tải về để mở GitHub. Trong mục Assets, tải tệp ZIP cho macOS, giải nén rồi kéo ClipFlow vào thư mục Ứng dụng. Bạn có thể xem các bản phát hành trên":
      "Select Download to open GitHub. Under Assets, download the macOS ZIP file, unzip it and drag ClipFlow to Applications. You can also browse releases on",
    "Miễn phí · macOS 14 trở lên": "Free · macOS 14 or later",
    "Mở notch": "Open notch",
    "Hẹn giờ": "Timer",
    "Thu gọn": "Collapse",
    "Xem ảnh": "View image",
    "Tìm kiếm": "Search",
    "Chọn kết quả": "Select result",
    "Chọn đoạn video": "Choose a chapter",
    "Không tìm thấy thẻ phù hợp": "No matching cards",
    "Bỏ ghim ": "Unpin ",
    "Đã sao chép ": "Copied ",
    "Trình duyệt chưa cho phép sao chép":
      "Your browser blocked clipboard access",
    "Tạm dừng video": "Pause video",
    "Thu nhỏ": "Exit full screen",
    "Biển chiều": "Sunset",
    "Quán cà phê": "Café",
    "Phố chiều": "City Lights",
    "Sóng biển": "Ocean Waves",
    "Rừng tuyết": "Snowy Forest",
    "Hố đen vàng": "Gold Black Hole",
    "Hố đen xanh": "Blue Black Hole",
    "đổi chủ đề trên cửa sổ chính, bảng dán nhanh và Touch Notch":
      "switching themes in the main window, Quick Paste and Touch Notch",
    "Cả ba": "All three",
    "Cửa sổ chính": "Main window",
    "Dán nhanh": "Quick Paste",
    "Lọc mục ghim": "Show pinned",
    "Tìm Đà Lạt": "Find Đà Lạt",
    "Chọn thẻ": "Select card",
    "Dán vào ghi chú": "Paste into Notes",
    "Tạm dừng": "Pause",
    "Tua nhạc": "Seek",
    "Phát tiếp": "Resume",
    "Chuyển bài": "Next track",
    "Chọn giờ nghỉ": "Set break",
    "Đếm ngược": "Countdown",
    "Đặt lại": "Reset",
    "Nhập sự kiện": "Enter event",
    "Thêm vào lịch": "Add to calendar",
    "Hoàn thành": "Done",
    "Nhập ghi chú": "Write note",
    "Lưu ghi chú": "Save note",
    "Ghim lên đầu": "Pin to top",
    "Chọn gợi ý": "Pick a prompt",
    "Tìm liên kết": "Find links",
    "Yêu cầu ghim": "Ask to pin",
    "Xác nhận": "Confirm",
    "Thả tệp PDF": "Drop PDF",
    "Theo dõi tải lên": "Track upload",
    "Nhận liên kết": "Get link",
    "Sao chép": "Copy",
    "Nhập tiếng Anh": "Enter English text",
    "Dịch sang tiếng Việt": "Translate to Vietnamese",
    "Đổi chiều dịch": "Swap languages",
    "Dán ngay từ mép màn hình": "Paste from the top of your screen",
    "Tìm văn bản, ảnh, liên kết hoặc màu. Lọc theo mục đã ghim và bộ sưu tập, rồi chọn thẻ để dán vào ứng dụng trước đó.":
      "Find text, images, links or colors. Filter by pins or collection, then choose a card to paste it into the app you were using.",
    Nhạc: "Music",
    "Đổi bài mà không rời trang": "Change tracks without leaving the page",
    "Phát, tạm dừng, chuyển bài và tua trên thanh thời gian. Chọn Apple Music, Spotify, VLC hoặc YouTube Music. Có thể bật dạng sóng và tìm lời trực tuyến cho Apple Music hoặc Spotify.":
      "Play, pause, skip or scrub through a track. Choose Apple Music, Spotify, VLC or YouTube Music. For Apple Music and Spotify, you can enable the waveform and look up lyrics online.",
    "Nghỉ 5 phút giữa hai phiên làm việc": "Take a five-minute break",
    "Chọn Tập trung, Nhắc nhở, Nghỉ hoặc Tùy chỉnh. Tạm dừng, đặt lại và theo dõi thời gian còn lại khi bảng thu gọn.":
      "Choose Focus, Reminder, Break or Custom. Pause, reset and see the time left even when the panel is collapsed.",
    Lịch: "Calendar",
    "Xem lịch trong ngày": "See your day at a glance",
    "Chọn ngày, thêm sự kiện kèm giờ và màu đánh dấu. Các việc trong ngày được sắp theo thời gian để bạn dễ theo dõi.":
      "Pick a date and add an event with a time and color. The calendar lists your events in chronological order.",
    "Ghi nhanh một việc cần nhớ": "Jot down a reminder",
    "Nhập ghi chú, chọn màu, ghim việc quan trọng lên đầu và sao chép lại khi cần.":
      "Write a note, give it a color, pin it to the top and copy it again whenever you need it.",
    "Hỏi về những gì vừa chép": "Ask about your recent clips",
    "Thử “Tìm 3 ảnh gần nhất” hoặc “Tìm liên kết hôm nay”. Chat trên notch có phiên riêng, không mở lịch sử trò chuyện đã lưu của cửa sổ chính.":
      "Try “Find my last three images” or “Find today’s links.” The notch has its own chat session, separate from saved chats in the main window.",
    "Chia sẻ tệp": "File sharing",
    "Thả tệp để lấy liên kết": "Drop a file to get a link",
    "Chọn hoặc kéo tệp lên notch để tải đến tmp0.cc, qurl.sh hoặc easysend.co. Theo dõi tiến độ và sao chép liên kết. Bất kỳ ai có liên kết đều có thể tải tệp trong thời hạn cho phép.":
      "Select a file or drag it to the notch to upload it to tmp0.cc, qurl.sh or easysend.co. Track the upload and copy the link. Anyone with the link can download the file until it expires.",
    Dịch: "Translate",
    "Dịch, nghe và sao chép": "Translate, listen and copy",
    "Nhận diện ngôn ngữ, đổi chiều dịch và nghe phát âm. Ưu tiên gói ngôn ngữ trên máy từ macOS 26. Khi không dịch được cục bộ, app gửi văn bản đến Google Dịch.":
      "Detect the language, swap translation direction and listen to the pronunciation. ClipFlow prioritizes on-device language packs on macOS 26 and later. If local translation is unavailable, it sends the text to Google Translate.",
    "Dọn văn bản vừa chép": "Clean up copied text",
    "Xóa khoảng trắng thừa, lọc dòng trùng hoặc đổi kiểu chữ. Trong app, bạn còn có thể dán văn bản thuần, chuyển thời gian Unix và tính biểu thức.":
      "Remove extra spaces, filter duplicate lines or change case. In ClipFlow, you can also paste plain text, convert Unix timestamps and evaluate expressions.",
    "Đặt vé đi Đà Lạt\nChuẩn bị máy ảnh\nĐặt vé đi Đà Lạt":
      "Book tickets to Đà Lạt\nPack the camera\nBook tickets to Đà Lạt",
    "Đà    Lạt     tháng   tư": "Spring    in     Đà   Lạt",
    "Hẹn gặp\nở Đà Lạt": "See you\nin Đà Lạt",
    "Đặt vé\n\nChọn quán": "Book tickets\n\nPick a café",
    "1. Cà phê\n2. Bánh mì": "1. Coffee\n2. Sandwich",
    "hồ xuân hương": "a walk by the lake",
    "Chào Đà Lạt": "Hello Đà Lạt",
    "Máy ảnh\nBản đồ\nÁo khoác": "Camera\nMap\nJacket",
    "Bỏ dòng trùng": "Remove duplicates",
    "Gọn khoảng trắng": "Trim spaces",
    "Gộp một dòng": "Join lines",
    "Bỏ dòng trống": "Remove blank lines",
    "Bỏ dấu đầu dòng": "Remove bullets",
    "Viết hoa đầu từ": "Title case",
    "Chữ hoa": "Uppercase",
    "Chữ thường": "Lowercase",
    "Sắp xếp": "Sort",
    "Hình ảnh": "Images",
    "Lấy chữ và chú thích ảnh": "Extract text and annotate images",
    "ClipFlow dùng Vision trên Mac để nhận dạng chữ trong ảnh. Có thể tô sáng, vẽ mũi tên, đánh số, làm mờ hoặc xoay rồi lưu PNG. Bản thử trên web dùng chữ có sẵn trong ảnh mẫu, không chạy OCR trực tiếp.":
      "ClipFlow uses Vision on your Mac to read text in images. Highlight, draw arrows, number steps, blur or rotate, then save as PNG. This web preview uses text from the sample image and skips live OCR.",
    "Lấy chữ (OCR)": "Extract text (OCR)",
    "ĐÀ LẠT\n09:00 · Thứ Bảy\nMã đặt chỗ DL-2602":
      "ĐÀ LẠT\n09:00 · Saturday\nBooking code DL-2602",
    "Tô sáng": "Highlight",
    "Làm mờ": "Blur",
    "Mã đặt chỗ đã được làm mờ trên ảnh mẫu.":
      "The booking code is blurred in the sample image.",
    "Đánh số": "Number",
    "Đánh dấu thời gian bằng số thứ tự.":
      "A numbered marker highlights the time.",
    "Bảng tính": "Spreadsheets",
    "Từ ô dữ liệu thành danh sách": "Turn cells into a list",
    "Chép một vùng trong Excel hoặc Sheets để chuyển các ô thành từng dòng, gộp danh sách hoặc bỏ các dòng trống. Thử với dữ liệu phân tách bằng tab.":
      "Copy a range from Excel or Sheets to put each cell on a new line, combine lists or remove blank rows. Try it with tab-separated data.",
    "Mỗi ô một dòng": "One cell per line",
    "Ngăn bằng dấu phẩy": "Separate with commas",
    "Tách danh sách": "Split list",
    "Liên kết": "Links",
    "Giữ lại phần cần thiết": "Keep the useful parts",
    "Bỏ tham số theo dõi như utm_source và fbclid trước khi gửi. Trong app, bấm biểu tượng mắt để tải bản xem trước từ trang đích.":
      "Remove tracking parameters like utm_source and fbclid before sharing. In ClipFlow, select the eye icon to load a preview from the destination site.",
    "Làm sạch link": "Clean link",
    "Mã hóa URL": "Encode URL",
    "Giải mã URL": "Decode URL",
    "JSON và mã": "JSON and code",
    "Đọc cấu trúc dữ liệu": "Make sense of structured data",
    "Định dạng JSON để dễ đọc hoặc thu gọn để dùng trong mã. Thử mã hóa và giải mã Base64 ngay tại đây. Các ví dụ chạy trong trình duyệt.":
      "Format JSON for reading or minify it for use in code. Try Base64 encoding and decoding here. These examples run in your browser.",
    "Định dạng JSON": "Format JSON",
    "Thu gọn JSON": "Minify JSON",
    "Mã hóa Base64": "Encode Base64",
    "Giải mã Base64": "Decode Base64",
    "Màu sắc": "Colors",
    "Một màu, năm định dạng": "One color, five formats",
    "Chọn màu để xem ngay mã HEX, RGB, HSL, HSV và CMYK. Trong ClipFlow bạn có thể chỉnh màu trực tiếp từ thẻ rồi sao chép định dạng cần dùng.":
      "Pick a color to see its HEX, RGB, HSL, HSV and CMYK values. In ClipFlow, edit the color directly on its card and copy the format you need.",
    "Nội dung chưa đúng định dạng. Hãy kiểm tra lại hoặc đặt lại mẫu.":
      "Invalid input. Check the format or reset the sample.",
    "Đã sao chép": "Copied",
    "Chưa có quyền sao chép": "Clipboard access denied",
    "Màu #": "Color #",
    "Vũ trụ": "Cosmos",
    "Cực quang": "Aurora",
    "Đại dương": "Ocean",
    Rừng: "Forest",
    Đất: "Earth",
    "Tạm dừng nền": "Pause background",
    "Phát nền": "Play background",
    "Ghim ": "Pin ",
    "Chat AI": "AI chat",
  };
  const url = new URL(location.href);
  const requested = url.searchParams.get("lang");
  let lang = "vi";
  try {
    if (localStorage.getItem("clipflow.language") === "en") lang = "en";
  } catch {}
  if (requested === "vi" || requested === "en") {
    lang = requested;
    try {
      localStorage.setItem("clipflow.language", lang);
    } catch {}
  }
  document.documentElement.lang = lang;
  const toggle = document.getElementById("language");
  const next = lang === "en" ? "vi" : "en";
  url.searchParams.set("lang", next);
  toggle.href = url.href;
  toggle.addEventListener("click", () => {
    const section = [...document.querySelectorAll("main section")].find(
      (node) => node.getBoundingClientRect().bottom > innerHeight * 0.3,
    );
    url.hash = section?.id || "";
    toggle.href = url.href;
  });
  if (lang === "vi") return (value) => value;

  toggle.textContent = "VI";
  toggle.lang = toggle.hreflang = "vi";
  toggle.title = "Tiếng Việt";
  toggle.setAttribute("aria-label", "Chuyển sang tiếng Việt");

  // Localize static copy before the demos read their initial labels and samples.
  const lookup = (key) => (Object.hasOwn(english, key) ? english[key] : key);
  const walker = document.createTreeWalker(
    document.documentElement,
    NodeFilter.SHOW_TEXT,
  );
  while (walker.nextNode()) {
    const node = walker.currentNode;
    const original = node.data.trim();
    if (!original) continue;
    const key = original.replace(/\s+/g, " ");
    if (Object.hasOwn(english, key))
      node.data = node.data.replace(original, english[key]);
  }
  for (const attr of [
    "aria-label",
    "title",
    "alt",
    "placeholder",
    "data-label",
    "content",
  ]) {
    for (const node of document.querySelectorAll("[" + attr + "]")) {
      const value = node.getAttribute(attr);
      if (Object.hasOwn(english, value))
        node.setAttribute(attr, english[value]);
    }
  }
  return lookup;
})();
