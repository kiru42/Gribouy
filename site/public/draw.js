const $ = s => document.querySelector(s), root = document.body, ink = $("#ink"), toggle = $("#toggle");
const colors = ["#529BE0", "#E05252", "#52E06C", "#E0A552", "#1E1E1E"];
let tool = "pen", color = 0, current = null, start, points;

const setDrawing = on => { root.classList.toggle("drawing", on); toggle.textContent = on ? toggle.dataset.done : toggle.dataset.draw; };
const setTool = t => { tool = t; document.querySelectorAll("[data-tool]").forEach(b => b.setAttribute("aria-pressed", b.dataset.tool === t)); };
const nextColor = () => { color = (color + 1) % colors.length; $("#color").style.setProperty("--c", colors[color]); };
const undo = () => ink.lastChild?.remove();
const at = e => { const r = ink.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };

function shape([x, y]) {
  const [a, b] = start;
  if (tool === "pen") {
    points.push([x, y]);
    let d = `M${a} ${b}`;
    for (let i = 1; i < points.length; i++) {
      const [p, q] = points[i - 1], [r, s] = points[i];
      d += `Q${p} ${q} ${(p + r) / 2} ${(q + s) / 2}`;
    }
    return d + `L${x} ${y}`;
  }
  if (tool === "rect") return `M${a} ${b}H${x}V${y}H${a}Z`;
  const t = Math.atan2(y - b, x - a), n = 26, w = s => `${x - n * Math.cos(t + s)} ${y - n * Math.sin(t + s)}`;
  return `M${a} ${b}L${x} ${y}M${w(.5)}L${x} ${y}L${w(-.5)}`;
}

ink.addEventListener("pointerdown", e => {
  if (e.button || current) return;
  start = at(e); points = [start];
  current = document.createElementNS("http://www.w3.org/2000/svg", "path");
  current.setAttribute("stroke", colors[color]);
  current.setAttribute("d", shape(start));
  ink.append(current);
  ink.setPointerCapture(e.pointerId);
});
ink.addEventListener("pointermove", e => current?.setAttribute("d", shape(at(e))));
for (const type of ["pointerup", "pointercancel"]) ink.addEventListener(type, () => { current = null; });

toggle.onclick = () => setDrawing(!root.classList.contains("drawing"));
document.querySelectorAll("[data-tool]").forEach(b => b.onclick = () => setTool(b.dataset.tool));
$("#color").onclick = nextColor;
$("#undo").onclick = undo;
addEventListener("keydown", e => {
  if (!root.classList.contains("drawing")) return;
  const key = e.key.toLowerCase();
  if (e.metaKey || e.ctrlKey) { if (key === "z") { undo(); e.preventDefault(); } return; }
  ({ b: () => setTool("pen"), a: () => setTool("arrow"), r: () => setTool("rect"), x: nextColor, escape: () => setDrawing(false) })[key]?.();
});

// Remembers the language picked, for the redirection at the root.
document.querySelectorAll(".languages a").forEach(a => a.addEventListener("click", () => { try { localStorage.language = a.lang; } catch {} }));
