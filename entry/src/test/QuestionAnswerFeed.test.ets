import { describe, expect, it } from '@ohos/hypium';
import {
  buildQuestionAnswerFeedRequestUrl, ChannelContentItem, ChannelFeedItemKind, decodeQuestionAnswerFeedPage,
  FeedTargetKind, QuestionAnswerFeedPage, QuestionAnswerFeedRepository, QuestionAnswerSortOrder
} from 'data';
import { QuestionAnswersController, QuestionAnswersPhase, QuestionAnswersViewState } from '../main/ets/pages/QuestionAnswersState';
import { QuestionAnswerNavigator } from '../main/ets/pages/QuestionAnswerNavigator';
import { accumulateAnswerBoundaryDrag, accumulateAnswerSwitchDrag } from '../main/ets/pages/AnswerSwitchGesture';

class FakeQuestionAnswerRepository implements QuestionAnswerFeedRepository {
  readonly pages: QuestionAnswerFeedPage[];
  calls: number = 0;
  constructor(pages: QuestionAnswerFeedPage[]) { this.pages = pages; }
  loadPage(_questionId: string, _order: QuestionAnswerSortOrder, _cursor?: string,
    _reset?: boolean): Promise<QuestionAnswerFeedPage> {
    const page = this.pages[Math.min(this.calls, this.pages.length - 1)];
    this.calls += 1;
    return Promise.resolve(page);
  }
  cancel(): void {}
}

class ControlledQuestionAnswerRepository implements QuestionAnswerFeedRepository {
  finish?: (page: QuestionAnswerFeedPage) => void;
  fail?: (error: Error) => void;
  loadPage(_questionId: string, _order: QuestionAnswerSortOrder, _cursor?: string,
    _reset?: boolean): Promise<QuestionAnswerFeedPage> {
    return new Promise<QuestionAnswerFeedPage>((resolve: (page: QuestionAnswerFeedPage) => void,
      reject: (error: Error) => void): void => {
      this.finish = resolve;
      this.fail = reject;
    });
  }
  cancel(): void {}
}

function content(id: string): ChannelContentItem {
  return {
    kind: ChannelFeedItemKind.CONTENT,
    feedItem: {
      id: id, verb: '', createdAt: 1, updatedAt: 2,
      target: { kind: FeedTargetKind.ANSWER, id: id, title: '', excerpt: '摘要', url: '', voteupCount: 3,
        commentCount: 4, topicIds: [], author: { id: 'u', name: '作者', headline: '', followerCount: 0,
          isFollowing: false, isOrganization: false } }
    },
    topicIds: []
  };
}

export default function questionAnswerFeedTest(): void {
  describe('questionAnswerFeedTest', () => {
    it('buildsCanonicalSortUrlsAndRejectsCursorInjection', 0, () => {
      expect(buildQuestionAnswerFeedRequestUrl('123', QuestionAnswerSortOrder.UPDATED)).assertEqual(
        'https://www.zhihu.com/api/v4/questions/123/feeds?limit=20&order=updated');
      let rejected = false;
      try { buildQuestionAnswerFeedRequestUrl('123', QuestionAnswerSortOrder.DEFAULT, 'https://evil.test/'); }
      catch (_error) { rejected = true; }
      expect(rejected).assertTrue();
    });

    it('decodesQuestionFeedCardAndPaging', 0, () => {
      const page = decodeQuestionAnswerFeedPage('{"data":[{"type":"question_feed_card","target":{' +
        '"type":"answer","id":456,"excerpt":"正文","voteup_count":7,"comment_count":2,' +
        '"author":{"id":"u1","name":"用户","avatar_url":"https://picx.zhimg.com/a.jpg"}}}],' +
        '"paging":{"is_end":false,"next":"https://www.zhihu.com/api/v4/questions/123/feeds?limit=20&offset=20"}}');
      expect(page.items.length).assertEqual(1);
      expect((page.items[0] as ChannelContentItem).feedItem.target.id).assertEqual('456');
      expect(page.cursor.isEnd).assertFalse();
    });

    it('controllerSkipsEmptyFilteredPages', 0, async () => {
      const repository = new FakeQuestionAnswerRepository([
        { items: [], cursor: { isEnd: false, isStart: true, next: 'next', page: 1, total: 2 } },
        { items: [content('2')], cursor: { isEnd: true, isStart: false, page: 2, total: 2 } }
      ]);
      let state: QuestionAnswersViewState | undefined;
      const controller = new QuestionAnswersController(repository, '123', (next): void => { state = next; });
      controller.activate();
      await new Promise<void>((resolve): void => { setTimeout(resolve, 0); });
      expect(repository.calls).assertEqual(2);
      expect(state?.phase).assertEqual(QuestionAnswersPhase.READY);
      expect(state?.items.length).assertEqual(1);
    });

    it('controllerEmitsInitialLoadingStateBeforeFirstPage', 0, async () => {
      // 连续页种子同步契约：activate() 会在首拉完成前同步发射 items 为空的 INITIAL_LOADING 态
      // （canLoadMore=false）。消费方必须按 phase 门控，不能把该空态当作「首拉完成且无更多」，
      // 否则种子会错误走置顶分支（P5 模拟器验收实测回归）。
      const repository = new FakeQuestionAnswerRepository([
        { items: [content('1')], cursor: { isEnd: true, isStart: true, page: 1, total: 1 } }
      ]);
      const states: Array<QuestionAnswersViewState> = [];
      const controller = new QuestionAnswersController(repository, '123', (next): void => { states.push(next); });
      controller.activate();
      await new Promise<void>((resolve): void => { setTimeout(resolve, 0); });
      expect(states.length >= 2).assertTrue();
      expect(states[0].phase).assertEqual(QuestionAnswersPhase.INITIAL_LOADING);
      expect(states[0].items.length).assertEqual(0);
      expect(states[0].canLoadMore).assertFalse();
      expect(states[states.length - 1].phase).assertEqual(QuestionAnswersPhase.READY);
      expect(states[states.length - 1].items.length).assertEqual(1);
    });

    it('prepareAndPeekKeepIdentityAndDoNotPageUntilNeeded', 0, async () => {
      const seed: QuestionAnswersViewState = {
        phase: QuestionAnswersPhase.READY, items: [content('1'), content('2')], loadingMore: false,
        canLoadMore: true, sortOrder: QuestionAnswerSortOrder.DEFAULT, errorMessage: '', requiresLogin: false,
        nextCursor: 'next'
      };
      const repository = new FakeQuestionAnswerRepository([
        { items: [content('3')], cursor: { isEnd: true, isStart: false, page: 2, total: 3 } }
      ]);
      const navigator = new QuestionAnswerNavigator('123', '1', seed, repository);
      expect(navigator.peekId(-1)).assertUndefined();
      expect(navigator.peekId(1)).assertEqual('2');
      expect(await navigator.prepareMove(1)).assertEqual('2');
      expect(repository.calls).assertEqual(0);
      expect(navigator.currentId()).assertEqual('1');
      expect(navigator.commitMove('3')).assertFalse();
      expect(navigator.commitMove('2')).assertTrue();
      expect(navigator.commitMove('2')).assertFalse();
      expect(navigator.peekId(1)).assertUndefined();
      expect(repository.calls).assertEqual(0);
      expect(await navigator.prepareMove(1)).assertEqual('3');
      expect(repository.calls).assertEqual(1);
      expect(navigator.currentId()).assertEqual('2');
      navigator.pause(); navigator.resume();
      expect(navigator.commitMove('3')).assertFalse();
      expect(navigator.currentId()).assertEqual('2');
      navigator.dispose();
    });

    it('virtualEntryPreparationCanBeCancelledInEitherDirection', 0, async () => {
      const seed: QuestionAnswersViewState = {
        phase: QuestionAnswersPhase.READY, items: [content('7'), content('8')], loadingMore: false,
        canLoadMore: false, sortOrder: QuestionAnswerSortOrder.UPDATED, errorMessage: '', requiresLogin: false
      };
      const repository = new FakeQuestionAnswerRepository([]);
      const navigator = new QuestionAnswerNavigator('123', '99', seed, repository);
      expect(await navigator.prepareMove(1)).assertEqual('7');
      navigator.cancelPreparedMove();
      expect(navigator.commitMove('7')).assertFalse();
      expect(navigator.currentId()).assertEqual('99');
      expect(await navigator.prepareMove(1)).assertEqual('7');
      expect(navigator.commitMove('7')).assertTrue();
      expect(navigator.peekId(-1)).assertEqual('99');
      expect(await navigator.prepareMove(-1)).assertEqual('99');
      expect(navigator.currentId()).assertEqual('7');
      navigator.cancelPreparedMove();
      expect(navigator.commitMove('99')).assertFalse();
      expect(await navigator.prepareMove(-1)).assertEqual('99');
      expect(navigator.commitMove('99')).assertTrue();
      expect(navigator.hasPrevious()).assertFalse();
      expect(navigator.peekId(1)).assertEqual('7');
      expect(repository.calls).assertEqual(0);
      navigator.dispose();
    });

    it('pauseDuringPaginationInvalidatesTargetEvenAfterResume', 0, async () => {
      const repository = new ControlledQuestionAnswerRepository();
      const seed: QuestionAnswersViewState = {
        phase: QuestionAnswersPhase.READY, items: [content('1')], loadingMore: false,
        canLoadMore: true, sortOrder: QuestionAnswerSortOrder.DEFAULT, errorMessage: '', requiresLogin: false,
        nextCursor: 'next'
      };
      const navigator = new QuestionAnswerNavigator('123', '1', seed, repository);
      const preparing = navigator.prepareMove(1);
      navigator.pause(); navigator.resume();
      const latePage: QuestionAnswerFeedPage = { items: [content('2')],
        cursor: { isEnd: true, isStart: false, page: 2, total: 2 } };
      repository.finish?.(latePage);
      expect(await preparing === undefined).assertTrue();
      expect(navigator.currentId()).assertEqual('1');
      expect(navigator.commitMove('2')).assertFalse();
      navigator.dispose();
    });

    it('navigatorLoadsNextPageAndKeepsPreviousItems', 0, async () => {
      const seed: QuestionAnswersViewState = {
        phase: QuestionAnswersPhase.READY, items: [content('1'), content('2')], loadingMore: false,
        canLoadMore: true, sortOrder: QuestionAnswerSortOrder.DEFAULT, errorMessage: '', requiresLogin: false,
        nextCursor: 'next'
      };
      const repository = new FakeQuestionAnswerRepository([
        { items: [content('3')], cursor: { isEnd: true, isStart: false, page: 2, total: 3 } }
      ]);
      const navigator = new QuestionAnswerNavigator('123', '2', seed, repository);
      expect(navigator.isLastAnswer()).assertFalse();
      expect(await navigator.move(-1)).assertEqual('1');
      expect(navigator.isFirstAnswer()).assertTrue();
      expect(await navigator.move(1)).assertEqual('2');
      expect(await navigator.move(1)).assertEqual('3');
      expect(navigator.isLastAnswer()).assertTrue();
      expect(navigator.isFirstAnswer()).assertFalse();
      expect(repository.calls).assertEqual(1);
      navigator.dispose();
    });

    it('confirmsBoundariesOnlyAfterLocatingTheDirectAnswer', 0, async () => {
      const repository = new ControlledQuestionAnswerRepository();
      const navigator = new QuestionAnswerNavigator('123', '1', undefined, repository);
      expect(navigator.isFirstAnswer()).assertFalse();
      expect(navigator.isLastAnswer()).assertFalse();
      repository.finish?.({ items: [content('1')],
        cursor: { isEnd: true, isStart: true, page: 1, total: 1 } });
      await new Promise<void>((resolve): void => { setTimeout(resolve, 0); });
      expect(navigator.isFirstAnswer()).assertTrue();
      expect(navigator.isLastAnswer()).assertTrue();
      navigator.pause();
      expect(navigator.isFirstAnswer()).assertFalse();
      expect(navigator.isLastAnswer()).assertFalse();
      navigator.dispose();
    });

    it('doesNotReportBoundariesAfterFirstPageFails', 0, async () => {
      const repository = new ControlledQuestionAnswerRepository();
      const navigator = new QuestionAnswerNavigator('123', '1', undefined, repository);
      repository.fail?.(new Error('network timeout'));
      await new Promise<void>((resolve): void => { setTimeout(resolve, 0); });
      expect(navigator.errorMessage().length > 0).assertTrue();
      expect(navigator.isFirstAnswer()).assertFalse();
      expect(navigator.isLastAnswer()).assertFalse();
      navigator.dispose();
    });

    it('doesNotReportBoundariesForAnEmptyAnswerList', 0, async () => {
      const repository = new FakeQuestionAnswerRepository([
        { items: [], cursor: { isEnd: true, isStart: true, page: 1, total: 0 } }
      ]);
      const navigator = new QuestionAnswerNavigator('123', '1', undefined, repository);
      await new Promise<void>((resolve): void => { setTimeout(resolve, 0); });
      expect(navigator.isFirstAnswer()).assertFalse();
      expect(navigator.isLastAnswer()).assertFalse();
      navigator.dispose();
    });

    it('navigatorSeedlessLocatesCurrentAndMovesToNext', 0, async () => {
      // 信息流直达：无种子，控制器自动拉取问题回答列表后回填当前索引。
      const repository = new FakeQuestionAnswerRepository([
        { items: [content('1'), content('2'), content('3')],
          cursor: { isEnd: false, isStart: true, next: 'next', page: 1, total: 3 } }
      ]);
      const navigator = new QuestionAnswerNavigator('123', '2', undefined, repository);
      expect(navigator.hasNext()).assertFalse();
      await new Promise<void>((resolve): void => { setTimeout(resolve, 0); });
      expect(navigator.currentId()).assertEqual('2');
      expect(navigator.hasNext()).assertTrue();
      const preview = navigator.nextAnswerPreview();
      expect(preview?.answerId).assertEqual('3');
      expect(preview?.authorName).assertEqual('作者');
      expect(preview?.voteupCount).assertEqual(3);
      expect(preview?.commentCount).assertEqual(4);
      const previousPreview = navigator.previousAnswerPreview();
      expect(previousPreview?.answerId).assertEqual('1');
      expect(previousPreview?.authorName).assertEqual('作者');
      expect(await navigator.move(1)).assertEqual('3');
      expect(navigator.isLastAnswer()).assertFalse();
      expect(await navigator.move(-1)).assertEqual('2');
      navigator.dispose();
    });

    it('navigatorPreviousPreviewNoneOnFirstAnswer', 0, async () => {
      // 首答固定无上一答：预览接口返回 undefined，对应顶部过滑不生效。
      const seed: QuestionAnswersViewState = {
        phase: QuestionAnswersPhase.READY, items: [content('1'), content('2')], loadingMore: false,
        canLoadMore: false, sortOrder: QuestionAnswerSortOrder.DEFAULT, errorMessage: '', requiresLogin: false
      };
      const repository = new FakeQuestionAnswerRepository([
        { items: [], cursor: { isEnd: true, isStart: true, next: '', page: 1, total: 2 } }
      ]);
      const navigator = new QuestionAnswerNavigator('123', '2', seed, repository);
      const preview = navigator.previousAnswerPreview();
      expect(preview?.answerId).assertEqual('1');
      expect(preview?.authorName).assertEqual('作者');
      expect(await navigator.move(-1)).assertEqual('1');
      expect(navigator.hasPrevious()).assertFalse();
      expect(navigator.previousAnswerPreview()).assertUndefined();
      navigator.dispose();
    });

    it('horizontalSwitchFromFirstAnswerDoesNotRequireBottomEdge', 0, () => {
      // 横向分页手势与正文纵向滚动位置无关：首答停在顶部也能向左切下一答。
      expect(accumulateAnswerSwitchDrag('horizontal', 0, 0, -60,
        true, false, false, true)).assertEqual(-60);
      // 同样输入在纵向模式下必须先贴底，避免正文普通上滑误切回答。
      expect(accumulateAnswerSwitchDrag('vertical', 0, 0, -60,
        true, false, false, true)).assertEqual(0);
      // 中间回答向右切上一答同样与正文是否贴顶无关。
      expect(accumulateAnswerSwitchDrag('horizontal', 0, 0, 60,
        false, false, true, true)).assertEqual(60);
      expect(accumulateAnswerSwitchDrag('vertical', 0, 0, 60,
        false, false, true, true)).assertEqual(0);
      // 首答没有上一答，向右拖动不得产生切换偏移。
      expect(accumulateAnswerSwitchDrag('horizontal', 0, 0, 60,
        true, false, false, true)).assertEqual(0);
    });

    it('accumulatesBoundaryDragOnlyTowardBlockedDirection', 0, () => {
      // 最后一答向下滑：负数方向累计，反向拖动只回收已有位移。
      expect(accumulateAnswerBoundaryDrag(-1, 0, -30)).assertEqual(-30);
      expect(accumulateAnswerBoundaryDrag(-1, -30, -20)).assertEqual(-50);
      expect(accumulateAnswerBoundaryDrag(-1, -50, 20)).assertEqual(-30);
      expect(accumulateAnswerBoundaryDrag(-1, -10, 30)).assertEqual(0);
      // 第一答向上滑：正数方向对称，且不会越过零点变成另一方向。
      expect(accumulateAnswerBoundaryDrag(1, 0, 30)).assertEqual(30);
      expect(accumulateAnswerBoundaryDrag(1, 30, 20)).assertEqual(50);
      expect(accumulateAnswerBoundaryDrag(1, 10, -30)).assertEqual(0);
      expect(accumulateAnswerBoundaryDrag(0, 0, -30)).assertEqual(0);
    });

    it('navigatorSeedlessFallsBackToFirstWhenCurrentAbsent', 0, async () => {
      // 当前回答不在列表里（如被过滤）：首个非当前回答作为下一答；
      // 切走后「上一答」仍要能滑回入口回答（否则左滑之后无法右滑回来）。
      const repository = new FakeQuestionAnswerRepository([
        { items: [content('7'), content('8')],
          cursor: { isEnd: true, isStart: true, page: 1, total: 2 } }
      ]);
      const navigator = new QuestionAnswerNavigator('123', '99', undefined, repository);
      await new Promise<void>((resolve): void => { setTimeout(resolve, 0); });
      expect(navigator.hasNext()).assertTrue();
      const preview = navigator.nextAnswerPreview();
      expect(preview?.answerId).assertEqual('7');
      expect(await navigator.move(1)).assertEqual('7');
      // 入口回答不在列表里，但它仍作为列表首条之前的"虚拟上一答"存在。
      expect(navigator.hasPrevious()).assertTrue();
      expect(navigator.previousAnswerPreview()?.answerId).assertEqual('99');
      expect(navigator.isFirstAnswer()).assertFalse();
      expect(await navigator.move(-1)).assertEqual('99');
      expect(navigator.hasPrevious()).assertFalse();
      expect(navigator.isFirstAnswer()).assertFalse();
      // 回到入口后再左滑仍是列表首条。
      expect(await navigator.move(1)).assertEqual('7');
      navigator.dispose();
    });
  });
}
