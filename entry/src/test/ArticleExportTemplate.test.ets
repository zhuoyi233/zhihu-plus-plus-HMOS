import { describe, expect, it } from '@ohos/hypium';
import {
  ArticleExportImageWidth,
  ArticleExportKind,
  ArticleExportSource,
  buildArticleExportCommentsHtml,
  buildArticleExportHtml,
  injectArticleExportWebViewCsp,
  prepareArticleExportComment
} from 'data';

function makeSource(
  contentHtml: string,
  createdAt: number = 1700000000,
  updatedAt: number = 1700000000
): ArticleExportSource {
  return {
    kind: ArticleExportKind.ANSWER,
    id: '42',
    title: '测试标题 <script>',
    authorName: '测试作者',
    authorBio: '作者简介',
    authorAvatarSrc: 'https://pic1.zhimg.com/avatar.jpg',
    voteUpCount: 321,
    commentCount: 45,
    contentHtml: contentHtml,
    createdAt: createdAt,
    updatedAt: updatedAt
  };
}

export default function articleExportTemplateTest(): void {
  describe('ArticleExportTemplate', () => {
    it('replacesTemplatePlaceholdersInSinglePassWithoutExpandingBodyTokens', 0, () => {
      const exportTs = new Date(2026, 2, 15, 10, 20, 0).getTime();
      const html = buildArticleExportHtml(
        makeSource('<p>正文中包含 {{title}} 与 {{authorName}} 占位符</p>'),
        true,
        '',
        ArticleExportImageWidth.WIDE,
        exportTs
      );

      expect(html.indexOf('max-width: 960px;') >= 0).assertTrue();
      expect(html.indexOf('测试标题 &lt;script&gt;') >= 0).assertTrue();
      expect(html.indexOf('正文中包含 {{title}} 与 {{authorName}} 占位符') >= 0).assertTrue();
      expect(html.indexOf('导出日期：2026-03-15 10:20') >= 0).assertTrue();
      expect(html.indexOf('class="export-credit"') >= 0).assertTrue();
    });

    it('hidesEditedDateWhenEqualToCreatedAndRespectsAttributionToggle', 0, () => {
      const sameTimeHtml = buildArticleExportHtml(
        makeSource('<p>正文</p>', 1700000000, 1700000000),
        false,
        '',
        ArticleExportImageWidth.NARROW,
        1700100000000
      );
      expect(sameTimeHtml.indexOf('class="export-footer-line is-hidden"') >= 0).assertTrue();
      expect(sameTimeHtml.indexOf('class="export-credit is-hidden"') >= 0).assertTrue();
      expect(sameTimeHtml.indexOf('max-width: 480px;') >= 0).assertTrue();

      const editedHtml = buildArticleExportHtml(
        makeSource('<p>正文</p>', 1700000000, 1700050000),
        true,
        '',
        ArticleExportImageWidth.STANDARD,
        1700100000000
      );
      expect(editedHtml.indexOf('编辑日期：') >= 0).assertTrue();
      expect(editedHtml.indexOf('class="export-footer-line is-hidden"') < 0).assertTrue();
    });

    it('preparesExportCommentWithCommentImageAndBuildsCommentsHtml', 0, () => {
      const prepared = prepareArticleExportComment(
        '热评作者',
        '<p>很有道理</p><p><a class="comment_img" href="https://pic1.zhimg.com/c.jpg">查看图片</a></p>',
        '2026-03-15 09:00'
      );
      expect(prepared.imageSrc).assertEqual('https://pic1.zhimg.com/c.jpg');
      expect(prepared.contentHtml.indexOf('很有道理') >= 0).assertTrue();
      expect(prepared.contentHtml.indexOf('comment_img') < 0).assertTrue();

      const section = buildArticleExportCommentsHtml([prepared], 3);
      expect(section.indexOf('热门评论 (前 1 条)') >= 0).assertTrue();
      expect(section.indexOf('class="comment-image"') >= 0).assertTrue();
      expect(section.indexOf('https://pic1.zhimg.com/c.jpg') >= 0).assertTrue();
    });

    it('injectsStrictContentSecurityPolicyIntoHead', 0, () => {
      const html = buildArticleExportHtml(makeSource('<p>正文</p>'), true);
      const hardened = injectArticleExportWebViewCsp(html);
      expect(hardened.indexOf('Content-Security-Policy') >= 0).assertTrue();
      expect(hardened.indexOf("default-src 'none'") >= 0).assertTrue();
    });
  });
}
