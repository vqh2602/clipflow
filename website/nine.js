(() => {
  const chapters = [
    [
      "Smart Paste Preview",
      "Xem trước khi dán",
      "Chọn nhiều → Dán tất cả. Kiểm tra ứng dụng đích, bỏ chọn mục thừa rồi bấm Dán mục đã chọn.",
      "Preview a paste",
      "Select Multiple → Paste All. Check the destination, deselect unwanted items and paste the selection.",
    ],
    [
      "Paste Recovery",
      "Dán lại riêng ảnh bị thiếu",
      "Bấm vào ô chat cũ. Trong bảng Dán lại, chọn Dán lại đính kèm, chỉ đánh dấu ảnh còn thiếu rồi xác nhận.",
      "Recover a missing image",
      "Refocus the original chat. In the retry panel choose Retry Attachments, select only the missing image and confirm.",
    ],
    [
      "Privacy Redaction",
      "Che thông tin nhạy cảm",
      "Trong Xem trước khi dán, bật Che thông tin nhạy cảm. Rà lại chữ và kéo trên ảnh để che thêm vùng bị bỏ sót.",
      "Hide private details",
      "Enable redaction in the paste preview. Review the text and drag across images to cover any missed areas.",
    ],
    [
      "Temporary AI Access",
      "Quyền AI tạm thời",
      "Chọn văn bản → Quyền AI tạm thời → Cho phép 10 phút. Mở Cấu hình công cụ, đặt mã phiên trong cấu hình MCP của Codex hoặc Claude Code rồi kết nối lại. Giữ kín mã.",
      "Grant temporary AI access",
      "Select text → Temporary AI Access → Allow for 10 minutes. Use the private MCP configuration in Codex or Claude Code and reconnect. Keep the token secret.",
    ],
    [
      "Paste Queue",
      "Hàng đợi dán trên Notch",
      "Chọn thẻ → Thêm vào hàng đợi. Đặt con trỏ vào ô cần điền, nhấn ⌥ Space → Clipboard → Dán tiếp. Bấm số tiến độ để đổi thứ tự.",
      "Queue clips on the Notch",
      "Select clips → Add to Queue. Focus the field, press ⌥ Space → Clipboard → Paste Next. Click the progress counter to reorder.",
    ],
    [
      "Smart Collections",
      "Bộ sưu tập thông minh",
      "Cửa sổ chính → Bộ sưu tập thông minh → Lưu tìm kiếm. Đặt tên, nhập type:url host:github.com rồi lưu để theo dõi các liên kết GitHub.",
      "Save a live search",
      "Main window → Smart Collections → Save Search. Name it and enter type:url host:github.com to collect GitHub links.",
    ],
    [
      "Paste as Format",
      "Dán theo định dạng",
      "Bấm chuột phải vào thẻ chữ → Dán theo định dạng… → chọn Bản gốc, HTML, RTF hoặc Markdown. Chọn Sao chép nếu muốn dán sau.",
      "Choose a format",
      "Right-click a text clip → Paste as Format → Original, HTML, RTF or Markdown. Use Copy to paste later.",
    ],
    [
      "Dynamic Templates",
      "Mẫu động",
      "Cửa sổ chính → Mẫu động. Chèn {name}, {date}, {clipboard} hoặc {image}. Điền tên, bấm Chọn nội dung rồi Xem trước khi dán.",
      "Fill in a template",
      "Main window → Dynamic Templates. Insert {name}, {date}, {clipboard} or {image}. Fill in the name, choose content and preview.",
    ],
    [
      "Clipboard Diff",
      "So sánh hai mục",
      "Chọn đúng hai thẻ chữ → So sánh hai mục. Với JSON, bật Bỏ qua thứ tự khóa JSON. Bấm Sao chép thay đổi để lấy các dòng khác nhau.",
      "Compare two clips",
      "Select exactly two text clips → Compare Two Items. Ignore JSON key order if needed, then copy the changed lines.",
    ],
  ];
  const root = document.querySelector("#new");
  const video = root.querySelector("video");
  const en = document.documentElement.lang === "en";
  if (en) video.textTracks[0].mode = "showing";
  const list = root.querySelector(".nine-list");
  const duration = 7;
  const buttons = chapters.map(([name], i) => {
    const button = document.createElement("button");
    const count = document.createElement("span");
    count.textContent = String(i + 1).padStart(2, "0");
    const time = document.createElement("small");
    time.textContent = "0:" + String(i * duration).padStart(2, "0");
    button.append(count, name, time);
    button.onclick = () => {
      video.currentTime = i * duration + 0.56;
      update(i);
      video.play().catch(() => {
        video.controls = true;
      });
      if (video.getBoundingClientRect().top < 0)
        video.scrollIntoView({ block: "center" });
    };
    list.append(button);
    return button;
  });
  let previous = -1;
  function update(i) {
    if (i === previous) return;
    buttons[previous]?.removeAttribute("aria-current");
    buttons[i].setAttribute("aria-current", "true");
    root.querySelector(".nine-tip strong").textContent =
      chapters[i][en ? 3 : 1];
    root.querySelector(".nine-tip p").textContent = chapters[i][en ? 4 : 2];
    previous = i;
  }
  const sync = () =>
    update(
      Math.min(chapters.length - 1, Math.floor(video.currentTime / duration)),
    );
  video.addEventListener("timeupdate", sync);
  video.addEventListener("seeked", sync);
  sync();
})();
