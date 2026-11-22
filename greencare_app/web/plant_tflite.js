import { loadLiteRt, loadAndCompile, Tensor } from "./litert/index.js";

const INPUT_SIZE = 320;
let initPromise = null;
let compiledModel = null;

async function fetchModelBytes() {
  const candidates = [
    "./assets/assets/models/plant_detector_int8.tflite",
    "./assets/models/plant_detector_int8.tflite",
  ];
  for (const url of candidates) {
    try {
      const res = await fetch(url);
      if (res.ok) {
        return new Uint8Array(await res.arrayBuffer());
      }
    } catch (_) {
      // Try next candidate
    }
  }
  throw new Error("Could not load plant_detector_int8.tflite asset.");
}

async function ensureModelReady() {
  if (compiledModel) return compiledModel;
  if (!initPromise) {
    initPromise = (async () => {
      await loadLiteRt("./litert/wasm/");
      const modelBytes = await fetchModelBytes();
      compiledModel = await loadAndCompile(modelBytes, { accelerator: "wasm" });
      return compiledModel;
    })().catch((err) => {
      initPromise = null;
      throw err;
    });
  }
  return initPromise;
}

function preprocessToNchw(bmp) {
  const origWidth = bmp.width;
  const origHeight = bmp.height;
  const scale = Math.min(INPUT_SIZE / origWidth, INPUT_SIZE / origHeight);
  const newW = Math.round(origWidth * scale);
  const newH = Math.round(origHeight * scale);
  const padX = Math.floor((INPUT_SIZE - newW) / 2);
  const padY = Math.floor((INPUT_SIZE - newH) / 2);

  const canvas = document.createElement("canvas");
  canvas.width = INPUT_SIZE;
  canvas.height = INPUT_SIZE;
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  ctx.fillStyle = "rgb(114, 114, 114)";
  ctx.fillRect(0, 0, INPUT_SIZE, INPUT_SIZE);
  ctx.drawImage(bmp, padX, padY, newW, newH);

  const rgba = ctx.getImageData(0, 0, INPUT_SIZE, INPUT_SIZE).data;
  const planeSize = INPUT_SIZE * INPUT_SIZE;
  const nchw = new Float32Array(3 * planeSize);
  for (let i = 0; i < planeSize; i++) {
    const p = i * 4;
    nchw[i] = rgba[p] / 255.0;
    nchw[planeSize + i] = rgba[p + 1] / 255.0;
    nchw[planeSize * 2 + i] = rgba[p + 2] / 255.0;
  }
  return { nchw, origWidth, origHeight };
}

async function detect(imageBytes) {
  const model = await ensureModelReady();
  const blob = new Blob([imageBytes]);
  const bmp = await createImageBitmap(blob);
  let inputTensor = null;
  let outputs = null;
  let cpuTensor = null;

  try {
    const { nchw, origWidth, origHeight } = preprocessToNchw(bmp);
    inputTensor = new Tensor(nchw, [1, 3, INPUT_SIZE, INPUT_SIZE]);
    outputs = await Promise.resolve(model.run(inputTensor));
    const firstOut = outputs[0];
    cpuTensor = firstOut.moveTo ? await firstOut.moveTo("wasm") : firstOut;
    const rawTyped = cpuTensor.toTypedArray();
    const copy = new Float32Array(rawTyped.length);
    copy.set(rawTyped);
    return {
      origWidth,
      origHeight,
      output: copy,
    };
  } finally {
    bmp.close();
    if (inputTensor) inputTensor.delete();
    if (cpuTensor && (!outputs || cpuTensor !== outputs[0])) {
      cpuTensor.delete();
    }
    if (outputs) {
      for (const t of outputs) {
        t.delete();
      }
    }
  }
}

window.greenCareTflite = {
  warmup: () => ensureModelReady().then(() => true),
  detect,
};
