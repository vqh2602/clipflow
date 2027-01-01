const { createCanvas, loadImage } = require("@napi-rs/canvas"),
  fs = require("fs"),
  { once } = require("events");
const canvas = createCanvas(1920, 1080),
  g = canvas.getContext("2d"),
  white = "#fff",
  ink = "#192137",
  gray = "#616c84",
  blue = "#235fea",
  green = "#08785d";
const titles = [
  "Smart Paste Preview",
  "Paste Recovery",
  "Privacy Redaction",
  "Temporary AI Access",
  "Paste Queue",
  "Smart Collections",
  "Paste as Format",
  "Dynamic Templates",
  "Clipboard Diff",
];
const captions = [
  "Chọn đúng nội dung trước khi dán",
  "Dán bù ảnh, giữ nguyên lời nhắn",
  "Che thông tin riêng trên chữ và ảnh",
  "Chia sẻ hai đoạn chữ trong 10 phút",
  "Điền từng ô ngay từ Notch",
  "Lưu bộ lọc để tìm lại liên kết",
  "Chuyển đoạn mã sang Markdown",
  "Điền tên và ngày vào mẫu có sẵn",
  "Tìm thay đổi giữa hai bản JSON",
];
const paths = [
  "Chọn nhiều   ›   Dán tất cả",
  "Dán lại   ›   Dán lại đính kèm",
  "Xem trước khi dán   ›   Che thông tin nhạy cảm",
  "Chọn nhiều   ›   Quyền AI tạm thời",
  "Thêm vào hàng đợi   ›   ⌥ Space   ›   Clipboard",
  "Bộ sưu tập thông minh   ›   Lưu tìm kiếm",
  "Chuột phải   ›   Dán theo định dạng…",
  "Cửa sổ chính   ›   Mẫu động",
  "Chọn hai mục chữ   ›   So sánh hai mục",
];
const screens = [
  "Xem trước khi dán",
  "Dán lại  ·  Vivaldi",
  "Xem trước khi dán",
  "Quyền AI tạm thời",
  "Hàng đợi dán",
  "Bộ sưu tập thông minh",
  "Dán theo định dạng…",
  "Mẫu động",
  "So sánh hai mục",
];
const actions = [
  "Dán mục đã chọn",
  "Dán lại đính kèm",
  "Che thông tin nhạy cảm",
  "Cho phép 10 phút",
  "Dán tiếp",
  "Lưu tìm kiếm",
  "Markdown",
  "Xem trước khi dán",
  "So sánh hai mục",
];
const result = [
  "Vivaldi   ·   1 ảnh",
  "Đã thêm lại 1 ảnh",
  "Đã che 3 vị trí",
  "Thu hồi",
  "Dán tiếp",
  "Đã lưu",
  "Markdown",
  "Dán mục đã chọn",
  "Sao chép thay đổi",
];
const bg = [
  "sea",
  "sunset",
  "forest",
  "cosmos",
  "city",
  "gold",
  "snow",
  "cafe",
  "sea",
];
let images = {};
function box(x, y, w, h, r, c) {
  g.fillStyle = c;
  g.beginPath();
  g.roundRect(x, y, w, h, r);
  g.fill();
}
function label(
  t,
  x,
  y,
  s = 26,
  c = ink,
  b = 500,
  align = "left",
  font = "SF Pro Display",
) {
  g.font = b + " " + s + 'px "' + font + '", "Arial"';
  g.textAlign = align;
  g.fillStyle = c;
  g.fillText(t, x, y);
}
function dot(x, y, r, c) {
  box(x - r, y - r, 2 * r, 2 * r, r, c);
}
function photo(key, x, y, w, h, r) {
  let im = images[key],
    k = Math.max(w / im.width, h / im.height);
  g.save();
  box(x, y, w, h, r, ink);
  g.clip();
  g.drawImage(
    im,
    x + (w - im.width * k) / 2,
    y + (h - im.height * k) / 2,
    im.width * k,
    im.height * k,
  );
  g.restore();
}
function ease(x) {
  x = Math.min(1, Math.max(0, x));
  return x * x * (3 - 2 * x);
}
function fade(a, cb) {
  if (a <= 0) return;
  g.save();
  g.globalAlpha *= a;
  cb();
  g.restore();
}
function pointer(x, y, p) {
  g.save();
  g.translate(x, y);
  if (p > 0 && p < 1) {
    g.strokeStyle = "#4587ff";
    g.lineWidth = 6;
    fade(1 - p, () => {
      g.beginPath();
      g.arc(0, 0, 60 * p, 0, Math.PI * 2);
      g.stroke();
    });
  }
  let k = 1 - 0.2 * Math.sin(Math.PI * ease(p * 2));
  g.scale(k, k);
  g.beginPath();
  g.moveTo(0, 0);
  for (let a of [
    [2, 36],
    [11, 27],
    [19, 43],
    [26, 39],
    [18, 24],
    [31, 23],
  ])
    g.lineTo(...a);
  g.closePath();
  g.lineWidth = 4;
  g.strokeStyle = white;
  g.stroke();
  g.fillStyle = "#121521";
  g.fill();
  g.restore();
}
const last = createCanvas(1920, 1080);
function scene(i, t) {
  if (i && t === 0) last.getContext("2d").drawImage(canvas, 0, 0);
  const move = ease((t - 1.25) / 1.48),
    click = 2.85,
    done = ease((t - click) / 0.58),
    out = ease((t - 6.4) / 0.6),
    intro = ease(t / 0.65);
  g.fillStyle = "#101524";
  g.fillRect(0, 0, 1600, 900);
  let k = 1.04 + (0.055 * t) / 7;
  photo(bg[i], 800 - 800 * k, 450 - 450 * k, 1600 * k, 900 * k, 0);
  let shade = g.createLinearGradient(0, 0, 0, 900);
  shade.addColorStop(0, "#070d23cf");
  shade.addColorStop(0.52, "#12163155");
  shade.addColorStop(1, "#070d23cb");
  box(0, 0, 1600, 900, 0, shade);
  g.drawImage(images.icon, 62, 42, 58, 58);
  label("ClipFlow", 126, 82, 32, white, 700);
  label(
    "macOS   /   0" + (i + 1) + "   —   09",
    1526,
    81,
    24,
    white,
    600,
    "right",
  );
  g.save();
  g.translate(800, 445 + 30 * (1 - intro) - 24 * out);
  let scale = 0.961 + 0.039 * intro + (0.014 * t) / 7;
  g.scale(scale, scale);
  g.translate(-800, -445);
  label(titles[i], 800, 133, 68, white, 700, "center");
  label(captions[i], 800, 184, 31, white, 500, "center");
  g.shadowColor = "#060e2388";
  g.shadowBlur = 55;
  g.shadowOffsetY = 22;
  box(305, 234, 990, 478, 30, "#f9faff");
  g.shadowColor = "transparent";
  g.shadowOffsetY = 0;
  ["#ff6059", "#ffbc36", "#2ace53"].forEach((c, j) =>
    dot(344 + 26 * j, 271, 8, c),
  );
  label(screens[i], 800, 280, 24, ink, 650, "center");
  box(305, 305, 990, 1, 0, "#dde2ec");
  function row(y, a, b = "", active = false) {
    y += 20 * (1 - ease((t - 0.1 - (y - 330) / 600) / 0.7));
    box(345, y, 910, 74, 15, active ? "#e4edff" : "#edf0f6");
    label(a, 370, y + 47, 26, active ? blue : ink, 560);
    label(b, 1230, y + 47, 23, active ? blue : gray, 500, "right");
  }
  function code(s, y, c = ink) {
    label(s, 382, y, 25, c, 500, "left", "Menlo");
  }
  function change(old, next) {
    fade(1 - done, () => {
      g.translate(0, -12 * done);
      old();
    });
    fade(done, () => {
      g.translate(0, 14 * (1 - done));
      next();
    });
  }
  let msg = "Hẹn gặp bạn ở Đà Nẵng lúc 9 giờ.";
  function chat() {
    box(345, 330, 910, 264, 19, "#e9eef7");
    label(msg, 375, 381, 32, ink, 550);
    fade(done, () => {
      photo("sea", 376, 407, 248, 158, 13);
      label("bien.png", 652, 489, 26);
      label("1 ảnh đính kèm", 652, 526, 23, green);
    });
  }
  if (i === 0)
    change(() => {
      row(332, "✓   " + msg, "Văn bản", true);
      row(420, "✓", "bien.png", true);
      photo("sea", 424, 427, 105, 60, 9);
      row(508, "○   Ghi chú nội bộ", "Bỏ qua");
    }, chat);
  if (i === 1) {
    chat();
    fade(1 - done, () => {
      box(374, 412, 245, 148, 15, "#d7dfea");
      label("Thiếu ảnh", 495, 496, 25, gray, 550, "center");
    });
  }
  if (i === 2) {
    row(330, "Liên hệ");
    label("mai@example.org", 609, 378, 26);
    photo("sea", 345, 423, 910, 170, 17);
    box(368, 443, 390, 130, 13, white);
    label("Mai Nguyen", 398, 485, 26, ink, 650);
    label("0900 123 456", 398, 537);
    box(811, 467, 321, 96, 13, "#10203dbc");
    label("mai@example.org", 837, 530, 28, white, 650);
    for (const [x, y, w] of [
      [603, 350, 220],
      [392, 510, 180],
      [830, 502, 245],
    ])
      box(x, y, Math.max(0.01, w * done), 36, 6, ink);
  }
  if (i === 3) {
    row(332, "✓   Lịch trình Đà Nẵng", "Văn bản", true);
    row(420, "✓   Danh sách địa điểm", "Văn bản", true);
    change(
      () => row(508, "2 mục đã chọn", "MCP"),
      () =>
        row(
          508,
          "Quyền AI tạm thời",
          t < 4.45 ? "10:00" : t < 5.45 ? "09:59" : "09:58",
          true,
        ),
    );
  }
  if (i === 4) {
    box(425, 305, 750, 94, 29, "#11131a");
    label(
      done > 0.5 ? "2/3      Đà Nẵng" : "1/3      Mai Nguyen",
      477,
      362,
      26,
      white,
      600,
    );
    label("→  Safari", 960, 362, 23, white, 550, "right");
    box(995, 325, 152, 54, 15, blue);
    label("Dán tiếp", 1071, 361, 23, white, 600, "center");
    row(431, "Họ tên", done > 0.5 ? "Mai Nguyen" : "", done < 0.5);
    row(519, "Thành phố", "", done > 0.5);
  }
  if (i === 5) {
    row(332, "GitHub", "Tên");
    row(420, "type:url  host:github.com", "Tìm kiếm", true);
    change(
      () => row(508, "github.com/vqh2602/clipflow", "1 kết quả"),
      () => row(508, "✓   GitHub", "Bộ sưu tập thông minh", true),
    );
  }
  if (i === 6) {
    box(345, 332, 910, 260, 16, ink);
    code('const city = "Da Nang";', 479, "#a4e3ff");
    fade(done, () => {
      code("```", 414, "#ffcb87");
      code("```", 544, "#ffcb87");
    });
  }
  if (i === 7) {
    row(332, "Xin chào {name}, hẹn bạn ngày {date}.", "Mẫu");
    row(420, "Mai", "Tên người nhận");
    fade(done, () =>
      row(508, "Xin chào Mai, hẹn bạn ngày 01/01/2027.", "", true),
    );
  }
  if (i === 8) {
    change(
      () => {
        row(332, '{ "city": "Hue", "days": 2 }', "Bản trước");
        row(420, '{ "city": "Hue", "days": 3 }', "Bản mới");
        row(508, "✓   Bỏ qua thứ tự khóa JSON");
      },
      () => {
        row(332, '     "city": "Hue",');
        box(345, 420, 910, 74, 15, "#ffe4e4");
        code('−   "days": 2', 468, "#ad2336");
        box(345, 508, 910, 74, 15, "#d9f7e9");
        code('+   "days": 3', 556, green);
      },
    );
  }
  if (i !== 4) {
    let txt = done < 0.5 ? actions[i] : result[i];
    box(901, 620, 354, 62, 16, done > 0.5 && i !== 8 && i !== 7 ? green : blue);
    label(txt, 1078, 660, 25, white, 620, "center");
    label(
      [
        "Vivaldi   ·   Chữ rồi ảnh",
        "Chỉ dán ảnh và tệp",
        "Quét trên máy",
        "Chỉ văn bản đã chọn",
        "",
        "Cập nhật theo lịch sử",
        "Bản gốc    HTML    RTF",
        "{name}    {date}    {image}",
        "JSON    ·    2 mục",
      ][i],
      351,
      658,
      24,
      gray,
    );
  }
  let y = i === 4 ? 355 : 655;
  fade(ease((t - 0.65) / 0.45) * (1 - ease((t - 3.5) / 0.8)), () =>
    pointer(
      676 + 410 * move,
      537 + (y - 537) * move - 58 * Math.sin(Math.PI * move),
      (t - click) / 0.6,
    ),
  );
  g.restore();
  label(paths[i], 800, 798, 31, white, 600, "center");
  for (let j = 0; j < 9; j++) {
    box(267 + j * 120, 850, 106, 6, 3, "#ffffff55");
    if (j <= i)
      box(
        267 + j * 120,
        850,
        j < i ? 106 : Math.max(0.1, (t * 106) / 7),
        6,
        3,
        white,
      );
  }
  if (i) fade(1 - ease(t / 0.55), () => g.drawImage(last, 0, 0, 1600, 900));
}
(async () => {
  for (let key of new Set([...bg, "icon"]))
    images[key] = await loadImage(
      require("path").join(__dirname, "../../website/media") +
        "/" +
        (key === "icon" ? "icon.png" : "scenes/" + key + ".webp"),
    );
  g.scale(1.2, 1.2);
  for (let i = 0; i < 9; i++) {
    console.error(i, new Date());
    if (!process.argv[2]) {
      for (let t of [2, 5]) {
        scene(i, t);
        fs.writeFileSync(
          "test" + i + t + ".jpg",
          canvas.toBuffer("image/jpeg", 90),
        );
      }
      continue;
    }
    for (let f = 0; f < 420; f++) {
      scene(i, f / 60);
      if (!process.stdout.write(canvas.data()))
        await once(process.stdout, "drain");
    }
  }
})();
