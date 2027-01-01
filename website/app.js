const menu = document.querySelector("#menu");
const nav = document.querySelector("nav");
function toggleNav(open) {
  nav.classList.toggle("open", open);
  menu.setAttribute("aria-expanded", String(open));
}
menu.onclick = () => toggleNav(!nav.classList.contains("open"));
document.addEventListener("click", (e) => {
  if (!menu.contains(e.target)) toggleNav(false);
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && nav.classList.contains("open")) {
    toggleNav(false);
    menu.focus();
  }
});

const motion = matchMedia("(prefers-reduced-motion: reduce)");
const observer = new IntersectionObserver(
  (entries) => {
    for (const { target, intersectionRatio } of entries) {
      if (intersectionRatio < 0.45) target.pause();
      else if (!motion.matches) target.play().catch(() => {});
    }
  },
  { threshold: [0, 0.45] },
);
document
  .querySelectorAll("#demo video")
  .forEach((video) => observer.observe(video));

const chapters = [
  [
    [0, translate("Mở notch")],
    [2, translate("Đã ghim")],
    [3.53, translate("Hẹn giờ")],
    [7.22, translate("Ghi chú")],
    [12, translate("Thu gọn")],
  ],
  [
    [0, translate("Mã màu")],
    [2.18, translate("Xem ảnh")],
    [3.9, translate("Tìm kiếm")],
    [6.83, translate("Chọn kết quả")],
  ],
];
document.querySelectorAll("#demo figure").forEach((figure, index) => {
  const video = figure.querySelector("video");
  const list = document.createElement("div");
  list.className = "chapters";
  list.setAttribute("role", "group");
  list.setAttribute("aria-label", translate("Chọn đoạn video"));
  const steps = chapters[index];
  steps.forEach(([start, label]) => {
    const button = document.createElement("button");
    button.textContent = label;
    button.onclick = () => {
      video.currentTime = start;
      video.play().catch(() => {
        video.controls = true;
      });
    };
    list.append(button);
  });
  let active = -1;
  function updateChapter() {
    const current = steps.findLastIndex(
      ([start]) => video.currentTime >= start,
    );
    if (current === active) return;
    if (active >= 0) list.children[active].removeAttribute("aria-current");
    active = current;
    if (active >= 0) list.children[active].setAttribute("aria-current", "step");
  }
  video.addEventListener("timeupdate", updateChapter);
  video.after(list);
  updateChapter();
});
const switches = document.querySelectorAll(".switch button");
const figures = document.querySelectorAll("#demo figure");
switches.forEach(
  (button, i) =>
    (button.onclick = () => {
      figures.forEach((figure, j) => {
        switches[j].setAttribute("aria-pressed", i === j);
        figure.hidden = i !== j;
        if (figure.hidden) figure.querySelector("video").pause();
      });
    }),
);

const board = document.querySelector(".board");
const filters = board.querySelectorAll("[data-filter]");
const items = Array.from(board.querySelectorAll("article"));
const info = board.querySelector(".status");
const hint = info.textContent;
const query = board.querySelector("input");
let type = "all";
let timeout;
function notify(text) {
  clearTimeout(timeout);
  info.textContent = text;
  if (text !== hint)
    timeout = setTimeout(() => (info.textContent = hint), 2600);
}
function normalize(text) {
  return text
    .toLowerCase()
    .normalize("NFD")
    .replace(/\p{M}/gu, "")
    .replaceAll("đ", "d");
}
function refresh() {
  const term = normalize(query.value.trim());
  const clips = board.querySelector(".clips");
  let count = 0;
  for (const item of items) {
    const match =
      type === "all" ||
      type === item.dataset.kind ||
      (type === "text" && item.dataset.kind === "code") ||
      (type === "pin" && item.classList.contains("pinned"));
    item.hidden =
      !match ||
      !normalize(item.dataset.label + " " + item.textContent).includes(term);
    if (!item.hidden) count++;
  }
  clips.scrollLeft = 0;
  clearTimeout(timeout);
  info.textContent = count ? hint : translate("Không tìm thấy thẻ phù hợp");
}
filters.forEach(
  (btn) =>
    (btn.onclick = () => {
      type = btn.dataset.filter;
      filters.forEach((el) => el.setAttribute("aria-pressed", el === btn));
      refresh();
    }),
);
query.oninput = refresh;
async function copyImage(image) {
  await image.decode();
  const canvas = document.createElement("canvas");
  canvas.width = image.naturalWidth;
  canvas.height = image.naturalHeight;
  canvas.getContext("2d").drawImage(image, 0, 0);
  return new Promise((resolve, reject) =>
    canvas.toBlob((blob) => (blob ? resolve(blob) : reject()), "image/png"),
  );
}
items.forEach((item) => {
  const pin = document.createElement("button");
  pin.className = "pin";
  pin.innerHTML = '<svg><use href="#pin"/></svg>';
  item.append(pin);
  function updatePin() {
    const pinned = item.classList.contains("pinned");
    pin.setAttribute("aria-pressed", pinned);
    pin.title =
      (pinned ? translate("Bỏ ghim ") : translate("Ghim ")) +
      item.dataset.label.toLowerCase();
    pin.setAttribute("aria-label", pin.title);
  }
  updatePin();
  pin.onclick = () => {
    item.classList.toggle("pinned");
    updatePin();
    refresh();
  };
  const copy = item.querySelector(".copy");
  copy.onclick = async () => {
    try {
      const content = copy.firstElementChild;
      if (content.tagName === "IMG") {
        await navigator.clipboard.write([
          new ClipboardItem({ "image/png": copyImage(content) }),
        ]);
      } else {
        await navigator.clipboard.writeText(content.innerText.trim());
      }
      notify(translate("Đã sao chép ") + item.dataset.label.toLowerCase());
    } catch {
      notify(translate("Trình duyệt chưa cho phép sao chép"));
    }
  };
});
