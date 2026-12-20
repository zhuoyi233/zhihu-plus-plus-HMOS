import { describe, expect, it } from '@ohos/hypium';
import { anonymousFormulaHeaders, isFormulaSvgResponse } from 'reader';
import {
  ArticleExportBudgetExceededError,
  articleExportCaptureOffsets,
  inlineArticleExportImagesInHtml,
  resolveArticleExportImageMimeType,
  sampleArticleExportFrame
} from 'data';

export default function articleExportImagesTest(): void {
  describe('ArticleExportImages', () => {
    it('limitsAnonymousFormulaHeadersToZhihuEquationsAndIsolatesReaderCookies', 0, () => {
      const url = 'https://www.zhihu.com/equation?tex=S%5E1';
      const readerHeaders = anonymousFormulaHeaders(url);
      if (readerHeaders !== undefined) {
        readerHeaders['Cookie'] = 'test';
      }
      const headers = anonymousFormulaHeaders(url);
      expect(headers?.['Accept']).assertEqual('image/svg+xml');
      expect((headers?.['User-Agent'] ?? '').length > 0).assertTrue();
      expect(headers?.['Cookie'] === undefined).assertTrue();
      expect(anonymousFormulaHeaders('https://www.zhihu.com/unhuman?tex=x') === undefined).assertTrue();
      expect(anonymousFormulaHeaders('https://pic1.zhimg.com/equation?tex=x') === undefined).assertTrue();
    });

    it('rejectsVerificationPagesMasqueradingAsEquationImages', 0, () => {
      const svg = '<svg></svg>';
      const html = '<html>';
      expect(isFormulaSvgResponse('image/svg+xml; charset=utf-8', svg)).assertTrue();
      expect(isFormulaSvgResponse('text/html', svg)).assertFalse();
      expect(isFormulaSvgResponse('image/svg+xml', html)).assertFalse();
    });

    it('coversLongPagesWithoutGapsOrScrollingBeyondTheLastScreen', 0, () => {
      expect(articleExportCaptureOffsets(700, 800).join(',')).assertEqual('0');
      expect(articleExportCaptureOffsets(800, 800).join(',')).assertEqual('0');
      expect(articleExportCaptureOffsets(801, 800).join(',')).assertEqual('0,1');
      const offsets = articleExportCaptureOffsets(3846, 800);
      expect(offsets[offsets.length - 1]).assertEqual(3046);
      for (let i = 1; i < offsets.length; i += 1) {
        expect(offsets[i] > offsets[i - 1] && offsets[i] - offsets[i - 1] < 800).assertTrue();
      }
    });

    it('keepsFrameSamplesIndependentOfTheReusablePixelBuffer', 0, () => {
      const buffer = new ArrayBuffer(4096 * 4);
      const pixels = new Uint32Array(buffer);
      pixels.fill(10);
      const previous = sampleArticleExportFrame(buffer);
      pixels.fill(20);
      const next = sampleArticleExportFrame(buffer);
      expect(previous.length < pixels.length).assertTrue();
      expect(previous[0]).assertEqual(10);
      expect(next[0]).assertEqual(20);
    });

    it('keepsInlineBase64PaddingWithoutDownloadingItAgain', 0, async () => {
      const html = '<img src="data:image/png;base64,Zg=="><img src="data:image/png;base64,Zm8=">';
      let calls = 0;
      const result = await inlineArticleExportImagesInHtml(html, async (): Promise<string> => {
        calls += 1;
        return '';
      });
      expect(calls).assertEqual(0);
      expect(result.includes('data:image/png;base64,Zg==')).assertTrue();
      expect(result.includes('data:image/png;base64,Zm8=')).assertTrue();
    });

    it('resolvesImageMimeTypeFromHeaderExtensionAndMagicBytes', 0, () => {
      const pngMagic = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
      const webpMagic = new Uint8Array([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);

      expect(resolveArticleExportImageMimeType('image/png; charset=utf-8', 'https://pic1.zhimg.com/a', new Uint8Array([])))
        .assertEqual('image/png');
      expect(resolveArticleExportImageMimeType(undefined, 'https://pic1.zhimg.com/a.webp?size=1', new Uint8Array([])))
        .assertEqual('image/webp');
      expect(resolveArticleExportImageMimeType('application/octet-stream', 'https://pic1.zhimg.com/raw', pngMagic))
        .assertEqual('image/png');
      expect(resolveArticleExportImageMimeType(undefined, 'https://pic1.zhimg.com/raw', webpMagic))
        .assertEqual('image/webp');
    });

    it('deduplicatesImagesAndPreservesDocumentStyles', 0, async () => {
      const html = '<!DOCTYPE html><html><head><style>.a > .b { color: #123; }</style></head>' +
        '<body><img class="lazy" src="https://pic1.zhimg.com/same.png" srcset="x 2x" />' +
        '<img src="https://pic1.zhimg.com/same.png" /></body></html>';
      let calls = 0;
      const result = await inlineArticleExportImagesInHtml(html, async (_url: string): Promise<string> => {
        calls += 1;
        return 'data:image/png;base64,AAAA';
      });

      expect(calls).assertEqual(1);
      expect(result.indexOf('.a > .b { color: #123; }') >= 0).assertTrue();
      expect(result.indexOf('data:image/png;base64,AAAA') >= 0).assertTrue();
      expect(result.indexOf('srcset') < 0).assertTrue();
      expect(result.indexOf('lazy') < 0).assertTrue();
    });

    it('replacesFailedImagesWithPlaceholderOrKeepsOriginalAccordingToOption', 0, async () => {
      const html = '<html><body><img src="https://pic1.zhimg.com/broken.png" alt="示意图" /></body></html>';
      const placeholderResult = await inlineArticleExportImagesInHtml(
        html,
        async (_url: string): Promise<string> => {
          throw new Error('network failed');
        },
        { replaceFailedImagesWithPlaceholder: true }
      );
      expect(placeholderResult.indexOf('export-image-placeholder') >= 0).assertTrue();
      expect(placeholderResult.indexOf('[图片加载失败] 示意图') >= 0).assertTrue();

      const originalResult = await inlineArticleExportImagesInHtml(
        html,
        async (_url: string): Promise<string> => {
          throw new Error('network failed');
        },
        { useOriginalOnImageFetchFailure: true }
      );
      expect(originalResult.indexOf('https://pic1.zhimg.com/broken.png') >= 0).assertTrue();
    });

    it('preservesLargeInlineAttributesAndEscapesOtherAttributes', 0, async () => {
      const src = 'data:image/jpeg;base64,' + 'AB+/'.repeat(262144);
      const html = '<img src="https://pic1.zhimg.com/test.jpg" alt="A &amp; B &quot;C&quot;">';
      const result = await inlineArticleExportImagesInHtml(html, async (): Promise<string> => src);
      expect(result.includes(`src="${src}"`)).assertTrue();
      expect(result.includes('alt="A &amp; B &quot;C&quot;"')).assertTrue();
    });

    it('doesNotScheduleMoreDownloadsAfterCancellation', 0, async () => {
      const html = '<img src="https://pic1.zhimg.com/a.jpg"><img src="https://pic1.zhimg.com/b.jpg">';
      let calls = 0;
      const result = await inlineArticleExportImagesInHtml(html, async (): Promise<string> => {
        calls += 1;
        return 'data:image/jpeg;base64,AAAA';
      }, { concurrency: 1, isCancelled: (): boolean => calls > 0 });
      expect(calls).assertEqual(1);
      expect(result).assertEqual(html);
    });

    it('abortsWithoutFallbackWhenBudgetExceeded', 0, async () => {
      const html = '<html><body><img src="https://pic1.zhimg.com/huge.png" /></body></html>';
      let caughtBudgetError = false;
      try {
        await inlineArticleExportImagesInHtml(
          html,
          async (_url: string): Promise<string> => {
            throw new ArticleExportBudgetExceededError();
          },
          { replaceFailedImagesWithPlaceholder: true }
        );
      } catch (error) {
        caughtBudgetError = error instanceof ArticleExportBudgetExceededError;
      }
      expect(caughtBudgetError).assertTrue();
    });
  });
}
