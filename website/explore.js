(() => {
  const el = (id) => document.getElementById(id);
  const header = document.querySelector("header");
  new IntersectionObserver(([entry]) => {
    header.classList.toggle("compact", !entry.isIntersecting);
  }).observe(document.querySelector(".version"));
  const reduce = matchMedia("(prefers-reduced-motion: reduce)");
  function choices(id, labels, change, initial = 0) {
    const container = el(id);
    const buttons = labels.map((label, i) => {
      const b = document.createElement("button");
      b.textContent = label;
      b.onclick = () => select(i);
      return b;
    });
    function select(i) {
      buttons.forEach((b, j) => b.setAttribute("aria-pressed", i === j));
      change(i);
    }
    container.replaceChildren(...buttons);
    select(initial);
    return buttons;
  }

  // Load only the selected film. An explicitly paused clip stays paused after scrolling.
  function player(id, folder) {
    const wrap = el(id);
    const film = wrap.querySelector("video");
    const trigger = wrap.querySelector(".playFilm");
    const position = wrap.querySelector(".filmPosition");
    const clock = wrap.querySelector("time");
    const steps = wrap.querySelector(".steps");
    const expand = wrap.querySelector(".expandFilm");
    let eligible = false;
    let requested = !reduce.matches;
    let frame = 0;
    let timeline = [];
    let selected = -1;
    let first = true;
    let duration = 9;
    const stamp = (s) => "0:" + String(Math.floor(s)).padStart(2, "0");
    function tick() {
      const t = film.currentTime;
      position.value = t;
      position.style.setProperty("--progress", (100 * t) / duration + "%");
      clock.textContent = stamp(t) + " / " + stamp(duration);
      const i = timeline.findLastIndex(([from]) => from <= t);
      if (i !== selected) {
        steps.children[selected]?.removeAttribute("aria-current");
        steps.children[i]?.setAttribute("aria-current", "step");
        selected = i;
      }
    }
    function loop() {
      tick();
      if (!film.paused) frame = requestAnimationFrame(loop);
    }
    function sync() {
      cancelAnimationFrame(frame);
      trigger.setAttribute(
        "aria-label",
        film.paused ? translate("Phát video") : translate("Tạm dừng video"),
      );
      trigger.title = trigger.getAttribute("aria-label");
      trigger.classList.toggle("playing", !film.paused);
      loop();
    }
    function play() {
      if (requested && (eligible || document.fullscreenElement === wrap)) {
        film.play().catch((e) => {
          if (e.name !== "AbortError") sync();
        });
      } else film.pause();
    }
    new IntersectionObserver(
      ([entry]) => {
        eligible = entry.intersectionRatio >= 0.22;
        play();
      },
      { threshold: [0, 0.22] },
    ).observe(film.closest(".themeViewport") || film);
    film.addEventListener("play", sync);
    film.addEventListener("pause", sync);
    film.addEventListener("seeked", tick);
    film.addEventListener("loadedmetadata", () => {
      duration = film.duration;
      position.max = duration;
      tick();
    });
    trigger.onclick = film.onclick = () => {
      requested = film.paused;
      play();
    };
    function seek(t) {
      film.currentTime = t;
      tick();
    }
    wrap.querySelector(".replayFilm").onclick = () => {
      seek(0);
      requested = true;
      play();
    };
    position.oninput = () => seek(Number(position.value));
    expand.hidden = !(wrap.requestFullscreen || film.webkitEnterFullscreen);
    expand.onclick = async () => {
      if (document.fullscreenElement === wrap) await document.exitFullscreen();
      else if (wrap.requestFullscreen) await wrap.requestFullscreen();
      else film.webkitEnterFullscreen?.();
    };
    document.addEventListener("fullscreenchange", () => {
      expand.setAttribute(
        "aria-label",
        document.fullscreenElement === wrap
          ? translate("Thu nhỏ")
          : translate("Toàn màn hình"),
      );
    });
    reduce.addEventListener("change", () => {
      requested = !reduce.matches;
      play();
    });
    return function select(key, label, chapters, seconds = 9, onStep) {
      if (!first) requested = true;
      first = false;
      duration = seconds;
      timeline = chapters;
      selected = -1;
      position.max = seconds;
      steps.replaceChildren(
        ...chapters.map(([from, name], index) => {
          const b = document.createElement("button");
          b.textContent = name;
          b.onclick = () => {
            onStep?.(index);
            seek(from);
            requested = true;
            play();
          };
          return b;
        }),
      );
      film.pause();
      film.setAttribute("aria-label", "Demo " + label);
      film.poster = "media/" + folder + "/" + key + ".webp";
      film.src = "media/" + folder + "/" + key + ".mp4";
      film.load();
      sync();
      play();
      return (index) => {
        seek(chapters[index][0]);
        if (!reduce.matches) {
          requested = true;
          play();
        }
      };
    };
  }
  const themes = [
    translate("Biển chiều"),
    translate("Suối rừng"),
    translate("Quán cà phê"),
    translate("Phố chiều"),
    translate("Sóng biển"),
    translate("Rừng tuyết"),
    translate("Hố đen vàng"),
    translate("Hố đen xanh"),
  ];
  player("themePlayer", "scenes")(
    "themes",
    translate("đổi chủ đề trên cửa sổ chính, bảng dán nhanh và Touch Notch"),
    themes.map((name, i) => [i * 3, name]),
    themes.length * 3,
  );

  // Window bounds in the 1280 × 720 composition. Keep the same playback clock.
  const windows = [
    [0, 0, 1280, 720],
    [34, 59, 660, 400],
    [730, 304, 516, 155],
    [730, 59, 516, 203],
  ];
  const movie = el("themePlayer").querySelector("video");
  choices(
    "themeFocus",
    [
      translate("Cả ba"),
      translate("Cửa sổ chính"),
      translate("Dán nhanh"),
      "Touch Notch",
    ],
    (i) => {
      const [x, y, w, h] = windows[i];
      const scale = i ? 0.97 * Math.min(1280 / w, 720 / h) : 1;
      const left = 50 - (((x + w / 2) * scale) / 1280) * 100;
      const top = 50 - (((y + h / 2) * scale) / 720) * 100;
      movie.style.transform = `translate(${left}%, ${top}%) scale(${scale})`;
      movie.style.clipPath = `inset(${(100 * y) / 720}% ${(100 * (1280 - x - w)) / 1280}% ${(100 * (720 - y - h)) / 720}% ${(100 * x) / 1280}% round ${i ? 1 : 0}%)`;
    },
  );

  const notchMovie = player("notchPlayer", "widgets");
  const labMovie = player("labPlayer", "tools");
  const scenesByWidget = [
    [
      [0, translate("Lọc mục ghim")],
      [2.05, translate("Tìm Đà Lạt")],
      [4.68, translate("Chọn thẻ")],
      [6.08, translate("Dán vào ghi chú")],
    ],
    [
      [0, translate("Tạm dừng")],
      [1.72, translate("Tua nhạc")],
      [3.79, translate("Phát tiếp")],
      [5.72, translate("Chuyển bài")],
    ],
    [
      [0, translate("Chọn giờ nghỉ")],
      [1.84, translate("Đếm ngược")],
      [6.04, translate("Tạm dừng")],
      [7.23, translate("Đặt lại")],
    ],
    [
      [0, translate("Nhập sự kiện")],
      [4.16, translate("Thêm vào lịch")],
      [6.05, translate("Hoàn thành")],
    ],
    [
      [0, translate("Nhập ghi chú")],
      [4.16, translate("Lưu ghi chú")],
      [6.05, translate("Ghim lên đầu")],
    ],
    [
      [0, translate("Chọn gợi ý")],
      [1.8, translate("Tìm liên kết")],
      [3.84, translate("Yêu cầu ghim")],
      [5.87, translate("Xác nhận")],
    ],
    [
      [0, translate("Thả tệp PDF")],
      [1.87, translate("Theo dõi tải lên")],
      [5.4, translate("Nhận liên kết")],
      [6.37, translate("Sao chép")],
    ],
    [
      [0, translate("Nhập tiếng Anh")],
      [3.05, translate("Dịch sang tiếng Việt")],
      [5.78, translate("Đổi chiều dịch")],
    ],
  ];

  const widgets = [
    [
      "clipboard",
      "Clipboard",
      translate("Dán ngay từ mép màn hình"),
      translate(
        "Tìm văn bản, ảnh, liên kết hoặc màu. Lọc theo mục đã ghim và bộ sưu tập, rồi chọn thẻ để dán vào ứng dụng trước đó.",
      ),
    ],
    [
      "music",
      translate("Nhạc"),
      translate("Đổi bài mà không rời trang"),
      translate(
        "Phát, tạm dừng, chuyển bài và tua trên thanh thời gian. Chọn Apple Music, Spotify, VLC hoặc YouTube Music. Có thể bật dạng sóng và tìm lời trực tuyến cho Apple Music hoặc Spotify.",
      ),
    ],
    [
      "timer",
      translate("Hẹn giờ"),
      translate("Nghỉ 5 phút giữa hai phiên làm việc"),
      translate(
        "Chọn Tập trung, Nhắc nhở, Nghỉ hoặc Tùy chỉnh. Tạm dừng, đặt lại và theo dõi thời gian còn lại khi bảng thu gọn.",
      ),
    ],
    [
      "calendar",
      translate("Lịch"),
      translate("Xem lịch trong ngày"),
      translate(
        "Chọn ngày, thêm sự kiện kèm giờ và màu đánh dấu. Các việc trong ngày được sắp theo thời gian để bạn dễ theo dõi.",
      ),
    ],
    [
      "notes",
      translate("Ghi chú"),
      translate("Ghi nhanh một việc cần nhớ"),
      translate(
        "Nhập ghi chú, chọn màu, ghim việc quan trọng lên đầu và sao chép lại khi cần.",
      ),
    ],
    [
      "ai",
      translate("Chat AI"),
      translate("Hỏi về những gì vừa chép"),
      translate(
        "Thử “Tìm 3 ảnh gần nhất” hoặc “Tìm liên kết hôm nay”. Chat trên notch có phiên riêng, không mở lịch sử trò chuyện đã lưu của cửa sổ chính.",
      ),
    ],
    [
      "share",
      translate("Chia sẻ tệp"),
      translate("Thả tệp để lấy liên kết"),
      translate(
        "Chọn hoặc kéo tệp lên notch để tải đến tmp0.cc, qurl.sh hoặc easysend.co. Theo dõi tiến độ và sao chép liên kết. Bất kỳ ai có liên kết đều có thể tải tệp trong thời hạn cho phép.",
      ),
    ],
    [
      "translate",
      translate("Dịch"),
      translate("Dịch, nghe và sao chép"),
      translate(
        "Nhận diện ngôn ngữ, đổi chiều dịch và nghe phát âm. Ưu tiên gói ngôn ngữ trên máy từ macOS 26. Khi không dịch được cục bộ, app gửi văn bản đến Google Dịch.",
      ),
    ],
  ];
  choices(
    "widgets",
    widgets.map((a) => a[1]),
    (i) => {
      const [key, label, title, desc] = widgets[i];
      notchMovie(key, label, scenesByWidget[i]);
      el("widgetTitle").textContent = title;
      el("widgetCopy").textContent = desc;
    },
  );
  const tracking = new Set(
    "utm_source utm_medium utm_campaign utm_term utm_content utm_id utm_name gclid dclid fbclid msclkid mc_cid mc_eid igshid ref ref_src spm si _hsenc _hsmi vero_conv vero_id wickedid yclid twclid".split(
      " ",
    ),
  );
  function cleanLink(text) {
    const url = new URL(text.trim());
    if (!["https:", "http:"].includes(url.protocol)) throw Error();
    for (const key of [...url.searchParams.keys()])
      if (tracking.has(key.toLowerCase())) url.searchParams.delete(key);
    return url.href;
  }
  const tidy = (s) => s.trim().replace(/\s+/g, " ");
  const lines = (s) => s.split("\n");
  function colors(hex) {
    const rgb = hex
      .slice(1)
      .match(/../g)
      .map((x) => parseInt(x, 16));
    const [r, g, b] = rgb.map((x) => x / 255);
    const v = Math.max(r, g, b),
      d = v - Math.min(r, g, b),
      l = v - d / 2;
    const hue =
      d === 0
        ? 0
        : Math.round(
            (360 +
              60 *
                (v === r
                  ? (g - b) / d
                  : v === g
                    ? 2 + (b - r) / d
                    : 4 + (r - g) / d)) %
              360,
          ) % 360;
    const percent = (n) => Math.round(n * 100) + "%";
    return [
      hex.toUpperCase(),
      "rgb(" + rgb.join(", ") + ")",
      "hsl(" +
        hue +
        "°, " +
        percent(d ? d / (1 - Math.abs(2 * l - 1)) : 0) +
        ", " +
        percent(l) +
        ")",
      "hsv(" + hue + "°, " + percent(v ? d / v : 0) + ", " + percent(v) + ")",
      "cmyk(" +
        [r, g, b]
          .map((x) => percent(v ? 1 - x / v : 0))
          .concat(percent(1 - v))
          .join(", ") +
        ")",
    ];
  }
  const tools = [
    {
      label: translate("Văn bản"),
      title: translate("Dọn văn bản vừa chép"),
      desc: translate(
        "Xóa khoảng trắng thừa, lọc dòng trùng hoặc đổi kiểu chữ. Trong app, bạn còn có thể dán văn bản thuần, chuyển thời gian Unix và tính biểu thức.",
      ),
      samples: [
        translate("Đặt vé đi Đà Lạt\nChuẩn bị máy ảnh\nĐặt vé đi Đà Lạt"),
        translate("Đà    Lạt     tháng   tư"),
        translate("Hẹn gặp\nở Đà Lạt"),
        translate("Đặt vé\n\nChọn quán"),
        translate("1. Cà phê\n2. Bánh mì"),
        translate("hồ xuân hương"),
        translate("Chào Đà Lạt"),
        translate("Chào Đà Lạt"),
        translate("Máy ảnh\nBản đồ\nÁo khoác"),
      ],
      ops: {
        [translate("Bỏ dòng trùng")]: (s) => [...new Set(lines(s))].join("\n"),
        [translate("Gọn khoảng trắng")]: (s) => lines(s).map(tidy).join("\n"),
        [translate("Gộp một dòng")]: tidy,
        [translate("Bỏ dòng trống")]: (s) =>
          lines(s)
            .filter((line) => line.trim())
            .join("\n"),
        [translate("Bỏ dấu đầu dòng")]: (s) =>
          s.replace(/^[ \t]*(?:[•●▪◦‣*–-]|\d{1,3}[.)])[ \t]+/gm, ""),
        [translate("Viết hoa đầu từ")]: (s) =>
          s
            .toLowerCase()
            .replace(
              /\p{L}[\p{L}\p{M}\p{N}]*/gu,
              (w) => w[0].toUpperCase() + w.slice(1),
            ),
        [translate("Chữ hoa")]: (s) => s.toUpperCase(),
        [translate("Chữ thường")]: (s) => s.toLowerCase(),
        [translate("Sắp xếp")]: (s) =>
          lines(s)
            .sort((a, b) => a.localeCompare(b, document.documentElement.lang))
            .join("\n"),
      },
    },
    {
      label: translate("Hình ảnh"),
      image: true,
      title: translate("Lấy chữ và chú thích ảnh"),
      desc: translate(
        "ClipFlow dùng Vision trên Mac để nhận dạng chữ trong ảnh. Có thể tô sáng, vẽ mũi tên, đánh số, làm mờ hoặc xoay rồi lưu PNG. Bản thử trên web dùng chữ có sẵn trong ảnh mẫu, không chạy OCR trực tiếp.",
      ),
      ops: {
        [translate("Lấy chữ (OCR)")]: () =>
          translate("ĐÀ LẠT\n09:00 · Thứ Bảy\nMã đặt chỗ DL-2602"),
        [translate("Tô sáng")]: () => translate("09:00 · Thứ Bảy"),
        [translate("Làm mờ")]: () =>
          translate("Mã đặt chỗ đã được làm mờ trên ảnh mẫu."),
        [translate("Đánh số")]: () =>
          translate("Đánh dấu thời gian bằng số thứ tự."),
      },
    },
    {
      label: translate("Bảng tính"),
      title: translate("Từ ô dữ liệu thành danh sách"),
      desc: translate(
        "Chép một vùng trong Excel hoặc Sheets để chuyển các ô thành từng dòng, gộp danh sách hoặc bỏ các dòng trống. Thử với dữ liệu phân tách bằng tab.",
      ),
      samples: [
        "Đà Lạt\tĐà Nẵng\nHà Nội\tHội An",
        "Đà Lạt\tĐà Nẵng\nHà Nội\tHội An",
        "Đà Lạt, Hội An, Hà Nội",
      ],
      ops: {
        [translate("Mỗi ô một dòng")]: (s) =>
          s
            .split(/[\t\n]/)
            .map(tidy)
            .filter(Boolean)
            .join("\n"),
        [translate("Ngăn bằng dấu phẩy")]: (s) =>
          s
            .split(/[\t\n]/)
            .map(tidy)
            .filter(Boolean)
            .join(", "),
        [translate("Tách danh sách")]: (s) =>
          s
            .split(/[,;|\t\n，；]/)
            .map(tidy)
            .filter(Boolean)
            .join("\n"),
      },
    },
    {
      label: translate("Liên kết"),
      title: translate("Giữ lại phần cần thiết"),
      desc: translate(
        "Bỏ tham số theo dõi như utm_source và fbclid trước khi gửi. Trong app, bấm biểu tượng mắt để tải bản xem trước từ trang đích.",
      ),
      samples: [
        "https://example.org/trips?city=dalat&utm_source=mail&fbclid=123",
        "Hồ Xuân Hương",
        "%C4%90%C3%A0%20L%E1%BA%A1t",
      ],
      ops: {
        [translate("Làm sạch link")]: cleanLink,
        [translate("Mã hóa URL")]: encodeURIComponent,
        [translate("Giải mã URL")]: decodeURIComponent,
      },
    },
    {
      label: translate("JSON và mã"),
      title: translate("Đọc cấu trúc dữ liệu"),
      desc: translate(
        "Định dạng JSON để dễ đọc hoặc thu gọn để dùng trong mã. Thử mã hóa và giải mã Base64 ngay tại đây. Các ví dụ chạy trong trình duyệt.",
      ),
      samples: [
        '{"city":"Đà Lạt","days":3}',
        '{\n  "city": "Đà Lạt",\n  "days": 3\n}',
        "Đà Lạt",
        "xJDDoCBM4bqhdA==",
      ],
      ops: {
        [translate("Định dạng JSON")]: (s) =>
          JSON.stringify(JSON.parse(s), null, 2),
        [translate("Thu gọn JSON")]: (s) => JSON.stringify(JSON.parse(s)),
        [translate("Mã hóa Base64")]: (s) =>
          btoa(String.fromCharCode(...new TextEncoder().encode(s))),
        [translate("Giải mã Base64")]: (s) =>
          new TextDecoder("utf-8", { fatal: true }).decode(
            Uint8Array.from(atob(s), (x) => x.charCodeAt(0)),
          ),
      },
    },
    {
      label: translate("Màu sắc"),
      color: true,
      title: translate("Một màu, năm định dạng"),
      desc: translate(
        "Chọn màu để xem ngay mã HEX, RGB, HSL, HSV và CMYK. Trong ClipFlow bạn có thể chỉnh màu trực tiếp từ thẻ rồi sao chép định dạng cần dùng.",
      ),
      ops: Object.fromEntries(
        ["HEX", "RGB", "HSL", "HSV", "CMYK"].map((name, i) => [
          name,
          (s) => colors(s)[i],
        ]),
      ),
    },
  ];
  const input = el("toolInput"),
    output = el("toolOutput"),
    picker = el("pickColor"),
    card = document.querySelector(".postcard"),
    well = document.querySelector(".colorWell");
  let timer;
  choices(
    "toolTabs",
    tools.map((t) => t.label),
    (i) => {
      const tool = tools[i];
      const step = i === 0 ? 2.5 : 3;
      const names = Object.keys(tool.ops);
      const showClip = labMovie(
        ["text", "image", "sheet", "url", "json", "color"][i],
        tool.label,
        names.map((name, j) => [j * step, name]),
        names.length * step,
        (index) => actions[index].click(),
      );
      el("toolTitle").textContent = tool.title;
      el("toolCopy").textContent = tool.desc;
      card.hidden = !tool.image;
      well.hidden = !tool.color;
      input.hidden = el("inputLabel").hidden = !!(tool.image || tool.color);
      const ops = Object.values(tool.ops);
      let current = 0;
      function render() {
        clearTimeout(timer);
        el("copyTool").textContent = translate("Sao chép kết quả");
        card.dataset.effect = current;
        well.style.backgroundColor = picker.value;
        well.querySelector("strong").textContent = picker.value.toUpperCase();
        let valid = true;
        try {
          output.textContent = ops[current](
            tool.color ? picker.value : input.value,
          );
        } catch {
          output.textContent = translate(
            "Nội dung chưa đúng định dạng. Hãy kiểm tra lại hoặc đặt lại mẫu.",
          );
          valid = false;
        }
        el("copyTool").disabled =
          !valid || !output.textContent || (tool.image && current >= 2);
      }
      let edited = false;
      input.oninput = picker.oninput = () => {
        edited = true;
        render();
      };

      const actions = choices("toolActions", Object.keys(tool.ops), (j) => {
        current = j;
        if (!edited) input.value = tool.samples?.[j] ?? "";
        render();
      });
      actions.forEach((button, index) =>
        button.addEventListener("click", (e) => {
          if (e.isTrusted) showClip(index);
        }),
      );
      el("resetTool").onclick = () => {
        edited = false;
        picker.value = "#ff7952";
        actions[0].click();
      };
      el("resetTool").click();
    },
  );
  el("copyTool").onclick = async () => {
    const btn = el("copyTool");
    try {
      await navigator.clipboard.writeText(output.textContent);
      btn.textContent = translate("Đã sao chép");
    } catch {
      btn.textContent = translate("Chưa có quyền sao chép");
    }
    clearTimeout(timer);
    timer = setTimeout(
      () => (btn.textContent = translate("Sao chép kết quả")),
      1800,
    );
  };
  const swatches = [
    ["5E5CE6", "0A84FF", "30D158", "FF9F0A", "FF375F", "AF52DE", "8E8E93"],
    [
      "7C67EE",
      "6C8EEF",
      "4B9EF6",
      "29B6F6",
      "26C6DA",
      "4DB6AC",
      "4CAF50",
      "8BC34A",
      "F5A623",
      "FB8C00",
      "FF7043",
      "FF5252",
      "EC407A",
      "F06292",
      "AB47BC",
      "8E24AA",
      "A1785C",
      "78909C",
    ],
    [
      "7142C8",
      "A94BFF",
      "D343CC",
      "F33591",
      "F54859",
      "FF6734",
      "FF932D",
      "FFC14D",
      "FFDA92",
    ],
    [
      "A6DE39",
      "56DF88",
      "18E2AE",
      "00D4C7",
      "40D3F7",
      "5399FF",
      "586AFF",
      "8956FF",
      "CB76F4",
    ],
    [
      "008579",
      "00AC9A",
      "19BBD4",
      "009BC6",
      "13789F",
      "1964B8",
      "2D51D4",
      "516BA5",
      "779EBC",
    ],
    [
      "267467",
      "22835F",
      "18A16A",
      "53A34A",
      "728D35",
      "93922D",
      "AAC55A",
      "87B896",
      "839D85",
    ],
    [
      "A3395C",
      "B6473B",
      "CA6546",
      "BF7937",
      "CF982B",
      "D5B47E",
      "BD9882",
      "927A73",
      "81777F",
    ],
  ];
  const stage = el("sceneStage");
  const video = stage.querySelector("video");
  const play = el("sceneMotion");
  let visible = false,
    animated = !reduce.matches;
  function showPalette() {
    const group = swatches[el("palette").selectedIndex];
    choices("tones", group, (idx) => {
      const value = "#" + group[idx];
      stage.style.setProperty("--accentColor", value);
      el("colorCode").textContent = value;
    }).forEach((btn, idx) => {
      btn.style.backgroundColor = "#" + group[idx];
      btn.setAttribute("aria-label", translate("Màu #") + group[idx]);
      btn.title = "#" + group[idx];
      btn.textContent = "";
    });
  }
  [
    translate("Cổ điển"),
    "Pastel",
    translate("Vũ trụ"),
    translate("Cực quang"),
    translate("Đại dương"),
    translate("Rừng"),
    translate("Đất"),
  ].forEach((name) => el("palette").add(new Option(name)));
  el("palette").onchange = showPalette;
  showPalette();
  const scheme = matchMedia("(prefers-color-scheme: dark)");
  function adjust() {
    stage.dataset.mode =
      el("scheme").value === "auto"
        ? scheme.matches
          ? "dark"
          : "light"
        : el("scheme").value;
    stage.dataset.glass = el("glass").value;
    video.playbackRate = Number(el("speed").value);
    video.style.filter =
      "brightness(" +
      (100 + Number(el("brightness").value)) +
      "%) blur(" +
      el("blur").value +
      "px)";
    video.style.opacity = Number(el("opacity").value) / 100;
  }
  scheme.addEventListener("change", adjust);
  document.querySelector(".settings").addEventListener("input", adjust);
  function playback() {
    play.textContent = animated
      ? translate("Tạm dừng nền")
      : translate("Phát nền");
    if (visible && animated)
      video.play().catch((error) => {
        if (error.name === "NotAllowedError") {
          animated = false;
          playback();
        }
      });
    else video.pause();
  }
  play.onclick = () => {
    animated = !animated;
    playback();
  };
  reduce.addEventListener("change", () => {
    animated = !reduce.matches;
    playback();
  });
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    playback();
  }).observe(stage);
  const scenes = [
    ["sunset", translate("Biển chiều")],
    ["city", translate("Phố chiều")],
    ["forest", translate("Suối rừng")],
    ["snow", translate("Rừng tuyết")],
    ["sea", translate("Sóng biển")],
    ["cafe", translate("Quán cà phê")],
    ["gold", translate("Hố đen vàng")],
    ["cosmos", translate("Hố đen xanh")],
  ];
  choices(
    "sceneChoices",
    scenes.map((s) => s[1]),
    (i) => {
      const file = "media/scenes/" + scenes[i][0];
      video.poster = file + ".webp";
      video.src = file + ".mp4";
      video.defaultPlaybackRate = Number(el("speed").value);
      adjust();
      playback();
    },
  ).forEach((b, i) => {
    const thumb = new Image();
    thumb.loading = "lazy";
    thumb.alt = "";
    thumb.src = "media/scenes/" + scenes[i][0] + ".webp";
    b.prepend(thumb);
  });
})();
