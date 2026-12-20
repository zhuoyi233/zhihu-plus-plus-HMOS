import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import {
  ARTICLE_EXPORT_FOOTNOTES_JS,
  ArticleExportImageWidth,
  articleExportCaptureOffsets,
  articleExportViewportWidthCss,
  sampleArticleExportFrame
} from 'data';
import {
  ArticleWebRenderJob,
  ArticleWebRenderMode
} from '../platform/ArticleExportService';

const WEB_SNAPSHOT_MAX_EDGE_PX: number = 16000;
const WEB_SNAPSHOT_MIN_READABLE_WIDTH_PX: number = 320;
const WEB_RENDER_PREFERRED_SCALE: number = 2;
const WEB_VIEWPORT_HEIGHT: number = 800;
const WEB_STABILITY_MAX_ATTEMPTS: number = 24;
const WEB_STABILITY_REQUIRED_PASSES: number = 2;
const EXPORT_DOCUMENT_URL: string = 'https://export.invalid/';

const MEASURE_READY_STATE_JS: string = `(function() {
  var article = document.querySelector('main.page > article.content');
  if (!article || !article.getBoundingClientRect().height ||
      !(article.textContent.trim() || article.querySelector('img, svg, table, hr'))) {
    return JSON.stringify({ ready: false, height: 0 });
  }
  var imgs = document.images || [];
  var allImagesDone = true;
  for (var i = 0; i < imgs.length; i++) {
    if (!imgs[i].complete) {
      allImagesDone = false;
      break;
    }
  }
  var docEl = document.documentElement;
  var body = document.body;
  var h = Math.max(
    docEl ? docEl.scrollHeight : 0,
    body ? body.scrollHeight : 0,
    body ? body.offsetHeight : 0
  );
  return JSON.stringify({ ready: allImagesDone, height: Math.ceil(h) });
})();`;

interface WebMeasureSnapshot {
  readonly ready: boolean;
  readonly height: number;
}

function parseWebMeasureResult(raw: string): WebMeasureSnapshot | undefined {
  try {
    let text = raw.trim();
    if (text.startsWith('"') && text.endsWith('"')) {
      text = JSON.parse(text) as string;
    }
    const parsed = JSON.parse(text) as Record<string, Object>;
    const ready = parsed['ready'] === true;
    const heightVal = parsed['height'];
    const height = typeof heightVal === 'number' && Number.isFinite(heightVal) ? Math.ceil(heightVal) : 0;
    return { ready: ready, height: height };
  } catch (_error) {
    return undefined;
  }
}

function isAllowedExportWebUrl(rawUrl: string): boolean {
  const trimmed = rawUrl.trim();
  if (trimmed.length === 0 || trimmed === 'about:blank') {
    return true;
  }
  return trimmed === EXPORT_DOCUMENT_URL || trimmed.startsWith('data:text/html');
}

/**
 * 隐藏 ArkWeb 渲染宿主：用于将已内联图片、带严格 CSP 的导出 HTML 渲染为
 * 可选取文字的 A4 PDF 或逐屏拼接的长图 JPEG。
 * 仅在导出 PDF/图片期间临时挂载，完成后立即卸载释放渲染进程资源。
 */
@Component
export struct ArticleExportWebRenderer {
  @Prop job: ArticleWebRenderJob = {
    id: 0,
    mode: ArticleWebRenderMode.PDF,
    html: '',
    width: ArticleExportImageWidth.STANDARD,
    timeoutMs: 30000
  };
  onPdfReady: (jobId: number, pdfBytes: Uint8Array) => void = (): void => {};
  onImageReady: (jobId: number, jpegBuffer: ArrayBuffer) => void = (): void => {};
  onRenderError: (jobId: number, message: string) => void = (): void => {};

  private readonly controller: webview.WebviewController = new webview.WebviewController();
  private loadDataStarted: boolean = false;
  private measuring: boolean = false;
  private readonly webId: string = `zhihu_export_${Date.now()}`;
  private finished: boolean = false;
  private disposed: boolean = false;
  private timeoutHandle: number = -1;
  private pollHandle: number = -1;

  aboutToAppear(): void {
    const timeoutMs = Math.max(5000, this.job.timeoutMs);
    this.timeoutHandle = setTimeout((): void => {
      this.fail('超时');
    }, timeoutMs);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.finished = true;
    this.clearTimers();
  }

  private clearTimers(): void {
    if (this.timeoutHandle >= 0) {
      clearTimeout(this.timeoutHandle);
      this.timeoutHandle = -1;
    }
    if (this.pollHandle >= 0) {
      clearTimeout(this.pollHandle);
      this.pollHandle = -1;
    }
  }

  private fail(message: string): void {
    if (this.finished || this.disposed) {
      return;
    }
    this.finished = true;
    this.clearTimers();
    this.onRenderError(this.job.id, message);
  }

  private startLoadHtml(): void {
    if (this.loadDataStarted || this.finished || this.disposed) {
      return;
    }
    this.loadDataStarted = true;
    try {
      // 以独立的离线文档加载，避免初始 about:blank 导航覆盖导出正文。
      this.controller.loadData(this.job.html, 'text/html', 'UTF-8', EXPORT_DOCUMENT_URL, EXPORT_DOCUMENT_URL);
    } catch (error) {
      const detail = error instanceof Error ? error.message : '加载导出内容失败';
      this.fail(detail);
    }
  }

  private handlePageLoaded(): void {
    if (this.finished || this.disposed || this.measuring) {
      return;
    }
    if (!this.loadDataStarted) {
      this.startLoadHtml();
      return;
    }
    this.measuring = true;
    this.controller.runJavaScript(ARTICLE_EXPORT_FOOTNOTES_JS)
      .then((): void => {
        if (!this.finished && !this.disposed) {
          this.scheduleReadinessPoll(0, -1, 0);
        }
      })
      .catch((): void => {
        if (!this.finished && !this.disposed) {
          this.scheduleReadinessPoll(0, -1, 0);
        }
      });
  }

  private scheduleReadinessPoll(attempt: number, lastHeight: number, stablePasses: number): void {
    if (this.finished || this.disposed) {
      return;
    }
    const delayMs = attempt === 0 ? 320 : 160;
    this.pollHandle = setTimeout((): void => {
      if (this.finished || this.disposed) {
        return;
      }
      this.controller.runJavaScript(MEASURE_READY_STATE_JS)
        .then((rawResult: string): void => {
          if (this.finished || this.disposed) {
            return;
          }
          const measured = parseWebMeasureResult(rawResult);
          const height = measured !== undefined ? measured.height : 0;
          const imagesReady = measured !== undefined ? measured.ready : false;

          const nextStablePasses = (imagesReady && height > 1 && height === lastHeight) ? stablePasses + 1 : 0;
          if (nextStablePasses >= WEB_STABILITY_REQUIRED_PASSES) {
            this.captureOutput(height);
          } else if (attempt >= WEB_STABILITY_MAX_ATTEMPTS) {
            this.fail(height <= 1 ? '未加载到导出正文' : '正文排版未完成');
          } else {
            this.scheduleReadinessPoll(attempt + 1, height, nextStablePasses);
          }
        })
        .catch((): void => {
          if (attempt >= WEB_STABILITY_MAX_ATTEMPTS) {
            this.fail('无法完整渲染待导出的内容');
          } else {
            this.scheduleReadinessPoll(attempt + 1, lastHeight, 0);
          }
        });
    }, delayMs);
  }

  private captureOutput(contentHeightCss: number): void {
    if (this.finished || this.disposed) {
      return;
    }
    if (this.job.mode === ArticleWebRenderMode.PDF) {
      this.capturePdf();
    } else {
      void this.captureImage(contentHeightCss);
    }
  }

  private capturePdf(): void {
    const pdfConfig: webview.PdfConfiguration = {
      width: 8.27,
      height: 11.69,
      marginTop: 0.47,
      marginBottom: 0.47,
      marginRight: 0.39,
      marginLeft: 0.39,
      scale: 1.0,
      shouldPrintBackground: true
    };
    this.controller.createPdf(pdfConfig)
      .then((pdfData: webview.PdfData): void => {
        if (this.finished || this.disposed) {
          return;
        }
        const bytes = pdfData.pdfArrayBuffer();
        if (bytes.byteLength === 0) {
          this.fail('生成的 PDF 内容为空');
          return;
        }
        this.finished = true;
        this.clearTimers();
        this.onPdfReady(this.job.id, bytes);
      })
      .catch((error: BusinessError): void => {
        this.fail(error.message ?? '无法完整渲染待导出的内容');
      });
  }

  private async scrollForCapture(top: number): Promise<void> {
    // DOM 滚动和 ArkUI 合成异步进行，至少等到浏览器下一次绘制后再读取组件。
    await this.controller.runJavaScript(`(function() {
      window.__exportTop = -1;
      window.scrollTo(0, ${top});
      requestAnimationFrame(function() {
        requestAnimationFrame(function() {
          window.__exportTop = Math.round(window.scrollY);
        });
      });
    })();`);
  }

  private async captureImage(heightCss: number): Promise<void> {
    const widthCss = articleExportViewportWidthCss(this.job.width);
    const scale = Math.min(WEB_RENDER_PREFERRED_SCALE, WEB_SNAPSHOT_MAX_EDGE_PX / heightCss);
    if (Math.round(widthCss * scale) < WEB_SNAPSHOT_MIN_READABLE_WIDTH_PX) {
      this.fail('内容超出导出大小限制，未截断或保存不完整内容');
      return;
    }

    let output: image.PixelMap | undefined = undefined;
    try {
      const ui = this.getUIContext();
      const offsets = articleExportCaptureOffsets(heightCss, WEB_VIEWPORT_HEIGHT);
      let filled = 0;
      const outputHeight = Math.round(heightCss * scale);
      let area: image.PositionArea | undefined = undefined;
      let previous: Uint32Array | undefined = undefined;
      let attempt = 0;
      for (let index = 0; index < offsets.length;) {
        if (this.finished || this.disposed) {
          return;
        }
        const top = offsets[index];
        // 只截图已绘制的视口。将 Web 节点直接拉长时，屏外区域可能只得到白色像素。
        if (attempt === 0) {
          await this.scrollForCapture(top);
        }
        attempt += 1;
        if (attempt > 6) {
          throw new Error('页面未完成滚动绘制');
        }
        await new Promise<void>((resolve: () => void): void => {
          setTimeout(resolve, 160);
        });
        if (this.finished || this.disposed) {
          return;
        }
        const actual = Number(await this.controller.runJavaScript('window.__exportTop'));
        if (actual !== top) {
          continue;
        }
        const tile = await ui.getComponentSnapshot().get(this.webId, {
          scale: scale / ui.vp2px(1),
          waitUntilRenderFinished: true
        });
        try {
          const info = tile.getImageInfoSync();
          const width = info.size.width;
          const height = info.size.height;
          if (output === undefined) {
            output = image.createPixelMapSync({
              size: { width: width, height: outputHeight },
              pixelFormat: info.pixelFormat,
              alphaType: info.alphaType,
              editable: true
            });
          }
          // 末屏会与前一屏重叠，按底边对齐以消除缩放取整产生的空行。
          const y = Math.min(Math.round(actual * scale), outputHeight - height);
          if (y < 0 || y > filled) {
            throw new Error('截图区域不连续');
          }
          // readPixels 和 writePixels 统一使用 BGRA，直接读取原始缓冲会在 RGBA 设备上颠倒红蓝。
          if (area === undefined) {
            area = {
              pixels: new ArrayBuffer(width * height * 4), offset: 0, stride: width * 4,
              region: { x: 0, y: 0, size: info.size }
            };
          } else if (width !== area.region.size.width || height !== area.region.size.height) {
            throw new Error('截图尺寸发生变化');
          }
          area.region.y = 0;
          await tile.readPixels(area);
          const sample = sampleArticleExportFrame(area.pixels);
          const last: Uint32Array | undefined = previous;
          if (last !== undefined && sample.every((color: number, i: number): boolean => color === last[i])) {
            continue;
          }
          previous = sample;
          area.region.y = y;
          await output.writePixels(area);
          filled = y + height;
          index += 1;
          attempt = 0;
        } finally {
          tile.release();
        }
      }
      if (output === undefined || filled !== outputHeight) {
        throw new Error('未截取到完整正文');
      }
      if (!this.finished && !this.disposed) {
        await this.encodeSnapshotToJpeg(output);
      }
    } catch (_error) {
      this.fail('无法完整渲染待导出的内容');
    } finally {
      output?.release();
    }
  }

  private async encodeSnapshotToJpeg(pixelMap: image.PixelMap): Promise<void> {
    const packer = image.createImagePacker();
    try {
      const options: image.PackingOption = {
        format: 'image/jpeg',
        quality: 92
      };
      const jpegBuffer = await packer.packToData(pixelMap, options);
      if (this.finished || this.disposed) {
        return;
      }
      if (jpegBuffer.byteLength === 0) {
        this.fail('无法编码图片');
        return;
      }
      this.finished = true;
      this.clearTimers();
      this.onImageReady(this.job.id, jpegBuffer);
    } catch (_error) {
      this.fail('无法编码图片');
    } finally {
      try {
        packer.release();
      } catch (_ignored) {
      }
    }
  }

  build() {
    Column() {
      Web({ src: 'about:blank', controller: this.controller, renderMode: RenderMode.SYNC_RENDER })
        .id(this.webId)
        .width(articleExportViewportWidthCss(this.job.width))
        .height(WEB_VIEWPORT_HEIGHT)
        .backgroundColor(Color.White)
        .javaScriptAccess(true)
        .domStorageAccess(false)
        .fileAccess(false)
        .databaseAccess(false)
        .blockNetwork(true)
        .mixedMode(MixedMode.None)
        .zoomAccess(false)
        .horizontalScrollBarAccess(false)
        .verticalScrollBarAccess(false)
        .onLoadIntercept((event): boolean => {
          if (event === undefined || event.data === undefined) {
            return true;
          }
          const url = event.data.getRequestUrl();
          return !isAllowedExportWebUrl(url);
        })
        .onPageEnd((): void => {
          this.handlePageLoaded();
        })
        .onErrorReceive((event): void => {
          if (event !== undefined && event.request.isMainFrame()) {
            this.fail('加载错误');
          }
        })
    }
    .width(articleExportViewportWidthCss(this.job.width))
    .height(WEB_VIEWPORT_HEIGHT)
    .position({ x: 0, y: 0 })
    .hitTestBehavior(HitTestMode.None)
  }
}
