# ClipFlow so với các ứng dụng clipboard

Rà soát ngày 01/01/2027 · Trọng tâm là macOS Native trong thư mục làm việc, gồm cả thay đổi chưa commit trên nền `6d63ec3`. Các đường dẫn mã bên dưới tương ứng với trạng thái này. Bản Flutter và mobile chỉ được kiểm tra bổ sung. Đây là đối chiếu mã tĩnh với tài liệu, changelog và phản hồi công khai. Chưa cài thử đối thủ hay kiểm thử liên ứng dụng. “Chưa thấy” chỉ áp dụng cho phạm vi đã xem. Xếp hạng ưu tiên là đánh giá sản phẩm, chưa có số liệu sử dụng thực tế của ClipFlow.

## Kết luận

Nên đầu tư vào tình huống người dùng đã copy nhiều thứ và cần dán đúng phần vào đúng nơi. Ví dụ, một lập trình viên chọn mô tả lỗi, log, hai ảnh và tệp cấu hình. ClipFlow cho xem những gì sẽ được đưa vào Zalo, Slack hoặc Claude, che cùng một email trong log và ảnh, rồi cho dán riêng phần đính kèm nếu bị ngắt. Đây là giả thuyết khác biệt mạnh nhất trong mẫu khảo sát. Từng bước riêng lẻ đều có đối thủ.

Bản đầu nên làm được việc nhỏ hơn nhưng hữu ích ngay cả khi người dùng không bật AI. Hiện trước nội dung đích sẽ nhận, cảnh báo phần bị bỏ qua, giữ lựa chọn để thử lại và tạo hàng đợi từ lịch sử có sẵn.

## 1. Các đối thủ đã làm được gì?

| Sản phẩm và nguồn trực tiếp | Tính năng có bằng chứng công khai | Ý nghĩa với ClipFlow |
|---|---|---|
| [Apple Spotlight](https://support.apple.com/en-euro/guide/mac-help/mchl40d5b86b/27/mac/27), [Windows](https://support.microsoft.com/en-us/windows/apps/using-the-clipboard) | Hệ điều hành đã có lịch sử clipboard. Windows có ghim và đồng bộ. | Cần chứng minh giá trị sau bước tìm lại. |
| [Paste – changelog](https://pasteapp.io/updates), [Stack](https://pasteapp.io/help/using-paste-stack) | Năm 2026 có MCP ngày 02/06, gợi ý theo ngữ cảnh 28/09, nâng cấp Stack 17/11 và khóa pinboard 15/12. Stack tạo được từ lịch sử, đổi thứ tự, dán tất cả, hoàn tác trong hàng đợi. | Không nên quảng bá MCP, gợi ý AI, khóa bộ sưu tập hay tạo hàng đợi từ lịch sử là độc quyền. |
| [Raycast](https://manual.raycast.com/clipboard-history), [biến trong mẫu](https://manual.raycast.com/dynamic-placeholders) | Giữ nhiều định dạng gốc, chọn định dạng khi dán, dán tuần tự, mẫu có biến. | Khoảng cách đáng chú ý khi sao chép bảng, văn bản có liên kết. |
| [Alfred](https://www.alfredapp.com/help/features/clipboard/), [mẫu động](https://www.alfredapp.com/blog/tips-and-tricks/dynamic-placeholders-5-content-types/) | Gộp nội dung và chèn các mục clipboard vào mẫu. | Mẫu ghép nhiều mục đã có tiền lệ. |
| [PastePal](https://docs.indiegoodies.com/pastepal/Mac/queue), [App Store](https://apps.apple.com/us/app/clipboard-manager-pastepal/id1503446680) | Hàng đợi trên Mac, bàn phím và tiện ích chia sẻ trên iOS, iCloud. | Đánh giá mobile bằng số bước lấy và dán lại clip. |
| [CleanClip](https://www.cleanclip.cc/), [Clipory](https://clipory.app/features) | Danh sách thông minh, bộ sưu tập theo điều kiện, thao tác nhiều mục. | Tận dụng cú pháp tìm kiếm có sẵn để lưu bộ lọc. |
| [Maclip](https://www.maclip.cc/) | Quy tắc theo ứng dụng đích, dán nhiều trường với Tab hoặc Return. | Điền form cơ bản đã có. Cho người dùng tự chuyển trường trước khi cân nhắc tự động hóa. |
| [Pastily](https://www.pastily.app/) | Notch hiển thị hàng đợi và đếm ngược tự xóa. Có bản Mac, Windows và Linux. | Dùng notch để hiện tiến độ, phần còn thiếu và thao tác tiếp tục. |
| [ShotRack](https://www.shotrack.app/), [hướng dẫn Claude](https://www.shotrack.app/guides/paste-screenshots-into-claude/) | Gom nhiều ảnh chụp và chữ, dán vào Claude, hỗ trợ đọc qua MCP. | Đối thủ gần nhất với luồng gom ảnh và log. Cần kiểm chứng riêng Zalo, Slack, tệp thật và xử lý gián đoạn. |
| [Clip 4 Breakfast](https://clip4breakfast.app/) | Gom tối đa 20 mục thành Markdown, ước lượng token, xem lại nội dung đã che. Tài liệu mô tả đường dẫn tệp và metadata ảnh. | Bản tóm tắt Markdown khác với đính kèm ảnh và tệp thật. Nên cho chọn rõ hai cách. |
| [ClipBuddy](https://clipbuddyapp.com/features) | Tìm theo nghĩa, OCR, AI trên máy, hàng đợi, phát hiện và che vùng nhạy cảm trong ảnh bằng mảng đặc. | Che từng ảnh cũng đã có. Cơ hội là xử lý nhất quán cả chữ và nhiều ảnh trong cùng lượt dán. |
| [Paste MCP](https://pasteapp.io/help/paste-mcp), [PastePaw](https://pastepaw.com/), [Pastea](https://pastea.app/blog/connect-clipboard-to-ai-tools-with-mcp) | Paste duyệt từng công cụ. PastePaw cấp quyền theo token. Pastea có token riêng và loại mục đã che. | Ưu tiên phạm vi cấp quyền và thu hồi trước khi thêm lệnh ghi. |
| [CopyQ](https://copyq.readthedocs.io/en/latest/command-examples.html), [Ditto](https://ditto-cp.sourceforge.io/) | CopyQ xử lý tự động bằng lệnh. Ditto lưu cả định dạng tùy chỉnh. | Quy tắc đơn giản nên dùng được mà không cần viết mã. |
| [PowerToys Advanced Paste](https://learn.microsoft.com/windows/powertoys/advanced-paste) | Dán Markdown, JSON, tệp và chuyển đổi bằng AI. | Thêm nhiều bộ chuyển đổi đơn lẻ khó tạo lợi thế trên Windows. |
| [CrossPaste](https://crosspaste.com/en/), [LinkBoard](https://github.com/wanghongenpin/linkboard/blob/main/README.en.md) | Đa nền tảng. LinkBoard mô tả LAN, Bluetooth và WebRTC. | Đồng bộ LAN có đối thủ. Cần kiểm chứng độ tin cậy với hai thiết bị thật. |
| [Textly](https://www.macthru.com/textly) | OCR giữ hàng và cột để dán vào bảng tính. | Nếu làm cho bán hàng, thử gom nhiều tin nhắn rời thành một hàng thay vì chỉ đọc bảng có sẵn. |

### Phản hồi người dùng có thể chuyển thành bài kiểm thử

- [Thảo luận về hàng đợi trên r/macapps](https://www.reddit.com/r/macapps/comments/1h9pevg/) nêu bất tiện khi phải bật chế độ trước lúc copy hoặc nhớ thứ tự ngược. Thử cho người dùng copy xong mới quyết định dán ba mục cũ nhất trước. Paste đã bổ sung tạo Stack từ lịch sử, nên phản hồi cũ không phản ánh đầy đủ bản hiện tại.
- [Maccy #239](https://github.com/p0deje/Maccy/issues/239) mô tả việc gom nhiều nội dung đã copy để dán chung. [Maccy #1580](https://github.com/p0deje/Maccy/issues/1580) đề nghị dán Markdown. Dùng làm tình huống thử, không suy ra tỷ lệ nhu cầu hay trạng thái tính năng hiện tại.

## 2. Đối chiếu mã ClipFlow

| Đã có trong Native | Giới hạn quan sát được và việc có thể làm tiếp |
|---|---|
| [ClipboardSelection](../Native/Sources/HistoryUI.swift#L92) phân biệt Finder, trình soạn thảo, chat và đích khác. [ChatDrop](../Native/Sources/ChatDrop.swift#L23) nhận diện một số trang chat, gồm Zalo Web, Claude, Gemini và ChatGPT. | Chọn chữ kèm ảnh có thể chỉ lấy tệp vào Finder hoặc chỉ lấy chữ vào VS Code. Hiện số mục sẽ bỏ qua trước khi dán. Nhận diện trang khi kéo thả không có nghĩa mọi lần dán vào trình duyệt đều nhận ra trang. |
| [Store](../Native/Sources/Store.swift#L425) dán chữ rồi đính kèm. [Bước sau](../Native/Sources/Store.swift#L674) đợi 400 ms, kiểm tra app, clipboard và ô nhập khi có thông tin focus. | Có thể dừng giữa chừng. Gửi phím dán chưa chứng minh ứng dụng đã nhận hoặc tải tệp xong. Cần hiển thị trạng thái và cho thử lại từng phần. |
| [Đọc clipboard](../Native/Sources/Store.swift#L260) xử lý tệp, ảnh và chuỗi. [Transform](../Native/Sources/Transform.swift) có xử lý ô bảng và danh sách. | Chưa thấy lưu riêng HTML và RTF của cùng lần copy trong luồng này. Khi chỉ còn chuỗi, khó phục hồi liên kết và cấu trúc bảng. |
| [OCR](../Native/Sources/TextRecognition.swift), [trình sửa ảnh](../Native/Sources/ImageEditor.swift), [lọc nhạy cảm](../Native/Sources/Policy.swift#L37). | OCR hiện nối chữ thành chuỗi, mất tọa độ. Để che tự động cần giữ vùng nhận dạng và tạo ảnh xuất mới. Lọc lúc ghi lịch sử không thay thế kiểm tra bản sắp dán. |
| [Agent](../Native/Sources/AgentPipeline.swift), [truy xuất](../Native/Sources/Retrieval.swift) và [hướng dẫn](../Native/README.md) có truy vấn nối tiếp bằng tiếng Việt, xác nhận thao tác, dùng mô hình trên máy khi cần. | Lệnh theo mẫu có giới hạn. Nên cho lưu truy vấn thành danh sách động, rồi chọn kết quả dán hoặc tạo mẫu. |
| [MCP](../Native/Sources/ClipboardMCP.swift#L22) tìm văn bản đủ điều kiện trong publicLibrary, tối đa 25 kết quả, mỗi đoạn tối đa 2.000 ký tự. [Công tắc](../Native/Sources/ClipboardMCP.swift#L105) bật hoặc tắt dịch vụ. | Chưa thấy duyệt từng công cụ, giới hạn theo nhóm người dùng vừa chọn hoặc tự hết hạn trong luồng này. Máy chủ cục bộ không đảm bảo công cụ nhận dữ liệu cũng xử lý cục bộ. |
| [CollectionLock](../Native/Sources/CollectionLock.swift) lưu thông tin xác thực và lọc mục khỏi thư viện công khai. [Vault](../Native/Sources/Vault.swift) là cơ chế riêng. | Khóa bộ sưu tập không đồng nghĩa mã hóa nội dung như Vault. [README Native](../Native/README.md) ghi lịch sử thường và hội thoại không mã hóa. [Dịch](../Native/Sources/Translation.swift) có đường gửi Google. Nên giải thích ngay trước khi chuyển ra ngoài, thêm tùy chọn chỉ dịch trên máy. |
| [Các test hiện có](../Native/Tests/HistoryUITests.swift#L1102) bao gồm MCP, dữ liệu hỗn hợp và nhận diện ô chat. | Đây là bằng chứng có mã kiểm thử, chưa chứng minh thao tác thật trên từng phiên bản ứng dụng. |

## 3. Thứ tự phát triển đề xuất

| Ưu tiên | Trải nghiệm | Chi phí tương đối và tiêu chí nghiệm thu |
|---|---|---|
| P0 | **Xem trước và tiếp tục dán**. Chọn 1 log, 2 ảnh và 1 PDF. Hiện “Slack · 1 đoạn chữ + 3 tệp” hoặc “VS Code · chỉ dán chữ · bỏ qua 3 tệp”. Cho chọn lại chế độ. | Vừa. Đổi app giữa hai bước phải dừng. Giữ nút “Dán riêng tệp” để người dùng xác nhận lại đích. Không tự gửi tin, không tự dán lại chữ, không ghi đè nội dung vừa copy. |
| P0 | **Hàng đợi từ lịch sử**. Chọn nhiều thẻ, đảo thứ tự, kéo sắp xếp, dán tiếp, bỏ qua, quay lại. Notch hiện “2/5 · tiếp theo là địa chỉ”. | Vừa. Phím riêng, giữ nguyên ⌘V mặc định. Quay lại chỉ thay đổi hàng đợi. Khi đích thay đổi, chờ người dùng tiếp tục. |
| P0 nếu phát hành MCP | **Chia sẻ có thời hạn**. Chọn ba mục, xem chính xác đoạn chữ được chia sẻ, cấp cho một công cụ trong 10 phút hoặc một lượt đọc. | Vừa đến lớn. Mục thứ tư, mục khóa, Vault và nội dung thêm sau đều ngoài phạm vi. Thu hồi khi hết hạn, khóa máy hoặc người dùng hủy. Không hứa thu hồi bản công cụ đã đọc. |
| P1 | **Che đồng thời chữ và ảnh**. Cùng một email trong log và ảnh được gán cùng nhãn “EMAIL_1”. Cho người dùng sửa vùng che. | Lớn. Bắt đầu với chữ, sau đó ảnh. Xuất PNG đã che bằng mảng đặc, không kèm OCR hay bản gốc. PDF chưa xử lý phải hiện “Chưa kiểm tra” và bỏ chọn mặc định. Không đưa bản gốc trở lại clipboard trong luồng dán đã che. |
| P1 | **Giữ định dạng gốc**. Thử với bảng Excel, liên kết từ trình duyệt, đoạn văn từ Notes. Chọn gốc, chữ thuần hoặc Markdown. | Lớn. Giới hạn dung lượng, không tải tài nguyên ngoài khi xem trước. Bản đã che chỉ xuất định dạng đã kiểm tra. Kiểm thử riêng lưu trữ, sao lưu và đồng bộ. |
| P1 | **Lưu tìm kiếm thành danh sách động**. Ví dụ `host:github.com`, `app:Safari type:url`. | Nhỏ đến vừa. Tái sử dụng bộ lọc hiện có, chỉ lưu truy vấn, không sao chép dữ liệu. Mục khóa biến mất ngay khi khóa lại. |
| P2 | **Mẫu trả lời có biến**. Ghép tên, mã đơn, ngày, đường dẫn và ảnh hướng dẫn. | Vừa. Dữ liệu thiếu hiển thị ô nhập, không âm thầm lấy clip gần nhất. Lưu cấu trúc mẫu riêng với thông tin khách. |
| P2 | **Tin nhắn tiếng Việt thành hàng dữ liệu**. Chọn tin Zalo và ảnh đơn hàng, xem trước tên, số điện thoại, địa chỉ, mã đơn, tiền thu hộ rồi dán TSV vào Sheets. | Lớn. Cho xem nguồn từng ô, giữ số 0 đầu, để trống trường thiếu, đánh dấu xung đột và ngăn dữ liệu bị hiểu là công thức. Thử trước với dữ liệu giả. |
| P2 | **So sánh hai lần copy**. Chọn hai JSON, bỏ qua thứ tự khóa, làm nổi trường đổi và sao chép riêng phần khác. | Vừa. Giữ thứ tự mảng, phân biệt null với trường bị xóa. Khi JSON lỗi thì so theo dòng. |
| P2 | **Mobile**. Thử Share Extension trên iOS và nhận chia sẻ trên Android. Gửi vào hàng đợi trên Mac mà không thay clipboard đang dùng. | Lớn. Kiểm thử hai máy thật, mất mạng, gửi trùng, thiết bị khóa và hủy ghép đôi. Không hứa ghi nền liên tục. |

## 4. Cách kiểm chứng trước khi mở rộng

1. Dùng cùng bộ dữ liệu giả gồm một mô tả, một log có email, hai ảnh có cùng email và một PDF. So sánh thao tác thủ công, ClipFlow hiện tại và nguyên mẫu. Ghi thời gian, số lần đổi cửa sổ, phần bị thiếu hoặc lặp và số lần phải làm lại. Không ghi nội dung clipboard thật.
2. Thử riêng Zalo Desktop, Zalo Web, Slack, Claude Web, ChatGPT và Codex. Với mỗi đích, kiểm tra phím tắt và kéo thả. Đối chiếu bằng mắt nội dung trong bản nháp. Không ấn gửi. Dùng Finder và VS Code làm đối chứng cho trường hợp bỏ bớt định dạng.
3. Ngắt giữa hai bước bằng đổi app, đổi ô nhập, copy mới, thu hồi quyền Trợ năng và xóa tệp nguồn. Nếu đích không rõ thì dừng, cho chọn lại. Phân biệt “đã yêu cầu dán” với “đã nhận”.
4. Thử hàng đợi với năm trường, bỏ qua trường thứ ba, quay lại rồi dán tiếp. Đo lỗi sai thứ tự. Chỉ mở rộng tự động điền nếu nhanh hơn và không tăng lỗi.
5. Thử hai nhóm riêng. Với lập trình viên, ưu tiên báo lỗi kèm ảnh và giới hạn quyền AI. Với bán hàng, ưu tiên Zalo sang Sheets. Chưa có bằng chứng để kết luận nhóm nào sẽ trả phí cao hơn.

**Nếu chỉ làm một bản nâng cấp**, chọn xem trước theo đích và dán lại riêng phần còn thiếu. Đây là cải tiến tận dụng ngay mã đang có và cho phép kiểm chứng giá trị trước khi đầu tư vào OCR theo vùng hoặc mô hình mới.
