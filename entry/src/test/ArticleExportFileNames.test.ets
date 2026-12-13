import { describe, expect, it } from '@ohos/hypium';
import {
  ArticleExportImageWidth,
  articleExportImageWidthCss,
  articleExportImageWidthFromSetting,
  articleExportViewportWidthCss,
  ArticleExportKind,
  ArticleExportSource,
  buildArticleExportFileName,
  buildCollectionExportZipFileName,
  decodeArticleExportImageWidthValue,
  formatArticleExportDate,
  formatArticleExportFileTimestamp,
  sanitizeArticleExportFileNamePart
} from 'data';

function sampleSource(
  kind: ArticleExportKind = ArticleExportKind.ANSWER,
  title: string = '为什么 HarmonyOS 值得关注？',
  authorName: string = '知乎用户'
): ArticleExportSource {
  return {
    kind: kind,
    id: '987654321',
    title: title,
    authorName: authorName,
    authorBio: '',
    authorAvatarSrc: '',
    voteUpCount: 120,
    commentCount: 15,
    contentHtml: '<p>正文</p>',
    createdAt: 1700000000,
    updatedAt: 1700003600
  };
}

export default function articleExportFileNamesTest(): void {
  describe('ArticleExportFileNames', () => {
    it('sanitizesIllegalCharactersAndCollapsesUnderscores', 0, () => {
      expect(sanitizeArticleExportFileNamePart('  foo / bar : * ? " < > |   baz  '))
        .assertEqual('foo_bar_baz');
      expect(sanitizeArticleExportFileNamePart('___hello___')).assertEqual('hello');
    });

    it('buildsAnswerAndArticleExportFileNamesMatchingUpstreamPattern', 0, () => {
      const ts = new Date(2026, 3, 5, 8, 9, 7).getTime();
      const answerName = buildArticleExportFileName(
        sampleSource(ArticleExportKind.ANSWER, '如何评价 / ArkTS?', 'Alice  Bob'),
        '.pdf',
        ts
      );
      expect(answerName).assertEqual('zhihu++_如何评价_ArkTS_Alice_Bob的回答_answer_987654321_20260405_080907.pdf');

      const articleName = buildArticleExportFileName(
        sampleSource(ArticleExportKind.ARTICLE, '专栏文章', '作者甲'),
        'html',
        ts
      );
      expect(articleName).assertEqual('zhihu++_专栏文章_作者甲的文章_article_987654321_20260405_080907.html');
    });

    it('fallsBackForBlankTitleAndAnonymousAuthor', 0, () => {
      const ts = new Date(2026, 0, 2, 3, 4, 5).getTime();
      const name = buildArticleExportFileName(
        sampleSource(ArticleExportKind.ANSWER, '   /?*  ', '   '),
        'jpg',
        ts
      );
      expect(name).assertEqual('zhihu++_无标题_匿名作者的回答_answer_987654321_20260102_030405.jpg');
    });

    it('buildsCollectionExportZipFileNameWithFallback', 0, () => {
      const ts = new Date(2026, 5, 10, 14, 30, 0).getTime();
      expect(buildCollectionExportZipFileName('精选 / 收藏', ts))
        .assertEqual('zhihu++_精选_收藏_20260610_143000.zip');
      expect(buildCollectionExportZipFileName('   ', ts))
        .assertEqual('zhihu++_收藏夹_20260610_143000.zip');
    });

    it('formatsExportDatesAndTimestampsConsistently', 0, () => {
      const ts = new Date(2026, 11, 9, 6, 7, 8).getTime();
      expect(formatArticleExportDate(ts)).assertEqual('2026-12-09 06:07');
      expect(formatArticleExportFileTimestamp(ts)).assertEqual('20261209_060708');
    });

    it('decodesImageWidthPreferenceAndComputesViewportCss', 0, () => {
      expect(articleExportImageWidthFromSetting('Narrow')).assertEqual(ArticleExportImageWidth.NARROW);
      expect(articleExportImageWidthFromSetting('Wide')).assertEqual(ArticleExportImageWidth.WIDE);
      expect(articleExportImageWidthFromSetting('Standard')).assertEqual(ArticleExportImageWidth.STANDARD);
      expect(articleExportImageWidthFromSetting('unknown')).assertEqual(ArticleExportImageWidth.STANDARD);
      expect(decodeArticleExportImageWidthValue(42)).assertEqual(ArticleExportImageWidth.STANDARD);
      expect(decodeArticleExportImageWidthValue('Wide')).assertEqual(ArticleExportImageWidth.WIDE);

      expect(articleExportImageWidthCss(ArticleExportImageWidth.NARROW)).assertEqual(480);
      expect(articleExportViewportWidthCss(ArticleExportImageWidth.NARROW)).assertEqual(512);
      expect(articleExportImageWidthCss(ArticleExportImageWidth.STANDARD)).assertEqual(720);
      expect(articleExportViewportWidthCss(ArticleExportImageWidth.STANDARD)).assertEqual(752);
      expect(articleExportImageWidthCss(ArticleExportImageWidth.WIDE)).assertEqual(960);
      expect(articleExportViewportWidthCss(ArticleExportImageWidth.WIDE)).assertEqual(992);
    });
  });
}
