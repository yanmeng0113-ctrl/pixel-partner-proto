const expected = arguments[0], done = arguments[arguments.length - 1];
if (location.href !== "https://yanmeng0113-ctrl.github.io/pixel-partner-proto/" ||
    window.__PP_RECOG_URL || window.__iosReceipt || sessionStorage.getItem("ios-one-post")) {
  done({error: "unexpected site or previous attempt"});
  return;
}
const state = window.__iosReceipt = {posts: 0, blocked: 0};
const target = "https://pixel-partner-recognize.yanmeng0113.workers.dev/recognize";

async function pixels(src) {
  const image = new Image();
  image.src = src;
  await image.decode();
  const canvas = document.createElement("canvas");
  canvas.width = 32;
  canvas.height = 24;
  const ctx = canvas.getContext("2d");
  ctx.drawImage(image, 0, 0, 32, 24);
  return ctx.getImageData(0, 0, 32, 24).data;
}
let selected;
document.addEventListener("change", event => {
  if (event.target.id !== "pp_file_input" || !event.target.files.length) return;
  const file = event.target.files[0];
  selected = (async () => {
    const url = URL.createObjectURL(file);
    try {
      const [a, b] = await Promise.all([pixels(url), pixels("data:image/jpeg;base64," + expected)]);
      let sum = 0;
      for (let i = 0; i < a.length; i++) if (i % 4 !== 3) sum += Math.abs(a[i] - b[i]);
      state.photoMeanDifference = sum / (32 * 24 * 3);
      state.photoBytes = file.size;
      return state.photoMeanDifference < 7;
    } finally {
      URL.revokeObjectURL(url);
    }
  })();
}, true);
const fetchOriginal = window.fetch;
window.fetch = async function(resource, init) {
  const url = new URL(typeof resource === "string" ? resource : resource.url || String(resource), location.href);
  const method = String(init?.method || resource?.method || "GET").toUpperCase();
  if (url.href !== target || method !== "POST") return fetchOriginal.apply(this, arguments);
  if (!await selected || state.posts || sessionStorage.getItem("ios-one-post")) {
    state.blocked++;
    throw new Error("Unexpected selection or repeated submission");
  }
  sessionStorage.setItem("ios-one-post", "1");
  state.posts++;
  try {
    const response = await fetchOriginal.apply(this, arguments);
    state.http = response.status;
    state.url = response.url;
    const copy = response.clone();
    copy.json().then(data => { state.response = data; }).catch(e => {state.error = String(e);});
    return response;
  } catch (e) {
    state.error = String(e);
    throw e;
  }
};
done({armed: true});
