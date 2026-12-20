import { describe, expect, it } from '@ohos/hypium';
import {
  extractExportImageUrl,
  prepareArticleExportContentHtml,
  safeArticleExportStyle,
  safeArticleExportUrl
} from 'data';

export default function articleExportSanitizerTest(): void {
  describe('ArticleExportSanitizer', () => {
    it('stripsDangerousTagsScriptsFormsAndEventHandlers', 0, () => {
      const dirty = '<p onclick="alert(1)">安全正文</p>' +
        '<script>alert("xss")</script>' +
        '<style>body{background:url(https://evil.example/a.png)}</style>' +
        '<svg><onload></onload></svg>' +
        '<form action="https://evil.example"><input value="x"><button>提交</button></form>';
      const clean = prepareArticleExportContentHtml(dirty);

      expect(clean.indexOf('安全正文') >= 0).assertTrue();
      expect(clean.indexOf('<script') < 0).assertTrue();
      expect(clean.indexOf('alert(') < 0).assertTrue();
      expect(clean.indexOf('<style') < 0).assertTrue();
      expect(clean.indexOf('<svg') < 0).assertTrue();
      expect(clean.indexOf('<form') < 0).assertTrue();
      expect(clean.indexOf('onclick') < 0).assertTrue();
    });

    it('convertsEmbeddedMediaToPosterAndStaticLink', 0, () => {
      const html = '<video src="https://video.zhihu.com/v1" poster="https://pic1.zhimg.com/cover.jpg" title="演示视频"></video>' +
        '<iframe src="javascript:alert(1)"></iframe>';
      const clean = prepareArticleExportContentHtml(html);

      expect(clean.indexOf('<video') < 0).assertTrue();
      expect(clean.indexOf('<iframe') < 0).assertTrue();
      expect(clean.indexOf('https://pic1.zhimg.com/cover.jpg') >= 0).assertTrue();
      expect(clean.indexOf('https://video.zhihu.com/v1') >= 0).assertTrue();
      expect(clean.indexOf('演示视频') >= 0).assertTrue();
      expect(clean.indexOf('javascript:') < 0).assertTrue();
    });

    it('normalizesImageSourcesAndPrioritizesOriginalToken', 0, () => {
      const attrs: Map<string, string> = new Map<string, string>([
        ['data-original-token', 'v2-abcdef123456'],
        ['data-original', 'https://pic2.zhimg.com/orig.png'],
        ['src', 'https://pic3.zhimg.com/small.png']
      ]);
      expect(extractExportImageUrl((name: string): string => attrs.get(name) ?? ''))
        .assertEqual('https://pic1.zhimg.com/v2-abcdef123456');

      const html = '<img class="lazy content-img" data-actualsrc="https://pic2.zhimg.com/a.jpg" src="data:image/svg+xml;base64,PHN2Zz4=" />' +
        '<img src="http://insecure.example/plain.jpg" />';
      const clean = prepareArticleExportContentHtml(html);
      expect(clean.indexOf('src="https://pic2.zhimg.com/a.jpg"') >= 0).assertTrue();
      expect(clean.indexOf('loading="eager"') >= 0).assertTrue();
      expect(clean.indexOf('lazy') < 0).assertTrue();
      expect(clean.indexOf('insecure.example') < 0).assertTrue();
    });

    it('validatesExportUrlsAndResolvesRelativeLinksAgainstZhihuRoot', 0, () => {
      expect(safeArticleExportUrl('/question/123', false)).assertEqual('https://www.zhihu.com/question/123');
      expect(safeArticleExportUrl('//pic1.zhimg.com/a.png', true)).assertEqual('https://pic1.zhimg.com/a.png');
      expect(safeArticleExportUrl('#ref-1', false)).assertEqual('#ref-1');
      expect(safeArticleExportUrl('#ref-1', true)).assertUndefined();
      expect(safeArticleExportUrl('http://example.com/a', false)).assertEqual('http://example.com/a');
      expect(safeArticleExportUrl('http://example.com/a.png', true)).assertUndefined();
      expect(safeArticleExportUrl('javascript:alert(1)', false)).assertUndefined();
      expect(safeArticleExportUrl('https://user:pass@example.com/a', false)).assertUndefined();
      expect(safeArticleExportUrl('https://example.com/a\\b', false)).assertUndefined();
      expect(safeArticleExportUrl('data:image/png;base64,iVBORw0KGgo=', true))
        .assertEqual('data:image/png;base64,iVBORw0KGgo=');
      expect(safeArticleExportUrl('data:image/svg+xml;base64,PHN2Zz4=', true)).assertUndefined();
    });

    it('whitelistsSafeCssDeclarationsAndDropsUrlFunctions', 0, () => {
      const style = 'color: #1e293b; background-image: url(https://evil.example/x.png); ' +
        'text-align: center; font-weight: 700; position: fixed; font-size: 16px';
      expect(safeArticleExportStyle(style))
        .assertEqual('color:#1e293b;text-align:center;font-weight:700;font-size:16px');
    });

    it('preservesFootnoteSupAttributesAndSanitizesFootnoteUrl', 0, () => {
      const html = '<p>正文<sup data-draft-type="reference" data-numero="1" data-text="来源" data-url="https://example.com/ref">[1]</sup>' +
        '<sup data-draft-type="reference" data-numero="2" data-text="恶意" data-url="javascript:alert(1)">[2]</sup></p>';
      const clean = prepareArticleExportContentHtml(html);
      expect(clean.indexOf('data-draft-type="reference"') >= 0).assertTrue();
      expect(clean.indexOf('data-url="https://example.com/ref"') >= 0).assertTrue();
      expect(clean.indexOf('javascript:') < 0).assertTrue();
    });
  });
}
