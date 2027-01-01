# ClipFlow cho macOS

Mở ClipFlow.xcodeproj trong Xcode, chọn scheme ClipFlow và My Mac. Bản này dùng SwiftUI và AppKit, yêu cầu macOS 14 trở lên. XcodeGen chỉ cần khi thay đổi cấu trúc project.yml. Không cần Flutter, Dart, CocoaPods hay thư mục cha. Lần build đầu cần mạng để Swift Package Manager lấy XCFramework llama.cpp b13801 đã khóa SHA-256 trong LlamaRuntime/Package.swift. Mã ứng dụng viết bằng Swift, phần suy luận GGUF dùng thư viện llama.cpp (C/C++).

## Chạy thử

1. Thoát bản Flutter nếu bản cũ đang giữ phím Control-V.
2. Bật Enable Monitoring nếu muốn ghi lịch sử. Lịch sử thường và ảnh được lưu cục bộ, không mã hóa, tại ~/Library/Application Support/com.clipflow.native/. Bộ lọc nhạy cảm có thể bỏ sót dữ liệu. Có thể loại trừ ứng dụng theo tên trong Settings.
3. Sao chép văn bản hoặc ảnh rồi nhấn Control-V. Tự động dán cần quyền Accessibility. Nếu chưa cấp quyền, mục được chọn chỉ được sao chép. Dùng ← và → khi ô tìm kiếm trống để chọn thẻ, Enter để dán, ⌘1 đến ⌘9 để dán theo số thứ tự và Esc để đóng bảng.
4. Tìm với type:url, app:Safari, note:"mẫu trả lời", folder:"Công việc", host:example.com, ext:pdf, is:pinned hoặc after:2026-01-01. Dùng More để ghim và thêm vào bộ sưu tập.
5. Trong Cài đặt → Touch Notch → Nguồn nhạc, chọn trình phát cần theo dõi. Khi nhiều nguồn cùng phát, ClipFlow ưu tiên nguồn hiện tại. macOS có thể hỏi quyền Tự động hóa.

## Nguồn nhạc trên Touch Notch

- Apple Music và Spotify bật mặc định. Có thể bật thêm VLC nếu đã cài.
- Với YouTube Music Desktop của th-ch, mở ứng dụng, bật plugin API Server ở 127.0.0.1 cổng 26538 với xác thực, rồi bấm Kết nối trong ClipFlow và chấp nhận yêu cầu. ClipFlow lưu mã truy cập trong Keychain.
- Với YouTube và YouTube Music bản web, mở nhóm trình duyệt và bật riêng Safari, Chrome, Vivaldi, Edge hoặc Brave. ClipFlow dùng Apple Events để tìm tab phát tại www.youtube.com/watch và music.youtube.com/watch. Điều khiển chỉ hoạt động khi trình duyệt cho phép JavaScript từ Apple Events. Quyền này có phạm vi rộng hơn hai trang trên, nên chỉ cấp nếu bạn tin cậy các ứng dụng có quyền tự động hóa trình duyệt.
- Nguồn mới mặc định tắt. ClipFlow không gửi tên video trên trình duyệt, tên bài trên YouTube Music Desktop hoặc tên tệp VLC đến dịch vụ tìm lời bài hát.

## Menu của mục clipboard

Trong Quick Paste, dùng nút tạm dừng hoặc tiếp tục ghi clipboard bên cạnh các bộ lọc. Chọn nhiều loại liên kết, hình ảnh và mã nguồn để xem chung. Chuyển sang mục đã ghim hoặc một bộ sưu tập sẽ đặt lại bộ lọc loại. Mỗi thẻ có nút ghim và menu riêng.

Nếu đã tạo Vault, nút khóa mở cửa sổ chính để xác thực. Sau khi mở khóa, chọn Sao chép hoặc Sao chép & Dán bên cạnh tên ứng dụng đích. Lệnh dán tự động cần quyền Trợ năng.

Nhấn chuột phải vào thẻ trong lịch sử hoặc Quick Paste. Các tùy chọn thay đổi theo loại nội dung.

- Chọn Chuyển đổi văn bản, Chuyển đổi mã màu hoặc Làm sạch liên kết để sao chép kết quả. Kết quả được thêm vào lịch sử theo chính sách lọc và xử lý trùng lặp. Chọn Chỉnh sửa để thay đổi mục gốc và bấm Lưu để ghi thay đổi.
- Hộp ghi chú tự lưu sau 200 mili giây kể từ lần gõ cuối. Nút Xong lưu ngay. Nút xóa trong hộp này chỉ xóa ghi chú.
- Dán dưới dạng văn bản thuần dùng đường dẫn với tệp và chữ đã trích xuất với ảnh có OCR. Tự động dán cần quyền Accessibility và một ứng dụng đích đã hoạt động trước ClipFlow.
- Mở Xem trước để xem ảnh, kích thước, đường dẫn, nội dung hoặc thống kê văn bản. Ảnh cục bộ có thanh phóng to. Trong Chỉnh sửa, bạn có thể vẽ, tô sáng, thêm chữ và số thứ tự, làm mờ vùng ảnh, vẽ hình chữ nhật, hình elip hoặc mũi tên, rồi lưu PNG. Thanh công cụ có chọn và di chuyển chú thích, hoàn tác, làm lại và xoay ảnh.
- Có thể mở cửa sổ chính bằng nút cửa sổ trong Quick Paste. Khi cần nhập liệu, các lệnh từ bảng nhanh sẽ mở hộp thoại trong cửa sổ chính.

## Xem trước khi dán, che dữ liệu và dán lại

- Với một mục, mở menu của thẻ → **Xem trước khi dán**. Bấm thẻ trong Quick Paste vẫn dán nhanh như trước. Khi chọn nhiều mục, **Dán tất cả** mở bảng xem trước từ lịch sử, Quick Paste và Touch Notch. Kéo nhóm chữ kèm ảnh hoặc tệp vào ô chat được ClipFlow nhận diện cũng mở bảng này. Kéo thả thông thường và sao chép trực tiếp không qua bộ che dữ liệu.
- Kiểm tra tên ứng dụng đích và dấu chọn từng mục. Trong bảng xem trước thông thường, bấm tên ứng dụng để đổi đích. ClipFlow giữ các mục đã chọn và vùng che khi đổi đích. Nếu dùng trình duyệt, kiểm tra cả tab và cuộc trò chuyện đang mở. Khi kéo thả vào ô chat, đích được cố định theo ô đã thả. Với nhóm hỗn hợp, Finder mặc định lấy tệp và ảnh, các trình soạn thảo được nhận diện như VS Code mặc định lấy chữ. Khi chọn cả hai, ClipFlow ghép các đoạn chữ bằng xuống dòng, gửi lệnh dán chữ trước rồi mới đến đính kèm. Ứng dụng đích quyết định định dạng nào được nhận. ClipFlow không bấm gửi tin nhắn. Nếu thiếu quyền dán, có thể chọn **Sao chép**.
- Bật **Che thông tin nhạy cảm** trước khi xác nhận. ClipFlow tìm các mẫu như email, số điện thoại, dãy số dài, OTP và một số khóa truy cập trên máy. Các giá trị lặp lại trong chữ dùng chung nhãn trong một lượt quét. Bấm bút chì để sửa bản chữ sắp dán. Với ảnh, Vision nhận dạng chữ và ClipFlow che cả dòng phát hiện bằng mảng đặc. Kéo trên ảnh để che thêm, dùng mũi tên để hoàn tác vùng vẽ cuối. Ảnh xuất là PNG tĩnh, chỉ giữ một khung hình. Tệp kể cả PDF và ảnh không xử lý được đều bị loại khi bật chế độ này.
- Kiểm tra kết quả trước khi dán. Nhận dạng có thể bỏ sót, đặc biệt với chữ nhỏ, mã bị tách dòng, khuôn mặt và mã QR. Bản gốc trong lịch sử không thay đổi. Bản đã xử lý được ghi vào clipboard hệ thống khi xác nhận. Ảnh đính kèm được xuất thành tệp tạm theo cơ chế hiện có của ứng dụng.
- Sau khi yêu cầu dán, bảng **Dán lại** hiện trong 90 giây. Biểu tượng máy bay giấy cho biết đã gửi lệnh, chưa xác nhận ứng dụng đích nhận được dữ liệu. Nếu chuyển ứng dụng, đổi ô nhập khi có thông tin Trợ năng, hoặc sao chép nội dung khác giữa hai lần dán, ClipFlow dừng bước tiếp theo. Kiểm tra bản nháp rồi chọn **Dán lại chữ** hoặc **Dán lại đính kèm** trên bảng này hoặc tab Clipboard của Touch Notch. Nếu vừa bỏ ảnh, hãy bấm lại vào ô soạn thảo đúng cuộc trò chuyện trước khi xác nhận. Khi trình duyệt cung cấp thông tin Trợ năng, ClipFlow có thể đưa con trỏ về ô nhập cũ trong cùng trang. Đóng bảng, khóa máy hoặc khóa lại bộ sưu tập liên quan sẽ kết thúc phiên.

## Xem trước và nhận dạng chữ

- Chọn liên kết rồi nhấn biểu tượng mắt để tải bản xem trước. Tùy chọn tự tải trong cài đặt chung mặc định tắt. Khi tải, ứng dụng liên hệ với trang đích và có thể tải ảnh bìa từ máy chủ khác. Tiêu đề, mô tả và tên trang được lưu cùng mục lịch sử và có thể tìm kiếm. Bản xem trước tự tải được dùng lại trong 7 ngày. Nút làm mới tải lại ngay. Với liên kết ảnh trực tiếp, Xem trước hiển thị ảnh, kích thước gốc và dung lượng khi tải thành công.
- Với tệp, ứng dụng hiển thị ảnh thu nhỏ của tệp còn tồn tại đầu tiên và tổng kích thước các tệp. Dùng kính lúp để mở Quick Look hoặc nút thư mục để xem trong Finder. Nếu tệp đã bị di chuyển, đường dẫn cũ vẫn còn trong lịch sử.
- Chọn ảnh rồi nhấn nút nhận dạng văn bản hoặc chọn OCR trong menu của thẻ. Vision chạy trên máy. Kết quả được lưu cùng ảnh, tách riêng với ghi chú. Ứng dụng tạo mục văn bản nếu bộ lọc lịch sử cho phép và sao chép kết quả nếu clipboard chưa thay đổi. Lần sau dùng lại kết quả đã lưu. Lưu ảnh đã chỉnh sửa sẽ xóa kết quả OCR cũ.

## Vault và tùy chọn hệ thống

Vault dùng mật khẩu riêng và không có khôi phục mật khẩu.

Trong Vault có thể tìm kiếm, ghim, sửa nội dung văn bản và ghi chú. Restore đưa mục về lịch sử thường không mã hóa.

Trong Settings → Privacy hoặc Vault → Security, bạn có thể đổi mật khẩu, bật Touch ID nếu máy hỗ trợ, chuyển toàn bộ mục về lịch sử thường hoặc bật xóa sau 5 lần sai. Tính năng xóa mặc định tắt. Hãy giữ mật khẩu vì thay đổi vân tay có thể vô hiệu hóa khóa Touch ID.

Settings → Clipboard → Image hosting cho phép lưu khóa riêng của ImgBB và FreeImage.host trong Keychain. Khi bạn xác nhận tải một ảnh lên, ứng dụng gửi ảnh đến dịch vụ đã chọn, sao chép URL và lưu vào lịch sử nếu bộ lọc cho phép. Không gửi ảnh trong Vault.

Trong Settings → Shortcuts, có thể ghi lại phím tắt mặc định cho Quick Paste (⌃V), Touch Notch (⌥Space), tìm kiếm (⌘F), ghim (⌘P) và xóa (⌦). Touch Notch bật mặc định. Tab Touch Notch trong Settings cho phép tắt hoặc chọn các tiện ích. Trong bảng, bạn có thể tìm clipboard, lọc theo mục ghim hoặc bộ sưu tập, rồi chọn một thẻ để dán vào ứng dụng trước đó.

## Đồng bộ LAN

Mở Settings → Sharing trên cả hai máy. Trước khi ghép đôi, chọn có tự động đồng bộ lịch sử hay chỉ gửi thủ công. Mặc định khi bật chia sẻ và ghép đôi, tối đa 5.000 mục thường và các bộ sưu tập sẽ được đồng bộ. Dùng Only pinned items nếu chỉ muốn gửi mục ghim. Chọn thiết bị gần đó hoặc nhập IP và cổng hiển thị trên máy nhận. Chỉ xác nhận khi hai mã 6 chữ số giống nhau. Mã hết hạn sau 60 giây. Bản Swift dùng danh tính riêng trong Keychain nên cần ghép đôi lại.

Ứng dụng dùng Bonjour, TLS và giao thức ClipFlow v2. Các lần gửi tự động sau khi kết nối có thể ghi vào clipboard hệ thống. Đồng bộ lịch sử ban đầu và thay đổi ghim không ghi clipboard. Có thể tạm dừng, ngắt, chặn hoặc quên thiết bị. Đã kiểm thử TLS qua loopback, chưa thử Bonjour trên hai máy vật lý.

## Dịch và cập nhật

Khi bạn yêu cầu dịch, ClipFlow ưu tiên gói ngôn ngữ đã cài trên macOS 26 trở lên. Nếu không dịch được trên máy, ClipFlow gửi văn bản cần dịch đến Google Dịch. Settings → About cho phép tắt kiểm tra GitHub Releases khi khởi động. Ứng dụng tìm gói clipflow-macos-swift.zip ở các bản phát hành ổn định gần đây. Có thể hủy tải trước khi cài. Khi bạn xác nhận cài đặt, ClipFlow kiểm tra SHA-256 của gói, bundle ID, phiên bản và chữ ký trước khi thay ứng dụng. Bản cài có Team ID yêu cầu chữ ký phù hợp. Bản ad hoc chỉ kiểm tra tính hợp lệ của chữ ký và dựa vào mã băm do GitHub cung cấp. Tệp có bundle ID của Flutter sẽ bị từ chối. Quá trình cài tạo bản sao lưu cạnh ứng dụng.

## AI chạy trên máy

Settings → AI cho phép chọn Apple Intelligence (macOS 26 trở lên), mở GGUF có sẵn hoặc tải mô hình từ danh mục 9 mẫu của bản Flutter. Hai mẫu Vision có tệp mmproj riêng. Mô hình tải mới nằm trong com.clipflow.native/ai_models/. Tệp mô hình có thể chiếm nhiều GB. Chỉ mở GGUF từ nguồn tin cậy.

### Tìm và thao tác trong AI Chat

Trong hội thoại không gắn mục cụ thể, bạn có thể yêu cầu tìm lịch sử trực tiếp. Các lệnh sau chạy trên máy, không cần tải mô hình.

- Nhập “Tìm các link GitHub hôm qua” để lọc theo tên miền và ngày. Nhập tiếp “ghim 2 cái đầu” để xem trước hai mục theo thứ tự vừa hiển thị.
- Nhập “Tìm đoạn JSON tôi copy hôm qua, lấy URL” để xem và sao chép từng đường dẫn. Có thể nhập tiếp “xem mục 2” hoặc “liệt kê bộ sưu tập”.
- Nhập “Tìm ảnh có chữ hóa đơn” để tìm trong nội dung và ghi chú, bao gồm văn bản OCR của ảnh.
- Nhập “Tìm các link GitHub hôm qua, ghim chúng và thêm vào collection Work” khi đã có bộ sưu tập Work.

Ứng dụng chỉ áp dụng lệnh ghim, bỏ ghim, xóa và thêm vào bộ sưu tập sau khi bạn xác nhận. Phạm vi lệnh tiếp theo là tối đa 30 mục hiển thị gần nhất. Tổng số tìm thấy có thể lớn hơn. Nếu mục đã thay đổi sau khi xem trước, hãy tìm lại. Chạm vào thẻ kết quả để sao chép. Dãy nút dưới thẻ cho phép sao chép, dán vào ứng dụng trước, ghim, thêm vào bộ sưu tập và xóa. Nút ghim và chọn bộ sưu tập trên thẻ có hiệu lực ngay. Dán tự động cần quyền Accessibility.

Dùng nút kẹp giấy để chọn một mục làm ngữ cảnh và Gỡ clipboard để trở về hội thoại chung. Menu lịch sử cho phép bắt đầu phiên mới, mở lại, đổi tên, ghim hoặc xóa phiên đã lưu. Nội dung hội thoại được lưu cục bộ, không mã hóa trong conversations.plist cùng thư mục với lịch sử. Phiên hiện tại giữ tối đa 24 tin trong 7 ngày khi mở lại. Có tối đa 20 phiên lưu riêng. Kết quả tìm kiếm được lưu theo ID. Nội dung câu hỏi và câu trả lời có thể chứa dữ liệu riêng tư. Không lưu phiên mở trực tiếp từ mục được bộ lọc nhận diện là nhạy cảm.

### Hỏi đáp với mô hình

Với mô hình đã chọn, thử “Tìm đoạn JSON rồi trích URL rồi giải thích API”. Swift phân tích câu lệnh theo mẫu, tối đa bốn bước. Khi không có kết quả phù hợp, ứng dụng dừng trước bước giải thích.

AI Chat hỗ trợ nhiều lượt. Nếu bật tìm kiếm lịch sử, ứng dụng tìm từ khóa trong tối đa 5.000 mục thường, hỗ trợ bỏ dấu và lọc theo cú pháp lịch sử. Khi macOS có mô hình ngữ nghĩa cho ngôn ngữ câu hỏi, ứng dụng kết hợp thứ hạng từ khóa với độ tương đồng vector của 120 mục đầu và tối đa 50 kết quả từ khóa. Vector chỉ được lưu trong bộ nhớ. Tối đa 8 mục được đưa vào ngữ cảnh. Nút Ask AI trên một mục cho phép tóm tắt, sửa câu, dịch, giải thích mã hoặc yêu cầu khác. Các yêu cầu GGUF chạy cục bộ. Có thể dừng sinh văn bản và giải phóng mô hình trong Settings → AI.

## Sao lưu

Bản sao lưu giữ phím tắt mở bảng nhanh, tìm kiếm, ghim, xóa và Touch Notch. Nếu có tổ hợp không hợp lệ hoặc bị trùng, ứng dụng giữ bộ phím hiện tại và báo lỗi. Trong Settings → Shortcuts, dùng Khôi phục mặc định để đặt lại toàn bộ phím.

Settings → Storage có giới hạn số mục, dung lượng ước tính và số ngày lưu. ClipFlow áp dụng giới hạn khi mở lịch sử hoặc lưu nội dung mới. Hai lệnh xóa thủ công giữ nguyên bộ sưu tập và Vault.

Trong Settings → Storage, đặt mật khẩu rồi chọn Export .clipflow. Bản sao có thể gồm lịch sử thường, ảnh, ghim và bộ sưu tập. Import .clipflow hỗ trợ cấu hình v1 và lịch sử mã hóa v2, gộp theo ID. Không xuất nội dung Vault, khóa API, danh tính ghép đôi hay tệp mô hình. Một số cài đặt riêng của từng nền tảng chưa được chuyển. Xác nhận nhập có thể bật theo dõi clipboard và chia sẻ LAN theo cấu hình đã lưu.

## Phạm vi

Ứng dụng Swift có hướng dẫn năm bước, 25 màu nhấn và giao diện tiếng Việt, Anh, Đức, Nhật, Hàn, Trung giản thể. Một số thông báo và tùy chọn vẫn dùng tiếng Anh. Các công cụ chỉnh sửa, tác nhân AI, tìm kiếm ngữ nghĩa, bản địa hóa và một số tùy chỉnh vẫn chưa đầy đủ như bản Flutter.

## Kiểm tra

```sh
xcodebuild -scheme ClipFlow -derivedDataPath .build -destination 'platform=macOS' test
xcodebuild -scheme ClipFlow -derivedDataPath .build -configuration Release build
Scripts/package-release.sh
```

Bản build cục bộ nằm ở .build/Build/Products/Release/ClipFlow.app. Dự án dùng chữ ký ad hoc cho phát triển.

Trên macOS 27.3 trở lên, mở Tổng quan → Quyền hệ thống → Mở Cài đặt hệ thống từ bản ClipFlow đang chạy. Bấm **+**, chọn ClipFlow trong danh sách ứng dụng vừa yêu cầu quyền rồi chọn **Ghi đè biện pháp bảo vệ hệ thống** để dùng Quick Paste trong mọi ứng dụng. Nếu cấp quyền cho một bản ký ad hoc, macOS có thể yêu cầu cấp lại quyền sau khi build hoặc cập nhật. Khi kiểm thử qua nhiều bản build, dùng cùng một danh tính ký mã với tùy chọn `CODE_SIGN_IDENTITY` của `xcodebuild`.

Gói ZIP cục bộ nằm ở `.build/distribution/clipflow-macos-swift.zip`. Script kiểm tra chữ ký, hai kiến trúc và in SHA-256 của gói.

## Khóa bảng và chọn nhiều

- Mở menu … của bảng, chọn **Khóa bảng**, nhập hai lần mật khẩu riêng (tối thiểu 6 ký tự) và tùy chọn Touch ID. Để đổi mật khẩu, xác thực để gỡ khóa rồi đặt lại. Bảng tự khóa khi rời bảng hoặc chuyển ứng dụng.
- Khóa là giới hạn truy cập trong giao diện trên máy này. Dữ liệu lịch sử vẫn lưu theo định dạng thường. Dùng Vault nếu cần mã hóa dữ liệu trên đĩa. Các mục trong bảng được bảo vệ không xuất hiện trong lịch sử chung, AI, MCP, bản sao lưu mới hay đồng bộ LAN gửi đi. Bản sao cũ không bị thu hồi. Nếu một mục thuộc nhiều bảng có khóa, mở bất kỳ bảng có khóa chứa mục đó sẽ cho phép xem mục.
- Trong cửa sổ Control-V hoặc Touch Notch, nhấn biểu tượng chọn nhiều rồi chọn các thẻ. Shift chọn một khoảng. Chọn sao chép, dán hoặc kéo từ một thẻ đã chọn. Các thẻ được gửi theo thứ tự hiển thị. Các đoạn văn bản được nối bằng xuống dòng, kể cả khi xen giữa là ảnh hoặc tệp. Việc nhận nhiều tệp hoặc ảnh tùy ứng dụng đích.

## Dán chữ kèm ảnh và tệp vào ô chat

Đặt con trỏ trong ô chat, nhấn Control-V, chọn nhiều mục rồi nhấn Enter hoặc **Dán tất cả**. Kiểm tra bản xem trước và xác nhận **Dán mục đã chọn**. Khi nhận diện Zalo, Telegram, ChatGPT hoặc Codex, ClipFlow dán văn bản trước và dán nhóm tệp sau khoảng 0,4 giây. Giữ con trỏ trong cùng ô cho đến khi tệp xuất hiện. ClipFlow không nhấn gửi. Trong trình duyệt, dùng mũi tên cạnh nút dán và chọn **Dán vào chat**. Menu cũng cho phép chỉ dán chữ hoặc chỉ dán tệp.

**Sao chép tất cả** đưa cả chuỗi văn bản và danh sách tệp vào clipboard. Khi kéo nhóm có cả chữ và tệp vào ô soạn tin nhắn, chờ viền sáng rồi thả. ClipFlow dùng quyền Trợ năng của macOS để nhận diện và đặt tiêu điểm đúng ô. ClipFlow dán chữ và đính kèm tệp như khi chọn **Dán tất cả**. Nếu không có viền sáng hoặc khi dùng ⌘V thủ công, ứng dụng đích quyết định nhận định dạng nào. Dùng **Dán vào chat** nếu ứng dụng chỉ nhận một định dạng.

## Hàng đợi, mẫu và công cụ lịch sử

Với một thẻ, mở menu bằng chuột phải hoặc dấu ba chấm. Khi chọn nhiều thẻ trong cửa sổ chính, Quick Paste hay Touch Notch, mở nút mũi tên tròn cạnh nút dán.

- **Thêm vào hàng đợi** giữ thứ tự hiển thị, mỗi ID chỉ có một lần. Trong tab clipboard của Touch Notch, kiểm tra tiến độ, mục tiếp theo và tên ứng dụng đích cạnh mũi tên, chọn Dán tiếp, quay lại, bỏ qua hoặc hoán đổi hai mục kế tiếp. Bấm chỉ số tiến độ để sắp xếp hoặc xóa từng mục. Nếu tắt Notch, mở Hàng đợi dán ở thanh bên. Hàng đợi chỉ nằm trong bộ nhớ và không lấy mục trong bảng khóa. Dán tiếp chuyển con trỏ sau khi đã gửi lệnh dán. Quay lại không xóa nội dung đã dán trong app khác. Phím ⌘V giữ nguyên hành vi hệ thống.
- **Bộ sưu tập thông minh** → **Lưu tìm kiếm** ở thanh bên lưu biểu thức trong ô tìm kiếm, ví dụ `host:github.com type:url` hoặc `app:Safari has:ocr`. Đặt tên, xem vài kết quả rồi lưu. Bấm tên để áp dụng lại truy vấn trên lịch sử thường. Kết quả cập nhật theo lịch sử. Nhấn chuột phải để sửa hoặc xóa. Các nút lọc riêng ngoài ô tìm kiếm không được lưu cùng biểu thức.
- **Mẫu động** cho phép nhập tên người nhận `{name}`, địa chỉ `{address}`, ngày trên máy `{date}`, các đoạn chữ đã chọn `{clipboard}` và nhóm ảnh `{image}`. Bấm Chọn nội dung để thay lựa chọn. Ảnh được đính kèm riêng. Tên và địa chỉ nhập trong ô điền mẫu chỉ dùng cho lần này. Chọn Xem trước khi dán để kiểm tra và che thông tin. Câu tìm kiếm và phần thân mẫu lưu cục bộ trong `clipboard-tools.plist`, không mã hóa và không đồng bộ. Không nhập bí mật trực tiếp vào mẫu lưu.
- **Dán theo định dạng** trên thẻ chữ cho phép chọn Bản gốc, HTML, RTF hoặc Markdown. Menu con Sao chép chỉ ghi clipboard. ClipFlow giữ HTML và RTF từ lần sao chép mới nếu tổng dung lượng hai định dạng không quá 2 MiB. Hai bản này có thể chứa liên kết và thông tin không hiện trong chữ thuần. Chúng lưu cùng lịch sử cục bộ và bị loại khi sửa chữ hoặc dùng bản đã che. Nếu không có định dạng gốc, ứng dụng dùng chữ thuần để tạo HTML hoặc RTF. Markdown hỗ trợ liên kết, khối mã và một số kiểu chữ thông dụng. Ứng dụng đích quyết định nhận định dạng nào.
- **So sánh hai mục** hiện khi chọn đúng hai mục chữ. Mặc định so từ mục dưới lên mục trên. Có thể đảo chiều, sao chép riêng các dòng thêm hoặc xóa và tắt chế độ bỏ qua thứ tự khóa JSON. Nếu một bên không phải đối tượng hay mảng JSON hợp lệ, ứng dụng so theo dòng. Giới hạn tổng cộng 512.000 byte đầu vào và 4.000 dòng sau định dạng.

## Quyền AI tạm thời

Chọn các thẻ văn bản trong lịch sử thường → Quyền AI tạm thời → xem lại dữ liệu → Cho phép 10 phút. Mở Cấu hình công cụ và dùng cấu hình có biến môi trường `CLIPFLOW_ACCESS_TOKEN` trong công cụ cần cấp quyền. Kết nối lại MCP sau khi thay cấu hình. Không cần bật quyền tìm kiếm toàn bộ trước đó. Mọi công cụ có mã phiên đều có thể tìm trong các mục được chọn. Không chia sẻ mã hoặc đưa cấu hình vào Git.

Mỗi phiên dùng mã riêng. Trong phiên, kết nối không kèm mã không đọc được lịch sử. Có thể thu hồi từ thanh bên hoặc Cài đặt → Chia sẻ. Phiên kết thúc khi hết hạn, thoát ứng dụng, máy ngủ, khóa màn hình, đổi người dùng hoặc mục đã chọn thay đổi hay không còn công khai. ClipFlow không tự khôi phục quyền tìm kiếm toàn bộ. Thu hồi không xóa dữ liệu công cụ đã nhận. Gỡ cấu hình có mã cũ khi dùng xong.

## MCP cục bộ cho toàn bộ lịch sử thường

Mở Cài đặt → Chia sẻ và bật MCP (mặc định tắt). Sao chép cấu hình JSON cho Claude Code hoặc Cursor, hoặc mục TOML cho Codex từ giao diện. Đường dẫn trỏ tới tệp thực thi ClipFlow trên máy. Giữ ClipFlow chạy và khởi động lại kết nối MCP sau khi thêm cấu hình.

Công cụ chỉ đọc `search_clipboard` nhận `query` (1–256 ký tự) và `limit` (1–25, mặc định 10). Kết quả gồm đoạn văn bản khớp, loại và thời điểm. Tìm kiếm bỏ qua ảnh, tệp, Vault, các bảng có khóa và nội dung bị bộ lọc nhạy cảm phát hiện. Bộ lọc có thể bỏ sót bí mật. Khi bật, ứng dụng trong cùng phiên đăng nhập có thể gửi yêu cầu qua IPC cục bộ. ClipFlow không mở cổng mạng cho MCP. Công cụ AI có thể chuyển kết quả tới nhà cung cấp của nó. Tắt MCP để ngừng chia sẻ ngay.
