import { describe, expect, it } from '@ohos/hypium';
import {
  ArticleExportBudgetExceededError,
  base64EncodeBytes,
  inlineArticleExportImagesInHtml,
  resolveArticleExportImageMimeType
} from 'data';

export default function articleExportImagesTest(): void {
  describe('ArticleExportImages', () => {
    it('encodesBase64BytesAccordingToRfc4648', 0, () => {
      expect(base64EncodeBytes(new Uint8Array([]))).assertEqual('');
      expect(base64EncodeBytes(new Uint8Array([0x66]))).assertEqual('Zg==');
      expect(base64EncodeBytes(new Uint8Array([0x66, 0x6f]))).assertEqual('Zm8=');
      expect(base64EncodeBytes(new Uint8Array([0x66, 0x6f, 0x6f]))).assertEqual('Zm9v');
      expect(base64EncodeBytes(new Uint8Array([0x4d, 0x61, 0x6e]))).assertEqual('TWFu');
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
