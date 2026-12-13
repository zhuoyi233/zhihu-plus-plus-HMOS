import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import {
  ARTICLE_EXPORT_FOOTNOTES_JS,
  ArticleExportImageWidth,
  articleExportViewportWidthCss
} from 'data';
import {
  ArticleWebRenderJob,
  ArticleWebRenderMode
} from '../platform/ArticleExportService';

const WEB_SNAPSHOT_MAX_EDGE_PX: number = 16000;
const WEB_SNAPSHOT_MIN_READABLE_WIDTH_PX: number = 320;
const WEB_RENDER_PREFERRED_SCALE: number = 2;
const WEB_STABILITY_MAX_ATTEMPTS: number = 24;
const WEB_STABILITY_REQUIRED_PASSES: number = 2;

const MEASURE_READY_STATE_JS: string = `(function() {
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
  return trimmed.startsWith('data:text/html');
}

/**
 * 隐藏 ArkWeb 渲染宿主：用于将已内联图片、带严格 CSP 的导出 HTML 渲染为
 * 可选取文字的 A4 PDF（createPdf）或完整长图 JPEG（webPageSnapshot）。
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
  private finished: boolean = false;
  private disposed: boolean = false;
  private timeoutHandle: number = -1;
  private pollHandle: number = -1;

  aboutToAppear(): void {
    try {
      webview.WebviewController.enableWholeWebPageDrawing();
    } catch (_error) {
      // 若 Web 引擎已在 EntryAbility 初始化时开启，此处安全忽略
    }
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
      // baseUrl 与 historyUrl 传单空格：遵循官方 loadData 规范，既防止 CSS 中的 # 截断，又不赋予知乎 origin。
      this.controller.loadData(this.job.html, 'text/html', 'UTF-8', ' ', ' ');
    } catch (error) {
      const detail = error instanceof Error ? error.message : '加载导出内容失败';
      this.fail(detail);
    }
  }

  private handlePageLoaded(): void {
    if (!this.loadDataStarted || this.finished || this.disposed) {
      return;
    }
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

          if (height <= 1 && attempt >= WEB_STABILITY_MAX_ATTEMPTS) {
            this.fail('内容为空');
            return;
          }

          const nextStablePasses = (imagesReady && height > 1 && height === lastHeight) ? stablePasses + 1 : 0;
          if (height > 1 && (nextStablePasses >= WEB_STABILITY_REQUIRED_PASSES || attempt >= WEB_STABILITY_MAX_ATTEMPTS)) {
            this.captureOutput(height);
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
      this.captureImage(contentHeightCss);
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

  private captureImage(contentHeightCss: number): void {
    const viewportWidthCss = articleExportViewportWidthCss(this.job.width);
    const maxScaleByHeight = WEB_SNAPSHOT_MAX_EDGE_PX / Math.max(1, contentHeightCss);
    const maxScaleByWidth = WEB_SNAPSHOT_MAX_EDGE_PX / Math.max(1, viewportWidthCss);
    const scale = Math.min(WEB_RENDER_PREFERRED_SCALE, maxScaleByHeight, maxScaleByWidth);
    const renderWidthPx = Math.max(1, Math.round(viewportWidthCss * scale));
    const renderHeightPx = Math.max(1, Math.round(contentHeightCss * scale));

    if (renderWidthPx < WEB_SNAPSHOT_MIN_READABLE_WIDTH_PX) {
      this.fail('内容超出导出大小限制，未截断或保存不完整内容');
      return;
    }

    const snapshotInfo: webview.SnapshotInfo = {
      id: `zhihu_export_${this.job.id}`,
      size: {
        width: `${renderWidthPx}px`,
        height: `${renderHeightPx}px`
      }
    };

    try {
      this.controller.webPageSnapshot(snapshotInfo, (error: BusinessError, result: webview.SnapshotResult): void => {
        if (this.finished || this.disposed) {
          result?.imagePixelMap?.release();
          return;
        }
        if (error !== undefined && error !== null) {
          result?.imagePixelMap?.release();
          this.fail(error.message ?? '无法完整渲染待导出的内容');
          return;
        }
        if (result === undefined || result.status !== true || result.imagePixelMap === undefined) {
          result?.imagePixelMap?.release();
          this.fail('无法完整渲染待导出的内容');
          return;
        }
        void this.encodeSnapshotToJpeg(result.imagePixelMap);
      });
    } catch (error) {
      const detail = error instanceof Error ? error.message : '无法完整渲染待导出的内容';
      this.fail(detail);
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
      try {
        pixelMap.release();
      } catch (_ignored) {
      }
    }
  }

  build() {
    Column() {
      Web({ src: 'about:blank', controller: this.controller })
        .width(articleExportViewportWidthCss(this.job.width))
        .height(800)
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
        .onControllerAttached((): void => {
          this.startLoadHtml();
        })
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
    .width(1)
    .height(1)
    .clip(true)
    .opacity(0.01)
    .hitTestBehavior(HitTestMode.None)
  }
}
