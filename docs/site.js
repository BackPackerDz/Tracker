// Generate the decorative contours once per size, without animation or remote assets.
function drawLandscape(canvas) {
  const width = canvas.clientWidth;
  const height = canvas.clientHeight;
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  if (!width || !height) return;
  canvas.width = Math.round(width * dpr);
  canvas.height = Math.round(height * dpr);
  const c = canvas.getContext("2d");
  if (!c) return;
  c.scale(width * dpr / 1440, height * dpr / 950);
  const offset = width <= 470 ? 246 : width <= 760 ? 168 : width <= 960 ? 85 : 0;
  const ridge = (y, start, end, opacity, flip) => {
    c.save();
    if (flip) { c.translate(1440, 0); c.scale(-1, 1); }
    const path = (n) => {
      c.beginPath();
      c.moveTo(-3, y + offset + n * 6);
      c.bezierCurveTo(142, y + offset - 52 + n * 4, 270, y + offset + 216 + n * 3, 495, y + offset + 233 + n * 3.8);
      c.bezierCurveTo(738, y + offset + 251 + n * 5, 884, y + offset + 520 + n * 2, 1444, y + offset + 395 + n * 5);
    };
    path(0);
    const gradient = c.createLinearGradient(0, y + offset, 0, y + offset + 370);
    gradient.addColorStop(0, start);
    gradient.addColorStop(1, end);
    c.fillStyle = gradient;
    c.lineTo(1444, 1200);
    c.lineTo(-3, 1200);
    c.fill();
    c.strokeStyle = "rgba(19,84,76," + opacity + ")";
    c.lineWidth = 0.9;
    for (let i = 0; i < 116; i++) { path(i); c.stroke(); }
    c.restore();
  };
  ridge(204, "#e4eee0", "#b8d9c9", 0.14, false);
  ridge(230, "#ddecde", "#9fcac3", 0.15, true);
  ridge(322, "#c5dfd1", "#83b8ac", 0.22, false);
  ridge(357, "#b5d7cc", "#679e93", 0.23, true);
  ridge(495, "#8dbbad", "#437f78", 0.29, false);
  ridge(556, "#76aaa5", "#316b65", 0.30, true);
}

const landscape = document.querySelector("canvas");
drawLandscape(landscape);
new ResizeObserver(() => drawLandscape(landscape)).observe(landscape);

const shot = document.querySelector("#shot");
const zoom = document.querySelector("#zoom");
const views = document.querySelectorAll(".views a");
const dialog = document.querySelector("dialog");
views.forEach(link => link.addEventListener("click", event => {
  if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  views.forEach(item => item.removeAttribute("aria-current"));
  link.setAttribute("aria-current", "true");
  zoom.href = shot.src = link.href;
  shot.alt = link.dataset.alt;
  document.querySelector("#caption").textContent = link.textContent + " view";
}));
zoom.addEventListener("click", event => {
  if (event.metaKey || event.ctrlKey || !dialog.showModal) return;
  event.preventDefault();
  const large = dialog.querySelector("img");
  large.src = shot.src;
  large.alt = shot.alt;
  dialog.showModal();
  dialog.scrollTo(0, 0);
});
dialog.addEventListener("click", event => {
  if (event.target === dialog || event.target.closest("button")) dialog.close();
});

const copy = document.querySelector("#copy");
if (navigator.clipboard?.writeText) {
  copy.hidden = false;
  copy.addEventListener("click", async () => {
    const result = document.querySelector("#copied");
    try {
      await navigator.clipboard.writeText(document.querySelector("#command").textContent);
      result.textContent = "Commands copied.";
    } catch {
      result.textContent = "Select the commands above and press ⌘C to copy.";
    }
  });
}
