import { describe, expect, it } from '@ohos/hypium';
import {
  buildReadingQueue,
  readingContinuation,
  ReadingContentKind,
  readingItemKey,
  readingQueueItem,
  ReadingQueueItem,
  ReadingQueueSourceRegistry
} from '../main/ets/pages/ReadingQueue';
import { ReadingStartWatch } from '../main/ets/pages/ReadingStartWatch';

function answer(id: string, questionId: string = 'q1'): ReadingQueueItem {
  return { kind: ReadingContentKind.ANSWER, id: id, title: `回答${id}`, author: '', questionId: questionId };
}

function article(id: string): ReadingQueueItem {
  return { kind: ReadingContentKind.ARTICLE, id: id, title: `文章${id}`, author: '', questionId: '' };
}

function ids(items: Array<ReadingQueueItem>): string {
  return items.map((item: ReadingQueueItem): string => readingItemKey(item)).join(',');
}

function noneOpened(_keys: Array<string>): Promise<Array<string>> {
  return Promise.resolve([]);
}

export default function readingQueueTest(): void {
  describe('readingQueueTest', () => {
    it('buildsQueueItemsFromListFields', 0, () => {
      const item = readingQueueItem('answer', ' 12 ', '<em>高亮</em> 标题', '作者', '99');
      expect(item?.kind).assertEqual(ReadingContentKind.ANSWER);
      expect(item?.id).assertEqual('12');
      expect(item?.title).assertEqual('高亮 标题');
      expect(item?.questionId).assertEqual('99');
      expect(readingQueueItem('video', '1', 't')).assertUndefined();
      expect(readingQueueItem('article', '', 't')).assertUndefined();
      expect(readingQueueItem('article', '3', 't', '', '99')?.questionId).assertEqual('');
    });

    it('recordsSourcesAndLooksThemUpByOpenedContent', 0, () => {
      const registry = new ReadingQueueSourceRegistry();
      registry.recordOpen('search:x', [article('1'), answer('2'), article('3')], answer('2'));
      const match = registry.sourceFor(answer('2'));
      expect(match?.sourceId).assertEqual('search:x');
      expect(ids(match?.items ?? [])).assertEqual('answer:2,article:3');
      expect(registry.sourceFor(article('1'))).assertUndefined();
      registry.recordOpen('search:y', [article('9')], answer('2'));
      expect(registry.sourceFor(answer('2'))?.sourceId).assertEqual('search:x');
    });

    it('keepsTheSourceLoaderForContinuation', 0, async () => {
      const registry = new ReadingQueueSourceRegistry();
      registry.recordOpen('home:feed', [answer('1'), article('2')], answer('1'),
        (): Promise<Array<ReadingQueueItem>> => Promise.resolve([answer('1'), article('2'), answer('3')]));
      const match = registry.sourceFor(answer('1'));
      expect(match?.loader !== undefined).assertTrue();
      const loaded = await (match?.loader ?? ((): Promise<Array<ReadingQueueItem>> => Promise.resolve([])))();
      expect(ids(loaded)).assertEqual('answer:1,article:2,answer:3');
      registry.recordOpen('home:feed', [answer('4')], answer('4'));
      expect(registry.sourceFor(answer('4'))?.loader).assertUndefined();
      registry.clear();
      expect(registry.sourceFor(answer('4'))).assertUndefined();
    });

    it('continuesAfterTheQueueTailInSourceOrder', 0, () => {
      const queue = [answer('1'), article('2')];
      const source = [answer('0'), answer('1'), article('2'), answer('3'), answer('1'), article('4'), article('4')];
      expect(ids(readingContinuation(queue, source))).assertEqual('answer:3,article:4');
      // 队尾已不在来源中（列表被刷新替换）时无从接续。
      expect(readingContinuation(queue, [answer('9')]).length).assertEqual(0);
      expect(readingContinuation([], source).length).assertEqual(0);
    });

    it('evictsTheOldestSourceBeyondTheLimit', 0, () => {
      const registry = new ReadingQueueSourceRegistry();
      for (let index = 0; index < 33; index++) {
        registry.recordOpen(`list:${index}`, [article(`${index}`)], article(`${index}`));
      }
      expect(registry.sourceFor(article('0'))).assertUndefined();
      expect(registry.sourceFor(article('32'))?.sourceId).assertEqual('list:32');
    });

    it('continuesFromTheSourceAndSkipsOpenedAnswers', 0, async () => {
      const queue = await buildReadingQueue({
        current: answer('1'),
        sourceId: 'collection:1',
        sourceItems: [article('0'), answer('1'), answer('2'), article('3'), answer('4')],
        limit: 3,
        openedKeys: (keys: Array<string>): Promise<Array<string>> =>
          Promise.resolve(keys.filter((key: string): boolean => key === 'answer:2'))
      });
      expect(ids(queue)).assertEqual('answer:1,article:3,answer:4');
    });

    it('neverSkipsTheCurrentItem', 0, async () => {
      const queue = await buildReadingQueue({
        current: answer('1'),
        sourceId: 'collection:1',
        sourceItems: [answer('1'), answer('2')],
        limit: 5,
        openedKeys: (keys: Array<string>): Promise<Array<string>> => Promise.resolve(keys.concat(['answer:1']))
      });
      expect(ids(queue)).assertEqual('answer:1');
    });

    it('continuesTheHomeFeedInsteadOfQuestionOrder', 0, async () => {
      let questionOrderRequested = false;
      const queue = await buildReadingQueue({
        current: answer('5'),
        sourceId: 'home:feed',
        sourceItems: [answer('4'), answer('5'), article('6'), answer('7', 'q2')],
        limit: 3,
        questionAnswers: (): Promise<Array<ReadingQueueItem>> => {
          questionOrderRequested = true;
          return Promise.resolve([answer('8'), answer('9')]);
        }
      });
      expect(ids(queue)).assertEqual('answer:5,article:6,answer:7');
      expect(questionOrderRequested).assertFalse();
    });

    it('keepsTheHomeTailAsTheAnchorForTheNextPage', 0, async () => {
      let calls = 0;
      const queue = await buildReadingQueue({
        current: answer('1'), sourceId: 'home:feed', sourceItems: [answer('1')], limit: 5,
        questionAnswers: (): Promise<Array<ReadingQueueItem>> => {
          calls++;
          return Promise.resolve([answer('2'), answer('3')]);
        }
      });
      expect(calls).assertEqual(0);
      expect(ids(queue)).assertEqual('answer:1');
      expect(ids(readingContinuation(queue, [answer('1'), article('4')]))).assertEqual('article:4');
    });

    it('doesNotJumpToQuestionOrderWhenAllRemainingAnswersAreOpened', 0, async () => {
      const queue = await buildReadingQueue({
        current: answer('1'), sourceId: 'home:feed', sourceItems: [answer('1'), answer('2')], limit: 5,
        questionAnswers: (): Promise<Array<ReadingQueueItem>> => Promise.resolve([answer('3')]),
        openedKeys: (): Promise<Array<string>> => Promise.resolve(['answer:2'])
      });
      expect(ids(queue)).assertEqual('answer:1');
      expect(ids(readingContinuation(queue, [answer('1'), answer('2'), article('5')]))).assertEqual('answer:2,article:5');
    });

    it('keepsThePageOrderEvenWhenTheDefaultOrderStartsWithTheSameAnswers', 0, async () => {
      const ordered = await buildReadingQueue({
        current: answer('1'),
        sourceId: 'question:q1',
        sourceItems: [answer('1'), answer('2')],
        limit: 4,
        questionAnswers: (): Promise<Array<ReadingQueueItem>> => Promise.resolve([answer('2'), answer('3')]),
        openedKeys: noneOpened
      });
      expect(ids(ordered)).assertEqual('answer:1,answer:2');
      const kept = await buildReadingQueue({
        current: answer('1'),
        sourceId: 'search:x',
        sourceItems: [answer('1'), article('2')],
        limit: 4,
        questionAnswers: (): Promise<Array<ReadingQueueItem>> => Promise.resolve([answer('7'), answer('8')]),
        openedKeys: noneOpened
      });
      expect(ids(kept)).assertEqual('answer:1,article:2');
    });

    it('readsTheContinuousStreamFromTheChosenAnswerInPageOrder', 0, async () => {
      const queue = await buildReadingQueue({
        current: answer('3'), sourceId: 'continuous:q1', limit: 3,
        sourceItems: [answer('2'), answer('3'), answer('4'), answer('1'), answer('7'), answer('9')],
        openedKeys: (): Promise<Array<string>> => Promise.resolve(['answer:3', 'answer:4'])
      });
      expect(ids(queue)).assertEqual('answer:3,answer:1,answer:7');
    });

    it('timesOutWhenThePlayerNeverConfirmsTheRequestedItem', 0, async () => {
      const watch = new ReadingStartWatch();
      let timeouts = 0;
      watch.begin('answer:1', (): void => { timeouts++; }, 5);
      watch.confirm('answer:2');
      await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 25); });
      expect(timeouts).assertEqual(1);
    });

    it('cancelsStartupTimeoutOnPlaybackStopAndReplacement', 0, async () => {
      const watch = new ReadingStartWatch();
      let timeouts = 0;
      const fail = (): void => { timeouts++; };
      watch.begin('answer:1', fail, 5);
      watch.begin('answer:2', fail, 5);
      watch.confirm('answer:2');
      watch.begin('answer:3', fail, 5);
      watch.cancel();
      await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 25); });
      expect(timeouts).assertEqual(0);
    });

    it('appendsQuestionAnswersWhenCurrentHasNoSource', 0, async () => {
      const queue = await buildReadingQueue({
        current: answer('1'),
        sourceId: '',
        sourceItems: [],
        limit: 2,
        questionAnswers: (): Promise<Array<ReadingQueueItem>> => Promise.resolve([answer('2'), answer('3')]),
        openedKeys: noneOpened
      });
      expect(ids(queue)).assertEqual('answer:1,answer:2');
    });

    it('survivesProviderFailures', 0, async () => {
      const queue = await buildReadingQueue({
        current: answer('1'),
        sourceId: '',
        sourceItems: [],
        limit: 5,
        questionAnswers: (): Promise<Array<ReadingQueueItem>> => Promise.reject(new Error('network')),
        openedKeys: (): Promise<Array<string>> => Promise.reject(new Error('db'))
      });
      expect(ids(queue)).assertEqual('answer:1');
    });

    it('doesNotLoadQuestionAnswersForArticlesOrSingleItemQueues', 0, async () => {
      let calls = 0;
      const provider = (): Promise<Array<ReadingQueueItem>> => {
        calls++;
        return Promise.resolve([answer('2')]);
      };
      await buildReadingQueue({ current: article('1'), sourceId: '', sourceItems: [], limit: 5,
        questionAnswers: provider });
      await buildReadingQueue({ current: answer('1'), sourceId: '', sourceItems: [], limit: 1,
        questionAnswers: provider });
      expect(calls).assertEqual(0);
    });
  });
}
