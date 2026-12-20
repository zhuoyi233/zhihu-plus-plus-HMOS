import { describe, expect, it } from '@ohos/hypium';
import {
  Answer,
  Article,
  CollectionContentItem,
  CollectionContentKind,
  CollectionContentPage,
  CollectionExportCancelledError,
  CollectionExportHtmlEntry,
  CollectionExportProgress,
  CollectionPage,
  CollectionRepository,
  CollectionSummary,
  ContentRepository,
  exportCollectionHtmlEntries,
  loadAllCollectionItemsForExport,
  Question
} from 'data';

class StubCollectionRepository implements CollectionRepository {
  private readonly pages: Map<string, CollectionContentPage> = new Map<string, CollectionContentPage>();

  addPage(cursorKey: string, page: CollectionContentPage): void {
    this.pages.set(cursorKey, page);
  }

  async getCollectionsPage(_urlToken: string, _cursor?: string): Promise<CollectionPage> {
    throw new Error('unused');
  }

  async getCollection(collectionId: string): Promise<CollectionSummary> {
    return {
      id: collectionId,
      title: '我的收藏',
      description: '',
      isPublic: true,
      answerCount: 1,
      followerCount: 0,
      itemCount: 3,
      likeCount: 0,
      commentCount: 0,
      isFavorited: false,
      updatedAt: 0
    };
  }

  async getCollectionItemsPage(_collectionId: string, cursor?: string): Promise<CollectionContentPage> {
    const key = cursor ?? '';
    const page = this.pages.get(key);
    if (page === undefined) {
      throw new Error(`unexpected cursor: ${key}`);
    }
    return page;
  }

  async getContentCollections(_contentType: string, _contentId: string): Promise<Array<CollectionSummary>> {
    return [];
  }

  async createCollection(_title: string, _description: string, _isPublic: boolean): Promise<void> {}
  async deleteCollection(_collectionId: string): Promise<void> {}
  async addContentToCollection(_collectionId: string, _contentType: string, _contentId: string): Promise<void> {}
  async removeContentFromCollection(_collectionId: string, _contentType: string, _contentId: string): Promise<void> {}
  cancel(): void {}
}

class StubContentRepository implements ContentRepository {
  readonly answers: Map<string, Answer> = new Map<string, Answer>();
  readonly articles: Map<string, Article> = new Map<string, Article>();

  async getQuestion(_id: string): Promise<Question> {
    throw new Error('unused');
  }

  async getAnswer(id: string): Promise<Answer> {
    const found = this.answers.get(id);
    if (found === undefined) {
      throw new Error(`answer ${id} missing`);
    }
    return found;
  }

  async getArticle(id: string): Promise<Article> {
    const found = this.articles.get(id);
    if (found === undefined) {
      throw new Error(`article ${id} missing`);
    }
    return found;
  }

  cancel(): void {}
}

function makeItem(kind: CollectionContentKind, id: string, title: string): CollectionContentItem {
  return {
    kind: kind,
    id: id,
    title: title,
    excerpt: '',
    details: '',
    voteupCount: 1,
    commentCount: 0,
    createdAt: 1700000000
  };
}

export default function collectionExportRunnerTest(): void {
  describe('CollectionExportRunner', () => {
    it('loadsAllPagesAndGuardsAgainstCursorLoops', 0, async () => {
      const repo = new StubCollectionRepository();
      repo.addPage('', {
        items: [makeItem(CollectionContentKind.ANSWER, '1', '回答一')],
        cursor: { isEnd: false, isStart: true, next: 'page2', page: 1, total: 2 }
      });
      repo.addPage('page2', {
        items: [makeItem(CollectionContentKind.ARTICLE, '2', '文章二')],
        // 故意回指已访问游标，验证防死循环保护
        cursor: { isEnd: false, isStart: false, next: 'page2', page: 2, total: 2 }
      });

      const all = await loadAllCollectionItemsForExport(repo, 'col-1');
      expect(all.length).assertEqual(2);
      expect(all[0].id).assertEqual('1');
      expect(all[1].id).assertEqual('2');
    });

    it('exportsAnswersAndArticlesSkipsPinsAndIsolatesSingleItemFailures', 0, async () => {
      const entries: Array<CollectionExportHtmlEntry> = [];
      const contentRepo = new StubContentRepository();
      contentRepo.answers.set('101', {
        id: '101',
        questionId: 'q1',
        questionTitle: '回答问题标题',
        contentHtml: '<p>回答正文<img src="https://pic1.zhimg.com/a.png" /></p>',
        excerpt: '',
        url: 'https://www.zhihu.com/question/q1/answer/101',
        voteupCount: 10,
        commentCount: 2,
        createdAt: 1700000000,
        updatedAt: 1700000000
      });
      contentRepo.articles.set('202', {
        id: '202',
        title: '专栏文章标题',
        contentHtml: '<p>文章正文</p>',
        excerpt: '',
        url: 'https://zhuanlan.zhihu.com/p/202',
        voteupCount: 20,
        commentCount: 3,
        createdAt: 1700000000,
        updatedAt: 1700000000
      });

      const items: Array<CollectionContentItem> = [
        makeItem(CollectionContentKind.ANSWER, '101', '回答问题标题'),
        makeItem(CollectionContentKind.PIN, '303', '想法条目'),
        makeItem(CollectionContentKind.ANSWER, '404', '缺失回答'),
        makeItem(CollectionContentKind.ARTICLE, '202', '专栏文章标题')
      ];
      const progressEvents: Array<CollectionExportProgress> = [];
      const fixedTs = new Date(2026, 4, 1, 12, 0, 0).getTime();

      const result = await exportCollectionHtmlEntries(
        items,
        {
          writeEntry: async (entry: CollectionExportHtmlEntry): Promise<void> => {
            entries.push(entry);
          },
          contentRepository: contentRepo,
          resolveImageDataUrl: async (_url: string): Promise<string> => 'data:image/png;base64,QUFB'
        },
        {
          includeImages: true,
          onProgress: (progress: CollectionExportProgress): void => {
            progressEvents.push(progress);
          },
          nowMillis: (): number => fixedTs
        }
      );

      expect(result.totalCount).assertEqual(4);
      expect(result.successCount).assertEqual(2);
      expect(result.skippedCount).assertEqual(1);
      expect(result.failedCount).assertEqual(1);
      expect(entries.length).assertEqual(2);
      expect(entries[0].fileName.startsWith('1_zhihu++_回答问题标题_')).assertTrue();
      expect(entries[0].htmlContent.indexOf('data:image/png;base64,QUFB') >= 0).assertTrue();
      expect(entries[1].fileName.startsWith('4_zhihu++_专栏文章标题_')).assertTrue();
      expect(progressEvents.length > 0).assertTrue();
      expect(progressEvents[progressEvents.length - 1].processedCount).assertEqual(4);
    });

    it('awaitsEachWriteAndOnlyCountsFilesWrittenSuccessfully', 0, async () => {
      const repo = new StubContentRepository();
      repo.articles.set('1', {
        id: '1', title: '文章', contentHtml: '<p>正文</p>', excerpt: '', url: 'https://zhuanlan.zhihu.com/p/1',
        voteupCount: 1, commentCount: 0, createdAt: 1700000000, updatedAt: 1700000000
      });
      const item = makeItem(CollectionContentKind.ARTICLE, '1', '文章');
      let firstFinished = false;
      const result = await exportCollectionHtmlEntries([item, item], {
        contentRepository: repo,
        writeEntry: async (entry: CollectionExportHtmlEntry): Promise<void> => {
          if (entry.fileName.startsWith('1_')) {
            await Promise.resolve();
            firstFinished = true;
            throw new Error('write failed');
          }
          expect(firstFinished).assertTrue();
        }
      }, { includeImages: false });
      expect(result.failedCount).assertEqual(1);
      expect(result.successCount).assertEqual(1);
    });

    it('stopsImmediatelyWhenCancelled', 0, async () => {
      const contentRepo = new StubContentRepository();
      const items: Array<CollectionContentItem> = [
        makeItem(CollectionContentKind.ARTICLE, '1', '文章一')
      ];
      let cancelled = false;
      try {
        await exportCollectionHtmlEntries(
          items,
          { writeEntry: async (): Promise<void> => {}, contentRepository: contentRepo },
          {
            includeImages: false,
            isCancelled: (): boolean => true
          }
        );
      } catch (error) {
        cancelled = error instanceof CollectionExportCancelledError;
      }
      expect(cancelled).assertTrue();
    });
  });
}
