import { UIContext } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { previewImageSize } from './ReaderImageSizing';

export enum ReaderImageInk {
  NONE,
  DARK,
  LIGHT
}

/** 只处理黑白单色线稿。正文随主题切换，全屏预览始终是深色背景。 */
export function readerImageBackdrop(ink: ReaderImageInk, dark: boolean): string {
  if (dark && ink === ReaderImageInk.DARK) {
    return '#E5E5E5';
  }
  if (!dark && ink === ReaderImageInk.LIGHT) {
    return '#202020';
  }
  return '#00000000';
}

/** 输入为紧密排列的预乘 RGBA/BGRA。仅检查 Contain 画面内部，排除留白和取整边缘。 */
export function readerImageInk(bytes: Uint8Array, width: number, height: number, ratio: number): ReaderImageInk {
  const size = previewImageSize(ratio, width, height);
  const left = Math.ceil((width - size.width) / 2) + 1;
  const top = Math.ceil((height - size.height) / 2) + 1;
  const area = (width - 2 * left) * (height - 2 * top);
  if (width * height * 4 !== bytes.length || width <= 2 * left || height <= 2 * top) {
    return ReaderImageInk.NONE;
  }
  let clear = 0;
  let strokes = 0;
  let min = 255;
  let max = 0;
  for (let y = top; y < height - top; y++) {
    for (let x = left; x < width - left; x++) {
      const i = (y * width + x) * 4;
      const alpha = bytes[i + 3];
      if (alpha === 0) {
        clear++;
      }
      // 忽略极淡的抗锯齿边缘，其余笔画先还原预乘颜色，避免把透明度变化当成灰阶变化。
      if (alpha < 32) {
        continue;
      }
      min = Math.min(min, Math.min(bytes[i], bytes[i + 1], bytes[i + 2]) * 255 / alpha);
      max = Math.max(max, Math.max(bytes[i], bytes[i + 1], bytes[i + 2]) * 255 / alpha);
      if (max - min > 12) {
        return ReaderImageInk.NONE;
      }
      strokes++;
    }
  }
  // 排除零星透明孔洞、空图及中灰色图案。任意明显异色像素均否决，不按平均色猜测。
  if (clear < area * 0.1 || strokes < 8) {
    return ReaderImageInk.NONE;
  }
  return max <= 80 ? ReaderImageInk.DARK : min >= 175 ? ReaderImageInk.LIGHT : ReaderImageInk.NONE;
}

const SAMPLE_EDGE = 160;

function waitForPaint(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => { setTimeout(resolve, ms); });
}

interface ReaderImageSample {
  bytes: Uint8Array;
  width: number;
  height: number;
}

async function readSample(ui: UIContext, id: number, scale: number): Promise<ReaderImageSample | undefined> {
  // 只读取 Image 自身，复用 ArkUI 的解码结果，不截取页面或重新请求图片。
  let map: image.PixelMap | undefined = undefined;
  try {
    map = await ui.getComponentSnapshot().getWithUniqueId(id, { scale: scale, waitUntilRenderFinished: true });
    const info = map.getImageInfoSync();
    const width = info.size.width;
    const height = info.size.height;
    if (info.alphaType !== image.AlphaType.PREMUL || width > SAMPLE_EDGE + 2 || height > SAMPLE_EDGE + 2 ||
      (info.pixelFormat !== image.PixelMapFormat.RGBA_8888 && info.pixelFormat !== image.PixelMapFormat.BGRA_8888)) {
      return undefined;
    }
    const pixels = new ArrayBuffer(width * height * 4);
    await map.readPixelsToBuffer(pixels);
    const bytes = new Uint8Array(pixels);
    // 解码回调可能早于首帧绘制。全透明的空帧没有判定依据，不写入缓存。
    if (!new Uint32Array(pixels).some((pixel: number): boolean => pixel !== 0)) {
      return undefined;
    }
    return { bytes: bytes, width: width, height: height };
  } catch (_error) {
    return undefined;
  } finally {
    await map?.release();
  }
}

/** 仅缓存图床图片的判定，不保留像素或绑定主题色。 */
const inkCache: Map<string, ReaderImageInk> = new Map();

export class ReaderImageProbe {
  private generation: number = 0;
  private started: boolean = false;

  reset(): void {
    this.generation++;
    this.started = false;
  }

  private async capture(ui: UIContext, id: string, generation: number, delay: number):
    Promise<ReaderImageSample | undefined> {
    await waitForPaint(delay);
    if (generation !== this.generation) {
      return undefined;
    }
    const node = ui.getFrameNodeById(id);
    if (node === null || !node.isAttached()) {
      return undefined;
    }
    const size = node.getMeasuredSize();
    const edge = Math.max(size.width, size.height);
    if (edge <= 0) {
      return undefined;
    }
    return readSample(ui, node.getUniqueId(), Math.min(1, SAMPLE_EDGE / edge));
  }

  async inspect(ui: UIContext, id: string, url: string, ratio: number,
    apply: (ink: ReaderImageInk) => void): Promise<void> {
    if (this.started || /\.(gif|apng|jpe?g)(?:[?#]|$)/i.test(url)) {
      return;
    }
    const cached = inkCache.get(url);
    if (cached !== undefined) {
      this.started = true;
      apply(cached);
      return;
    }
    let completed = false;
    const generation = this.generation;
    try {
      this.started = true;
      // 等待 Image 应用源图宽高比并绘制，避免采到占位画面。
      let sample = await this.capture(ui, id, generation, 32);
      if (sample === undefined && generation === this.generation) {
        sample = await this.capture(ui, id, generation, 80);
      }
      if (sample === undefined || generation !== this.generation) {
        return;
      }
      let ink = readerImageInk(sample.bytes, sample.width, sample.height, ratio);
      if (ink !== ReaderImageInk.NONE) {
        // 原图 token 常无扩展名。仅对候选线稿复查另一帧，画面变化时放弃铺底。
        const next = await this.capture(ui, id, generation, 100);
        if (generation !== this.generation || next === undefined ||
          next.width !== sample.width || next.height !== sample.height) {
          return;
        }
        const pixels = new Uint32Array(next.bytes.buffer);
        if (new Uint32Array(sample.bytes.buffer).some((pixel: number, i: number): boolean => pixel !== pixels[i])) {
          ink = ReaderImageInk.NONE;
        }
      }
      if (inkCache.size >= 64) {
        inkCache.delete(inkCache.keys().next().value);
      }
      inkCache.set(url, ink);
      completed = true;
      apply(ink);
    } catch (_error) {
      // 节点已离开视口或设备不支持快照时保留原图。
    } finally {
      if (generation === this.generation && !completed) {
        this.started = false;
      }
    }
  }
}
