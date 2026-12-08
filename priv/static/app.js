const canvas = document.querySelector("#canvas");
const context = canvas.getContext("2d");
const form = document.querySelector("#login");
const statusLine = document.querySelector("#status");
const swatches = document.querySelector("#palette");
let socket;
let palette = [];
let color = 1;
let ready = false;
let reconnect;
let lastPixel = "";

function paint(x, y, index) {
  context.fillStyle = palette[index];
  context.fillRect(x, y, 1, 1);
}

function showPalette() {
  swatches.replaceChildren();
  palette.forEach((value, index) => {
    const button = document.createElement("button");
    button.style.background = value;
    button.title = index === 0 ? "Ластик" : "Цвет " + index;
    button.setAttribute("aria-label", button.title);
    button.setAttribute("aria-pressed", index === color);
    button.onclick = () => {
      color = index;
      for (const [i, swatch] of Array.from(swatches.children).entries()) {
        swatch.setAttribute("aria-pressed", i === color);
      }
    };
    swatches.append(button);
  });
}

function connect(name) {
  clearTimeout(reconnect);
  const old = socket;
  ready = false;
  statusLine.textContent = "Подключение…";
  const protocol = location.protocol === "https:" ? "wss:" : "ws:";
  const current = new WebSocket(protocol + "//" + location.host + "/ws");
  socket = current;
  old?.close();
  current.onopen = () => current.send(JSON.stringify({type: "join", name}));
  current.onmessage = ({data}) => {
    if (socket !== current) return;
    const message = JSON.parse(data);
    switch (message.type) {
      case "welcome":
        palette = message.palette;
        canvas.width = message.width;
        canvas.height = message.height;
        showPalette();
        break;
      case "snapshot": {
        const bytes = typeof message.pixels === "string" ? Uint8Array.from(
          atob(message.pixels), char => char.charCodeAt(0)) : message.pixels;
        bytes.forEach((value, i) => paint(i % canvas.width, Math.floor(i / canvas.width), value));
        ready = true;
        statusLine.textContent = "Подключено · " + name;
        break;
      }
      case "pixels":
        for (const change of message.changes) paint(change.x, change.y, change.color);
        break;
      case "error":
        statusLine.textContent = message.code === "rate_limited"
          ? "Слишком быстро. Подожди немного." : message.message;
        break;
    }
  };
  current.onclose = () => {
    if (socket !== current) return;
    ready = false;
    statusLine.textContent = "Связь прервана. Переподключение…";
    reconnect = setTimeout(() => connect(name), 1500);
  };
}

function draw(event) {
  if (!ready || socket.readyState !== WebSocket.OPEN) return;
  const rect = canvas.getBoundingClientRect();
  const x = Math.floor((event.clientX - rect.left) * canvas.width / rect.width);
  const y = Math.floor((event.clientY - rect.top) * canvas.height / rect.height);
  if (x < 0 || y < 0 || x >= canvas.width || y >= canvas.height) return;
  const key = x + "," + y;
  if (key === lastPixel) return;
  lastPixel = key;
  socket.send(JSON.stringify({type: "pixel", x, y, color}));
}

form.onsubmit = event => {
  event.preventDefault();
  const name = document.querySelector("#name").value.trim();
  if (name) connect(name);
};
canvas.onpointerdown = event => {
  canvas.setPointerCapture(event.pointerId);
  lastPixel = "";
  draw(event);
};
canvas.onpointermove = event => {
  if (canvas.hasPointerCapture(event.pointerId)) draw(event);
};
