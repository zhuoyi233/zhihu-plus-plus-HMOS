import { describe, expect, it } from '@ohos/hypium';
import {
  CONTENT_BLOCK_SPACING_MAX,
  CONTENT_BLOCK_SPACING_MIN,
  CONTENT_LINE_HEIGHT_MAX,
  CONTENT_LINE_HEIGHT_MIN,
  CONTENT_TYPOGRAPHY_STEP,
  contentFontSizeLevels,
  decodeContentBlockSpacing,
  decodeContentFontSize,
  decodeContentLineHeight,
  decodeReaderTypographyPreset,
  defaultReaderTypography,
  normalizeReaderTypography,
  ReaderTypographyPreset
} from 'data';
import {
  readerBlockSpacing,
  readerBodyFontSize,
  readerBodyLineHeight,
  readerHeadingFontSize
} from '../main/ets/pages/ReaderTypography';
import { parseZhihuHtml, ReaderBlock, ReaderBlockKind } from 'reader';
import { readerBlockLeadingSpace, readerCachedRows, readerFormulaUrls, ReaderFormulaWindow } from '../main/ets/pages/ReaderBlockLayout';

export default function readerTypographyTest(): void {
  describe('readerTypographyTest', () => {
    it('preparesUpcomingBlockAndInlineFormulasBeforeScrolling', 0, () => {
      const formula = '<img eeimg="1" src="https://www.zhihu.com/equation?tex=x" alt="x">';
      const blocks = parseZhihuHtml('<p>' + formula + '</p><p>令' + formula + '</p>');
      // 第一行是头部，连续阅读还有非正文行。两种公式都应在进入屏幕前挂载。
      expect(readerCachedRows(true, -1, 3, 21, (i: number): ReaderBlock | undefined =>
        i === 20 ? blocks[0] : undefined)).assertEqual(32);
      expect(readerCachedRows(true, 30, 33, 50, (i: number): ReaderBlock | undefined =>
        i === 45 ? blocks[1] : undefined)).assertEqual(32);
      expect(readerCachedRows(true, 40, 44, 50, (i: number): ReaderBlock | undefined =>
        i === 8 ? blocks[1] : undefined)).assertEqual(32);
      expect(readerCachedRows(true, 41, 44, 50, (i: number): ReaderBlock | undefined =>
        i === 8 ? blocks[1] : undefined)).assertEqual(6);
    });

    it('boundsFormulaLookaheadAndHonorsPreloadPreference', 0, () => {
      const blocks = parseZhihuHtml('<p><img eeimg="2" src="https://www.zhihu.com/equation?tex=x" alt="x"></p>');
      let visited = 0;
      const lookup = (i: number): ReaderBlock | undefined => {
        visited++;
        return i === 33 ? blocks[0] : undefined;
      };
      expect(readerCachedRows(false, 32, 33, 34, lookup)).assertEqual(6);
      expect(visited).assertEqual(0);
      expect(readerCachedRows(true, -1, 0, 1000, lookup)).assertEqual(6);
      expect(visited).assertEqual(33);
      expect(readerCachedRows(true, 1, 1, 34, lookup)).assertEqual(32);
      expect(readerCachedRows(true, 34, 36, 34, lookup)).assertEqual(6);
    });

    it('prefetchesUniqueNearbyEquationsInBothDirections', 0, () => {
      const base = 'https://www.zhihu.com/equation?tex=';
      const blocks = parseZhihuHtml('<p><img eeimg="1" src="' + base + 'a" alt="a"></p>' +
        '<p>令<img eeimg="2" src="' + base + 'b" alt="b"></p>' +
        '<p><img eeimg="1" src="' + base + 'c" alt="c"></p>');
      const urls = readerFormulaUrls(100, 103, 220, (i: number): ReaderBlock | undefined => {
        if (i === 104 || i === 98) { return blocks[0]; }
        if (i === 99) { return blocks[1]; }
        if (i === 199) { return blocks[2]; }
        expect(i >= 4 && i <= 199 && (i < 100 || i > 103)).assertTrue();
        return undefined;
      });
      expect(urls.join(',')).assertEqual([base + 'a', base + 'b', base + 'c'].join(','));
    });

    it('usesLatestFormulaWindowAndLimitsConcurrentDownloads', 0, async () => {
      const urls: string[] = [];
      const finish: Array<() => void> = [];
      const window = new ReaderFormulaWindow((url: string): Promise<void> => {
        urls.push(url);
        return new Promise<void>((resolve: () => void): void => { finish.push(resolve); });
      });
      const lookup = (index: number): ReaderBlock => {
        return { id: String(index), kind: ReaderBlockKind.FORMULA, text: 'x',
          sourceUrl: 'url' + index, inlineRuns: [] };
      };
      window.update(true, 10, 14, 150, lookup);
      window.update(true, 90, 94, 150, lookup);
      await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 150); });
      expect(urls.join(',')).assertEqual('url95,url89,url96,url88');
      window.reset();
      finish.forEach((resolve: () => void): void => { resolve(); });
      await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 0); });
      expect(urls.length).assertEqual(4);
    });

    it('dropsQueuedFormulaDownloadsOnDisableOrLeaving', 0, async () => {
      const blocks = parseZhihuHtml('<p><img eeimg="2" src="https://www.zhihu.com/equation?tex=x" alt="x"></p>');
      let requests = 0;
      const window = new ReaderFormulaWindow(async (_url: string): Promise<void> => { requests++; });
      const lookup = (_index: number): ReaderBlock => blocks[0];
      window.update(true, 1, 2, 10, lookup);
      window.update(false, 1, 2, 10, lookup);
      const other = new ReaderFormulaWindow(async (_url: string): Promise<void> => { requests++; });
      other.update(true, 1, 2, 10, lookup);
      other.reset();
      await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 150); });
      expect(requests).assertEqual(0);
    });

    it('exposesUpstreamFontSizeLevels', 0, () => {
      const levels = contentFontSizeLevels();
      // 50..120 step 5（15 档）+ 130..200 step 10（8 档）= 23 档，无 125。
      expect(levels.length).assertEqual(23);
      expect(levels[0]).assertEqual(50);
      expect(levels[14]).assertEqual(120);
      expect(levels[15]).assertEqual(130);
      expect(levels[22]).assertEqual(200);
      expect(levels.indexOf(125)).assertEqual(-1);
      expect(levels.indexOf(100)).assertEqual(10);
    });

    it('fallsBackToDefaultsForMissingOrDamagedValues', 0, () => {
      expect(decodeContentFontSize('100')).assertEqual(100);
      expect(decodeContentFontSize(true)).assertEqual(100);
      expect(decodeContentLineHeight('160')).assertEqual(160);
      expect(decodeContentLineHeight(true)).assertEqual(160);
      expect(decodeContentBlockSpacing('100')).assertEqual(100);
      expect(decodeContentBlockSpacing(true)).assertEqual(100);
    });

    it('snapsFontSizeOntoNearestLevel', 0, () => {
      expect(decodeContentFontSize(100)).assertEqual(100);
      expect(decodeContentFontSize(52)).assertEqual(50);
      expect(decodeContentFontSize(53)).assertEqual(55);
      expect(decodeContentFontSize(121)).assertEqual(120);
      expect(decodeContentFontSize(199)).assertEqual(200);
      // 等距时取较小档（对齐上游 minBy 的首个最小项）。
      expect(decodeContentFontSize(125)).assertEqual(120);
      expect(decodeContentFontSize(135)).assertEqual(130);
    });

    it('clampsFontSizeIntoLevelRange', 0, () => {
      expect(decodeContentFontSize(0)).assertEqual(50);
      expect(decodeContentFontSize(-40)).assertEqual(50);
      expect(decodeContentFontSize(500)).assertEqual(200);
    });

    it('snapsAndClampsLineHeightToTenPercentSteps', 0, () => {
      expect(CONTENT_LINE_HEIGHT_MIN).assertEqual(100);
      expect(CONTENT_LINE_HEIGHT_MAX).assertEqual(300);
      expect(CONTENT_TYPOGRAPHY_STEP).assertEqual(10);
      expect(decodeContentLineHeight(100)).assertEqual(100);
      expect(decodeContentLineHeight(160)).assertEqual(160);
      expect(decodeContentLineHeight(104)).assertEqual(100);
      expect(decodeContentLineHeight(155)).assertEqual(160);
      expect(decodeContentLineHeight(295)).assertEqual(300);
      expect(decodeContentLineHeight(50)).assertEqual(100);
      expect(decodeContentLineHeight(999)).assertEqual(300);
    });

    it('snapsAndClampsBlockSpacingToTenPercentSteps', 0, () => {
      expect(CONTENT_BLOCK_SPACING_MIN).assertEqual(0);
      expect(CONTENT_BLOCK_SPACING_MAX).assertEqual(300);
      expect(decodeContentBlockSpacing(0)).assertEqual(0);
      expect(decodeContentBlockSpacing(4)).assertEqual(0);
      expect(decodeContentBlockSpacing(6)).assertEqual(10);
      expect(decodeContentBlockSpacing(100)).assertEqual(100);
      expect(decodeContentBlockSpacing(305)).assertEqual(300);
      expect(decodeContentBlockSpacing(-20)).assertEqual(0);
    });

    it('normalizesAllThreeTypographyValuesTogether', 0, () => {
      const normalized = normalizeReaderTypography({
        fontSize: 128,
        lineHeight: 154,
        blockSpacing: 303
      });
      expect(normalized.fontSize).assertEqual(130);
      expect(normalized.lineHeight).assertEqual(150);
      expect(normalized.blockSpacing).assertEqual(300);
    });

    it('mapsDefaultTypographyOntoUnchangedBaseline', 0, () => {
      // 默认 100/160/100 必须与改造前的 16fp / 30 行高 / 12vp 段距逐像素一致。
      expect(readerBodyFontSize(100)).assertEqual(16);
      expect(readerBodyLineHeight(100, 160)).assertEqual(30);
      expect(readerBlockSpacing(100)).assertEqual(12);
      expect(readerHeadingFontSize(100)).assertEqual(20);
    });

    it('defaultsToComfortableAndPreservesExplicitClassic', 0, () => {
      const legacy = normalizeReaderTypography({ fontSize: 140, lineHeight: 190, blockSpacing: 70 });
      expect(legacy.preset).assertEqual(ReaderTypographyPreset.COMFORTABLE);
      expect(defaultReaderTypography().preset).assertEqual(ReaderTypographyPreset.COMFORTABLE);
      expect(decodeReaderTypographyPreset('classic')).assertEqual(ReaderTypographyPreset.CLASSIC);
      expect(normalizeReaderTypography({ fontSize: 140, lineHeight: 190, blockSpacing: 70,
        preset: ReaderTypographyPreset.CLASSIC }).preset).assertEqual(ReaderTypographyPreset.CLASSIC);
      expect(legacy.fontSize).assertEqual(140);
      expect(legacy.lineHeight).assertEqual(190);
      expect(legacy.blockSpacing).assertEqual(70);
      expect(decodeReaderTypographyPreset('future')).assertEqual(ReaderTypographyPreset.COMFORTABLE);
      expect(decodeReaderTypographyPreset(true)).assertEqual(ReaderTypographyPreset.COMFORTABLE);
      expect(decodeReaderTypographyPreset('comfortable')).assertEqual(ReaderTypographyPreset.COMFORTABLE);
      const comfortable = normalizeReaderTypography({ fontSize: 140, lineHeight: 190, blockSpacing: 70,
        preset: ReaderTypographyPreset.COMFORTABLE });
      expect(comfortable.preset).assertEqual(ReaderTypographyPreset.COMFORTABLE);
      expect(comfortable.fontSize).assertEqual(140);
      expect(comfortable.lineHeight).assertEqual(190);
      expect(comfortable.blockSpacing).assertEqual(70);
    });

    it('mapsComfortablePresetWithoutRoundingSliderValues', 0, () => {
      expect(readerBodyFontSize(100, 'comfortable')).assertEqual(17);
      expect(readerBodyLineHeight(100, 160, 'comfortable')).assertEqual(29);
      expect(readerBlockSpacing(100, 'comfortable')).assertEqual(14);
      expect(readerBodyFontSize(200, 'comfortable')).assertEqual(34);
      expect(readerBodyLineHeight(200, 160, 'comfortable')).assertEqual(58);
      expect(readerBlockSpacing(0, 'comfortable')).assertEqual(0);
      expect(readerBlockSpacing(300, 'comfortable')).assertEqual(42);
      expect(readerBodyFontSize(100, 'future')).assertEqual(16);
    });

    it('addsHeadingSpaceOnceAndKeepsFirstHeadingFlush', 0, () => {
      const paragraph: ReaderBlock = { id: 'p', kind: ReaderBlockKind.PARAGRAPH, text: '正文',
        sourceUrl: '', inlineRuns: [] };
      const heading: ReaderBlock = { id: 'h', kind: ReaderBlockKind.HEADING, text: '标题',
        sourceUrl: '', inlineRuns: [] };
      expect(readerBlockLeadingSpace(heading, undefined, 12)).assertEqual(0);
      expect(12 + readerBlockLeadingSpace(heading, paragraph, 12)).assertEqual(24);
      expect(12 + readerBlockLeadingSpace(paragraph, heading, 12)).assertEqual(12);
      expect(readerBlockLeadingSpace(heading, heading, 12)).assertEqual(0);
      expect(readerBlockLeadingSpace(heading, paragraph, 0)).assertEqual(0);
      expect(36 + readerBlockLeadingSpace(heading, paragraph, 36)).assertEqual(72);
      heading.text = '推荐阅读';
      expect(12 + readerBlockLeadingSpace(heading, paragraph, 12)).assertEqual(42);
    });

    it('separatesImagesAndQuotesWithoutChangingNestedQuoteDepth', 0, () => {
      const image: ReaderBlock = { id: 'i', kind: ReaderBlockKind.IMAGE, text: '图注',
        sourceUrl: 'https://picx.zhimg.com/test.jpg', inlineRuns: [] };
      const paragraph: ReaderBlock = { id: 'p', kind: ReaderBlockKind.PARAGRAPH, text: '正文',
        sourceUrl: '', inlineRuns: [] };
      const quote: ReaderBlock = { id: 'q', kind: ReaderBlockKind.PARAGRAPH, text: '引用',
        sourceUrl: '', inlineRuns: [], quoteDepth: 2 };
      expect(12 + readerBlockLeadingSpace(paragraph, image, 12)).assertEqual(18);
      expect(12 + readerBlockLeadingSpace(quote, paragraph, 12)).assertEqual(18);
      expect(readerBlockLeadingSpace(quote, quote, 12)).assertEqual(0);
      expect(readerBlockLeadingSpace(paragraph, image, 0)).assertEqual(0);
      expect(quote.quoteDepth).assertEqual(2);
    });

    it('scalesTypographyByPercent', 0, () => {
      expect(readerBodyFontSize(50)).assertEqual(8);
      expect(readerBodyFontSize(200)).assertEqual(32);
      expect(readerHeadingFontSize(200)).assertEqual(40);
      expect(readerBlockSpacing(0)).assertEqual(0);
      expect(readerBlockSpacing(300)).assertEqual(36);
      // 行高按 160% 归一：100% 档 = 18.75，200% 档 = 60，字号同步放大。
      expect(readerBodyLineHeight(100, 100)).assertEqual(18.75);
      expect(readerBodyLineHeight(100, 300)).assertEqual(56.25);
      expect(readerBodyLineHeight(200, 160)).assertEqual(60);
    });
  });
}
