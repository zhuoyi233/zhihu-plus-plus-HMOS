import { AppDestination, AppDestinationName } from 'core';
import {
  AppPreferencesStore,
  BlockedFeedHistoryStore,
  ContentBlockingMatcher,
  BlockingRuleMatcher,
  BlockingRuleStore,
  ChannelFeedRepository,
  ChannelFeedSource,
  CollectionRepository,
  CommentRepository,
  ContentDraftStore,
  ContentFilterRuntimeStore,
  ContentBlockingStrategy,
  ContentRepository,
  DefaultChannelFeedRepository,
  DefaultCollectionRepository,
  DefaultCommentRepository,
  DefaultCreationPublishRepository,
  DefaultContentRepository,
  DefaultDailyStoryRepository,
  DefaultFeedRepository,
  DefaultFollowRepository,
  DefaultPeopleContentRepository,
  DefaultPeopleRepository,
  DefaultPinRepository,
  DefaultPinLikeRepository,
  DefaultPinPublishRepository,
  DefaultQuestionAnswerFeedRepository,
  DefaultRecentFollowingUsersRepository,
  DefaultSearchRepository,
  DefaultOnlineHistoryRepository,
  HttpRemoteHistorySource,
  RemoteReadStore,
  RemoteHistorySync,
  DefaultReadHistoryUploadRepository,
  DefaultLastReadTouchRepository,
  DefaultMobileNotificationRepository,
  DefaultVoteRepository,
  DefaultLinkCardMetaRepository,
  LinkCardMetaRepository,
  DefaultSegmentReactionRepository,
  DefaultSegmentCommentRepository,
  SegmentCommentTarget,
  FeedRepository,
  FollowRepository,
  getAppDatabase,
  getAppSessionOwner,
  MobileNotificationRepository,
  NotificationSettingsGateway,
  OpenedContentStore,
  OnlineHistoryRepository,
  LastReadTouchRepository,
  ReadHistoryUploadRepository,
  PeopleContentRepository,
  PeopleDetailRepository,
  RecentFollowingUsersRepository,
  PinRepository,
  PinLikeRepository,
  SearchRepository,
  SessionRepository,
  SessionStatus,
  DailyStoryRepository,
  DraftRepository,
  EncryptedDraftBodyStore,
  ExistingAnswerForEditing,
  ImageUploadSource,
  AnswerPublishRepository,
  PinPublishRepository,
  QuestionAnswerFeedRepository,
  VoteRepository,
  SegmentReactionRepository,
  VideoRepository,
  DefaultVideoRepository,
  ZhihuHttpClient,
  ZhihuMobileHttpClient
} from 'data';
import { BackgroundTaskProbePage } from './BackgroundTaskProbe';
import { DatabaseProbePage } from './DatabaseProbe';
import { DeepLinkProbePage } from './DeepLinkProbe';
import { DomainFixtureProbe } from './DomainFixtureProbe';
import { AppShell } from './AppShell';
import { preloadService } from './PreloadCenter';
import { QrScanProbePage } from './QrScanProbe';
import { QrDesktopLoginScanPage } from './QrDesktopLoginScanPage';
import { ReaderProbe } from './ReaderProbe';
import { ImageProbe } from './ImageProbe';
import { ContinuousReadingPrototype } from './ContinuousReadingPrototype';
import { ContinuousAnswerPage } from './ContinuousAnswerPage';
import { ContinuousAnswerRepositories } from './ContinuousAnswerRepositories';
import { TechnicalLabPage } from './TechnicalLabPage';
import { HomeFeedPage } from './HomeFeedPage';
import { SearchPage } from './SearchPage';
import { CommentPage } from './CommentLayer';
import { AnswerDetailPage, ArticleDetailPage, QuestionDetailPage } from './ContentDetailPages';
import { VideoPlaybackPage } from './VideoPlaybackPage';
import {
  AnswerPublishPage,
  AnswerPublishImageUploaderFactory,
  AnswerPublishPageControllerFactory,
  LocalDraftAnswerPublishControllerFactory,
  SeededAnswerPublishRepository
} from './AnswerPublishPage';
import {
  LocalDraftPinPublishPageConfigurationFactory,
  PinDraftResumeListGateway,
  PinPublishPage,
  PinPublishPageConfigurationFactory
} from './PinPublishPage';
import { PinDraftInboxPage } from './PinDraftInboxPage';
import { LoginPage } from './LoginPage';
import { ChannelFeedPage } from './ChannelFeedPage';
import { FollowingFeedPage } from './FollowingFeedPage';
import { DailyStoryDetailPage } from './DailyStoryDetailPage';
import { PeopleDetailPage } from './PeoplePinDetailPages';
import { PinDetailPage } from './PinDetailPage';
import { BlockingRulesPage } from './BlockingRulesPage';
import { BlockedFeedHistoryPage } from './BlockedFeedHistoryPage';
import { ReadHistoryPage } from './ReadHistoryPage';
import { LocalHistoryPage } from './LocalHistoryPage';
import { CollectionPage } from './CollectionPage';
import { CollectionContentPage } from './CollectionContentPage';
import { NotificationPage } from './NotificationPage';
import { NotificationTimelinePage } from './NotificationTimelinePage';
import { PrivateMessagePage } from './PrivateMessagePage';
import { NotificationSettingsPage } from './NotificationSettingsPage';
import { ReadHistoryContentKind, ReadHistoryOpenTarget } from './ReadHistoryState';
import { ProductionImageAttachmentUploaderFactory } from '../platform/SystemImageUploadPlatform';
import { configureReadingRuntime } from './ReadingPlayerRuntime';

// 保持帧序列引用稳定，首页挂载或窗口尺寸变化时不重新加载动画。
const LAUNCH_FRAMES: ImageFrameInfo[] = [
  { src: $r('app.media.launch_frame_01') }, { src: $r('app.media.launch_frame_02') },
  { src: $r('app.media.launch_frame_03') }, { src: $r('app.media.launch_frame_04') },
  { src: $r('app.media.launch_frame_05') }, { src: $r('app.media.launch_frame_06') },
  { src: $r('app.media.launch_frame_07') }, { src: $r('app.media.launch_frame_08') },
  { src: $r('app.media.launch_frame_09') }, { src: $r('app.media.launch_frame_10') },
  { src: $r('app.media.launch_frame_11') }, { src: $r('app.media.launch_frame_12') },
  { src: $r('app.media.launch_frame_13') }, { src: $r('app.media.launch_frame_14') },
  { src: $r('app.media.launch_frame_15') }, { src: $r('app.media.launch_frame_16') },
  { src: $r('app.media.launch_frame_17') }, { src: $r('app.media.launch_frame_18') },
  { src: $r('app.media.launch_frame_19') }, { src: $r('app.media.launch_frame_20') },
  { src: $r('app.media.launch_frame_21') }, { src: $r('app.media.launch_frame_22') },
  { src: $r('app.media.launch_frame_23') }, { src: $r('app.media.launch_frame_24') },
  { src: $r('app.media.launch_frame_25') }, { src: $r('app.media.launch_frame_26') },
  { src: $r('app.media.launch_frame_27') }, { src: $r('app.media.launch_frame_28') }
];

@Entry
@Component
struct Index {
  @State private compositionReady: boolean = false;
  @State private launchVisible: boolean = true;
  @State private launchSide: number = 0;
  private launchTimeout: number = -1;
  @State private compositionPreparing: boolean = false;
  @State private session?: SessionRepository = undefined;
  @State private openedContentStore?: OpenedContentStore = undefined;
  @State private blockingRuleStore?: BlockingRuleStore = undefined;
  @State private blockedFeedHistoryStore?: BlockedFeedHistoryStore = undefined;
  @State private preferencesStore?: AppPreferencesStore = undefined;
  @State private homeRepository?: FeedRepository = undefined;
  /** 双缓冲预取专用首页仓库工厂（与控制器隔离）。 */
  private homePrefetchRepositoryFactory: () => FeedRepository | undefined = () => undefined;
  @State private searchRepository?: SearchRepository = undefined;
  @State private followingRepository?: ChannelFeedRepository = undefined;
  @State private followingRecommendRepository?: ChannelFeedRepository = undefined;
  @State private followingUsersRepository?: RecentFollowingUsersRepository = undefined;
  @State private hotRepository?: ChannelFeedRepository = undefined;
  private hotQuestionRepositoryFactory: () => ContentRepository | undefined = () => undefined;
  @State private dailyRepository?: ChannelFeedRepository = undefined;
  @State private dailyStoryRepository?: DailyStoryRepository = undefined;
  @State private questionRepository?: ContentRepository = undefined;
  private questionAnswerFeedFactory: () => QuestionAnswerFeedRepository | undefined = () => undefined;
  /** 回答页邻答预取专用仓库（与页面正文仓库隔离，避免互相 cancel）。 */
  private answerPrefetchRepositoryFactory: () => ContentRepository | undefined = () => undefined;
  @State private answerRepository?: ContentRepository = undefined;
  private hotCommentRepositoryFactory: () => CommentRepository | undefined = () => undefined;
  @State private articleRepository?: ContentRepository = undefined;
  private continuousRepositoriesFactory: () => ContinuousAnswerRepositories = (): ContinuousAnswerRepositories =>
    new ContinuousAnswerRepositories();
  /** 内容屏蔽匹配器（RULES_ONLY）：连续页屏蔽后对已加载回答重过滤。 */
  @State private contentBlockingMatcher?: ContentBlockingMatcher = undefined;
  @State private peopleRepository?: PeopleDetailRepository = undefined;
  @State private peopleContentRepository?: PeopleContentRepository = undefined;
  @State private pinRepository?: PinRepository = undefined;
  @State private onlineHistoryRepository?: OnlineHistoryRepository = undefined;
  /** 阅读历史上云仓库：打开问题/回答/文章/想法时对齐上游 addReadHistory 上报。 */
  @State private readHistoryUploader?: ReadHistoryUploadRepository = undefined;
  /** 上次阅读上报仓库：首页点击 read、feed 曝光 touch（对齐上游 lastread/touch）。 */
  @State private lastReadTouchRepository?: LastReadTouchRepository = undefined;
  @State private voteRepository?: VoteRepository = undefined;
  @State private pinLikeRepository?: PinLikeRepository = undefined;
  /** 推荐阅读卡片站内元数据（赞同/评论计数与资源类型）。 */
  @State private linkCardMetaRepository?: LinkCardMetaRepository = undefined;
  @State private segmentReactionRepository?: SegmentReactionRepository = undefined;
  private segmentCommentRepositoryHttpClient: ZhihuHttpClient = new ZhihuHttpClient();
  private videoRepository?: VideoRepository = undefined;
  @State private followRepository?: FollowRepository = undefined;
  @State private collectionRepository?: CollectionRepository = undefined;
  private exportCollectionRepositoryFactory: () => CollectionRepository | undefined = () => undefined;
  private exportContentRepositoryFactory: () => ContentRepository | undefined = () => undefined;
  @State private commentRepository?: CommentRepository = undefined;
  private notificationRepositoryFactory?: () => MobileNotificationRepository = undefined;
  @State private notificationSettings?: NotificationSettingsGateway = undefined;
  private answerPublishFactory: AnswerPublishPageControllerFactory | undefined = undefined;
  private answerImageUploaderFactory: AnswerPublishImageUploaderFactory | undefined = undefined;
  private pinPublishFactory: PinPublishPageConfigurationFactory | undefined = undefined;
  private pinDraftResumeGateway: PinDraftResumeListGateway | undefined = undefined;

  aboutToAppear(): void {
    if (this.compositionReady || this.compositionPreparing) {
      return;
    }
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    this.compositionPreparing = true;
    const sessionOwner = getAppSessionOwner(context);
    const session = sessionOwner.getRepository();
    const draftRepository = new DraftRepository(new ContentDraftStore(getAppDatabase(context)),
      new EncryptedDraftBodyStore(context));
    const openedContentStore = new OpenedContentStore(getAppDatabase(context));
    const blockingRuleStore = new BlockingRuleStore(getAppDatabase(context));
    const blockedFeedHistoryStore = new BlockedFeedHistoryStore(getAppDatabase(context));
    const preferencesStore = new AppPreferencesStore(context);
    const filterRuntimeStore = new ContentFilterRuntimeStore(getAppDatabase(context), blockedFeedHistoryStore);
    const homeBlockingMatcher = new BlockingRuleMatcher(blockingRuleStore, preferencesStore,
      ContentBlockingStrategy.HOME_FULL, preferencesStore, filterRuntimeStore);
    const blockingMatcher = new BlockingRuleMatcher(blockingRuleStore, preferencesStore,
      ContentBlockingStrategy.RULES_ONLY);
    sessionOwner.restoreDeferred().catch((_error: Error): void => {
    }).then(async (): Promise<void> => {
      // 在 AppShell 和关注页挂载前恢复，避免异步读取覆盖用户刚做出的排序选择。
      const followingTabIndex = await preferencesStore.loadFollowingFeedTabIndex()
        .catch((_error: Error): number => 0);
      const followingTimeOrder = await preferencesStore.loadFollowingTimeOrder()
        .catch((_error: Error): boolean => false);
      AppStorage.setOrCreate('followingSelectedTabIndex', followingTabIndex);
      AppStorage.setOrCreate('followingTabProgress', followingTabIndex);
      AppStorage.setOrCreate('followingTimeOrder', followingTimeOrder);
      this.session = session;
      this.openedContentStore = openedContentStore;
      this.blockingRuleStore = blockingRuleStore;
      this.blockedFeedHistoryStore = blockedFeedHistoryStore;
      this.contentBlockingMatcher = blockingMatcher;
      this.preferencesStore = preferencesStore;
      const remoteHistory = new RemoteHistorySync(new HttpRemoteHistorySource(new ZhihuHttpClient(session)),
        new RemoteReadStore(getAppDatabase(context)), (): string => {
          const state = session.getState();
          return state.status === SessionStatus.AUTHENTICATED ? state.profile?.id ?? '' : '';
        }, preferencesStore);
      this.homeRepository = new DefaultFeedRepository(new ZhihuHttpClient(session), homeBlockingMatcher,
        preferencesStore, preferencesStore, new ZhihuMobileHttpClient(session), session, remoteHistory,
        new DefaultContentRepository(new ZhihuHttpClient(session)));
      // 最后一个参数 skipStartupCache=true：pending 必须拿到网络新页，否则会反复读到同一份快照。
      this.homePrefetchRepositoryFactory = (): FeedRepository => new DefaultFeedRepository(
        new ZhihuHttpClient(session), homeBlockingMatcher, preferencesStore, preferencesStore,
        new ZhihuMobileHttpClient(session), session, remoteHistory,
        new DefaultContentRepository(new ZhihuHttpClient(session)), true);
      this.searchRepository = new DefaultSearchRepository(new ZhihuHttpClient(session), blockingMatcher);
      this.followingRepository = new DefaultChannelFeedRepository(new ZhihuHttpClient(session), blockingMatcher);
      this.followingRecommendRepository = new DefaultChannelFeedRepository(new ZhihuHttpClient(session), blockingMatcher);
      this.followingUsersRepository = new DefaultRecentFollowingUsersRepository(new ZhihuHttpClient(session));
      this.hotRepository = new DefaultChannelFeedRepository(new ZhihuHttpClient(session), blockingMatcher);
      this.hotQuestionRepositoryFactory = (): ContentRepository => new DefaultContentRepository(new ZhihuHttpClient(session));
      this.dailyRepository = new DefaultChannelFeedRepository(new ZhihuHttpClient(), blockingMatcher);
      this.dailyStoryRepository = new DefaultDailyStoryRepository(new ZhihuHttpClient());
      this.questionRepository = new DefaultContentRepository(new ZhihuHttpClient(session));
      this.videoRepository = new DefaultVideoRepository(new ZhihuHttpClient(session));
      this.questionAnswerFeedFactory = (): QuestionAnswerFeedRepository =>
        new DefaultQuestionAnswerFeedRepository(new ZhihuHttpClient(session), blockingMatcher);
      this.answerRepository = new DefaultContentRepository(new ZhihuHttpClient(session));
      this.answerPrefetchRepositoryFactory = (): ContentRepository =>
        new DefaultContentRepository(new ZhihuHttpClient(session));
      this.hotCommentRepositoryFactory = (): CommentRepository =>
        new DefaultCommentRepository(new ZhihuHttpClient(session));
      // 必须在两个工厂都赋值之后再装配预加载：传入闭包而不是当时的字段值，避免拿到默认空实现。
      // 段评预取使用**独立** client：页面与预取共用同一个 client 会撞上单飞（rejected busy）。
      preloadService().configure(
        (): ContentRepository | undefined => this.hotQuestionRepositoryFactory(),
        (): CommentRepository | undefined => this.hotCommentRepositoryFactory(),
        (target: SegmentCommentTarget): CommentRepository | undefined =>
          new DefaultSegmentCommentRepository(target, new ZhihuHttpClient(session)),
        (): ChannelFeedRepository => new DefaultChannelFeedRepository(
          new ZhihuHttpClient(session), blockingMatcher));
      this.articleRepository = new DefaultContentRepository(new ZhihuHttpClient(session));
      this.continuousRepositoriesFactory = (): ContinuousAnswerRepositories => new ContinuousAnswerRepositories(session);
      this.peopleRepository = new DefaultPeopleRepository(new ZhihuHttpClient(session));
      this.peopleContentRepository = new DefaultPeopleContentRepository(new ZhihuHttpClient(session));
      this.pinRepository = new DefaultPinRepository(new ZhihuHttpClient(session));
      // 连续朗读：每条内容用独立仓库实例解析，不与详情页在途请求互相取消。
      configureReadingRuntime({
        contentRepositoryFactory: (): ContentRepository => new DefaultContentRepository(new ZhihuHttpClient(session)),
        pinRepositoryFactory: (): PinRepository => new DefaultPinRepository(new ZhihuHttpClient(session)),
        questionAnswerFeedFactory: (): QuestionAnswerFeedRepository =>
          new DefaultQuestionAnswerFeedRepository(new ZhihuHttpClient(session), blockingMatcher),
        commentRepositoryFactory: (): CommentRepository => new DefaultCommentRepository(new ZhihuHttpClient(session)),
        openedContentStore: openedContentStore,
        preferencesStore: preferencesStore
      });
      this.pinLikeRepository = new DefaultPinLikeRepository(new ZhihuHttpClient(session));
      this.onlineHistoryRepository = new DefaultOnlineHistoryRepository(new ZhihuHttpClient(session),
        (): Promise<void> => remoteHistory.clear());
      this.readHistoryUploader = new DefaultReadHistoryUploadRepository(new ZhihuHttpClient(session), session);
      this.lastReadTouchRepository = new DefaultLastReadTouchRepository(new ZhihuHttpClient(session), session);
      this.voteRepository = new DefaultVoteRepository(new ZhihuHttpClient(session));
      this.linkCardMetaRepository = new DefaultLinkCardMetaRepository(new ZhihuHttpClient(session));
      this.segmentReactionRepository = new DefaultSegmentReactionRepository(new ZhihuHttpClient(session));
      this.segmentCommentRepositoryHttpClient = new ZhihuHttpClient(session);
      this.followRepository = new DefaultFollowRepository(new ZhihuHttpClient(session));
      this.collectionRepository = new DefaultCollectionRepository(new ZhihuHttpClient(session));
      this.exportCollectionRepositoryFactory = (): CollectionRepository =>
        new DefaultCollectionRepository(new ZhihuHttpClient(session));
      this.exportContentRepositoryFactory = (): ContentRepository =>
        new DefaultContentRepository(new ZhihuHttpClient(session));
      this.commentRepository = new DefaultCommentRepository(new ZhihuHttpClient(session));
      this.notificationRepositoryFactory = (): MobileNotificationRepository => new DefaultMobileNotificationRepository(
        new ZhihuMobileHttpClient(session));
      this.notificationSettings = new AppPreferencesStore(context);
      this.answerPublishFactory = new LocalDraftAnswerPublishControllerFactory(session, draftRepository,
        (editSeed: ExistingAnswerForEditing | undefined): AnswerPublishRepository =>
          new SeededAnswerPublishRepository(new DefaultCreationPublishRepository(new ZhihuHttpClient(session)), editSeed));
      const imageUploaders = new ProductionImageAttachmentUploaderFactory(context.cacheDir, session);
      this.answerImageUploaderFactory = () => imageUploaders.create(ImageUploadSource.ANSWER);
      const pinPublishFactory = new LocalDraftPinPublishPageConfigurationFactory(session, draftRepository,
        (): PinPublishRepository => new DefaultPinPublishRepository(new ZhihuHttpClient(session)),
        () => imageUploaders.create(ImageUploadSource.PIN));
      this.pinPublishFactory = pinPublishFactory;
      this.pinDraftResumeGateway = pinPublishFactory;
      this.compositionPreparing = false;
      this.compositionReady = true;
    });
  }

  private dismissLaunch(): void {
    if (this.launchTimeout !== -1) {
      clearTimeout(this.launchTimeout);
      this.launchTimeout = -1;
    }
    this.launchVisible = false;
  }

  onPageHide(): void {
    this.dismissLaunch();
  }

  build() {
    Stack() {
      if (this.compositionReady) {
        AppShell({
          session: this.session,
          homeContent: (reloadToken: number, navigate: (destination: AppDestination) => void): void =>
            this.homeContent(reloadToken, navigate),
          followingContent: (reloadToken: number, navigate: (destination: AppDestination) => void,
            selectedTabIndex: number): void => this.followingContent(reloadToken, navigate, selectedTabIndex),
          hotContent: (reloadToken: number, navigate: (destination: AppDestination) => void): void =>
            this.hotContent(reloadToken, navigate),
          dailyContent: (reloadToken: number, dateCursor: string,
            navigate: (destination: AppDestination) => void): void =>
            this.dailyContent(reloadToken, dateCursor, navigate),
          dailyStoryContent: (id: string, navigate: (destination: AppDestination) => void): void =>
            this.dailyStoryContent(id, navigate),
          searchContent: (query: string, navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.searchContent(query, navigate, onBack),
          commentContent: (destination: AppDestination,
            navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.commentContent(destination, navigate, onBack),
          questionContent: (id: string, navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.questionContent(id, navigate, onBack),
          answerContent: (id: string, navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.answerContent(id, navigate, onBack),
          articleContent: (id: string, navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.articleContent(id, navigate, onBack),
          videoContent: (id: string, navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.videoContent(id, navigate, onBack),
          writeAnswerContent: (questionId: string, answerId: string | undefined,
            navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.writeAnswerContent(questionId, answerId, navigate, onBack),
          writePinContent: (draftId: string, navigate: (destination: AppDestination) => void,
            onBack: () => void): void => this.writePinContent(draftId, navigate, onBack),
          pinDraftInboxContent: (navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.pinDraftInboxContent(navigate, onBack),
          peopleContent: (id: string, navigate: (destination: AppDestination) => void,
            onBack: () => void): void => this.peopleContent(id, navigate, onBack),
          pinContent: (id: string, navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.pinContent(id, navigate, onBack),
          collectionsContent: (id: string, navigate: (destination: AppDestination) => void,
            onBack: () => void): void => this.collectionsContent(id, navigate, onBack),
          collectionContentContent: (id: string, navigate: (destination: AppDestination) => void,
            onBack: () => void): void => this.collectionContentContent(id, navigate, onBack),
          notificationContent: (navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.notificationContent(navigate, onBack),
          notificationEntryContent: (entryName: string, title: string, navigate: (destination: AppDestination) => void): void =>
            this.notificationEntryContent(entryName, title, navigate),
          privateMessageContent: (peerId: string, peerName: string, avatarUrl: string, navigate: (destination: AppDestination) => void): void =>
            this.privateMessageContent(peerId, peerName, avatarUrl, navigate),
          notificationSettingsContent: (navigate: (destination: AppDestination) => void,
            embedded: boolean): void => this.notificationSettingsContent(navigate, embedded),
          blockingRulesContent: (onBack: () => void, embedded: boolean,
            registerActions: (handler: () => void) => void, releaseActions: () => void): void =>
            this.blockingRulesContent(onBack, embedded, registerActions, releaseActions),
          blockedFeedHistoryContent: (onBack: () => void, embedded: boolean,
            registerActions: (handler: () => void) => void, releaseActions: () => void): void =>
            this.blockedFeedHistoryContent(onBack, embedded, registerActions, releaseActions),
          readHistoryContent: (navigate: (destination: AppDestination) => void, onBack: () => void,
            topLevel: boolean): void => this.readHistoryContent(navigate, onBack, topLevel),
          localHistoryContent: (navigate: (destination: AppDestination) => void, onBack: () => void): void =>
            this.localHistoryContent(navigate, onBack),
          loginContent: (onBack: () => void, onAuthenticated: () => void, onScanDesktopLogin: () => void): void =>
            this.loginContent(onBack, onAuthenticated, onScanDesktopLogin),
          technicalLabContent: (navigate: (destination: AppDestination) => void,
            onDeveloperModeDisabled: () => void, embedded: boolean): void =>
            this.technicalLabContent(navigate, onDeveloperModeDisabled, embedded),
          readerProbeContent: (onBack: () => void): void => this.readerProbeContent(onBack),
          imageProbeContent: (onBack: () => void): void => this.imageProbeContent(onBack),
          databaseProbeContent: (onBack: () => void): void => this.databaseProbeContent(onBack),
          deepLinkProbeContent: (onBack: () => void): void => this.deepLinkProbeContent(onBack),
          qrScanProbeContent: (onBack: () => void): void => this.qrScanProbeContent(onBack),
          qrDesktopLoginScanContent: (onBack: () => void): void => this.qrDesktopLoginScanContent(onBack),
          backgroundTaskProbeContent: (onBack: () => void): void => this.backgroundTaskProbeContent(onBack),
          domainFixtureProbeContent: (onBack: () => void): void => this.domainFixtureProbeContent(onBack),
          continuousReadingProtoContent: (onBack: () => void): void => this.continuousReadingProtoContent(onBack),
          continuousAnswerContent: (questionId: string, answerId: string | undefined,
            sort: string | undefined, navigate: (destination: AppDestination) => void,
            onBack: () => void): void =>
            this.continuousAnswerContent(questionId, answerId, sort, navigate, onBack)
        });
      } else if (!this.launchVisible) {
        Text('正在恢复登录状态');
      }
      if (this.launchVisible) {
        Stack() {
          if (this.launchSide > 0) {
            ImageAnimator()
              .images(LAUNCH_FRAMES)
              .width(this.launchSide)
              .height(this.launchSide)
              .iterations(1)
              .duration(700)
              .fillMode(FillMode.Forwards)
              .state(AnimationStatus.Running)
              .onFinish(() => this.dismissLaunch())
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.start_window_background'))
        .onSizeChange((_previous: SizeOptions, current: SizeOptions) => {
          this.launchSide = Math.min(320, Math.min(Number(current.width), Number(current.height)) * 0.6);
        })
        .onClick(() => this.dismissLaunch())
        .onAppear(() => {
          // 异常情况下仍放行首页，不依赖图片加载成功。
          this.launchTimeout = setTimeout(() => this.dismissLaunch(), 1000);
        })
        .transition(TransitionEffect.asymmetric(TransitionEffect.IDENTITY,
          TransitionEffect.OPACITY.animation({ duration: 150 })))
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  homeContent(reloadToken: number, navigate: (destination: AppDestination) => void) {
    HomeFeedPage({
      repository: this.homeRepository,
      contentRepositoryFactory: this.hotQuestionRepositoryFactory,
      homePrefetchRepositoryFactory: this.homePrefetchRepositoryFactory,
      lastReadTouch: this.lastReadTouchRepository,
      reloadToken: reloadToken,
      navigate: navigate,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore,
      openedContentStore: this.openedContentStore
    });
  }

  @Builder
  followingContent(reloadToken: number, navigate: (destination: AppDestination) => void,
    selectedTabIndex: number) {
    FollowingFeedPage({
      recommendRepository: this.followingRecommendRepository,
      usersRepository: this.followingUsersRepository,
      dynamicRepository: this.followingRepository,
      preferences: this.preferencesStore,
      reloadToken: reloadToken,
      selectedTabIndex: selectedTabIndex,
      navigate: navigate,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore
    });
  }

  @Builder
  hotContent(reloadToken: number, navigate: (destination: AppDestination) => void) {
    ChannelFeedPage({
      source: ChannelFeedSource.HOT,
      repository: this.hotRepository,
      questionRepositoryFactory: this.hotQuestionRepositoryFactory,
      reloadToken: reloadToken,
      navigate: navigate,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore
    });
  }

  @Builder
  dailyContent(reloadToken: number, dateCursor: string,
    navigate: (destination: AppDestination) => void) {
    ChannelFeedPage({
      source: ChannelFeedSource.DAILY,
      repository: this.dailyRepository,
      dailyStoryRepository: this.dailyStoryRepository,
      reloadToken: reloadToken,
      dateCursor: dateCursor,
      navigate: navigate,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore
    });
  }

  @Builder
  dailyStoryContent(id: string, navigate: (destination: AppDestination) => void) {
    DailyStoryDetailPage({
      storyId: id,
      // 日报页各自持有仓库实例：一个页面的 cancel 不会取消另一个页面的在途请求。
      repository: new DefaultDailyStoryRepository(new ZhihuHttpClient()),
      navigate: navigate
    });
  }

  @Builder
  searchContent(query: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    SearchPage({
      initialQuery: query,
      repository: this.searchRepository,
      preferences: this.preferencesStore,
      navigate: navigate,
      onBack: onBack
    });
  }

  @Builder
  commentContent(destination: AppDestination,
    navigate: (destination: AppDestination) => void, onBack: () => void) {
    if (destination.name === AppDestinationName.COMMENT) {
      CommentPage({
        contentType: destination.contentType,
        contentId: destination.contentId,
        repository: destination.segmentId === undefined ? this.commentRepository
          : new DefaultSegmentCommentRepository({
            contentType: destination.contentType,
            contentId: destination.contentId,
            segmentId: destination.segmentId,
            segmentContent: destination.segmentContent ?? '',
            paragraphId: destination.segmentParagraphId ?? '',
            startOffset: destination.segmentStartOffset ?? 0,
            endOffset: destination.segmentEndOffset ?? 0
          }, this.segmentCommentRepositoryHttpClient),
        session: this.session,
        navigate: navigate,
        onDismiss: onBack
      });
    } else {
      Blank();
    }
  }

  @Builder
  questionContent(id: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    QuestionDetailPage({
      contentId: id,
      repository: this.questionRepository,
      linkCardMetaRepository: this.linkCardMetaRepository,
      openedContentStore: this.openedContentStore,
      historyUploader: this.readHistoryUploader,
      navigate: navigate,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore,
      voteRepository: this.voteRepository,
      segmentReactionRepository: this.segmentReactionRepository,
      followRepository: this.followRepository,
      collectionRepository: this.collectionRepository,
      commentRepository: this.commentRepository,
      questionAnswerFeedFactory: this.questionAnswerFeedFactory,
      session: this.session,
      onBack: onBack
    });
  }

  @Builder
  answerContent(id: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    AnswerDetailPage({
      contentId: id,
      repository: this.answerRepository,
      answerPrefetchRepositoryFactory: this.answerPrefetchRepositoryFactory,
      hotCommentRepositoryFactory: this.hotCommentRepositoryFactory,
      linkCardMetaRepository: this.linkCardMetaRepository,
      openedContentStore: this.openedContentStore,
      historyUploader: this.readHistoryUploader,
      navigate: navigate,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore,
      voteRepository: this.voteRepository,
      segmentReactionRepository: this.segmentReactionRepository,
      followRepository: this.followRepository,
      collectionRepository: this.collectionRepository,
      commentRepository: this.commentRepository,
      questionAnswerFeedFactory: this.questionAnswerFeedFactory,
      session: this.session,
      onBack: onBack
    });
  }

  @Builder
  articleContent(id: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    ArticleDetailPage({
      contentId: id,
      repository: this.articleRepository,
      hotCommentRepositoryFactory: this.hotCommentRepositoryFactory,
      linkCardMetaRepository: this.linkCardMetaRepository,
      openedContentStore: this.openedContentStore,
      historyUploader: this.readHistoryUploader,
      navigate: navigate,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore,
      voteRepository: this.voteRepository,
      segmentReactionRepository: this.segmentReactionRepository,
      followRepository: this.followRepository,
      collectionRepository: this.collectionRepository,
      commentRepository: this.commentRepository,
      session: this.session,
      onBack: onBack
    });
  }

  @Builder
  videoContent(id: string, _navigate: (destination: AppDestination) => void, onBack: () => void) {
    VideoPlaybackPage({ contentId: id, repository: this.videoRepository, onBack: onBack });
  }

  @Builder
  writeAnswerContent(questionId: string, answerId: string | undefined,
    navigate: (destination: AppDestination) => void, onBack: () => void) {
    AnswerPublishPage({
      questionId: questionId,
      answerId: answerId,
      session: this.session,
      controllerFactory: this.answerPublishFactory,
      imageUploaderFactory: this.answerImageUploaderFactory,
      onGoLogin: (): void => {
        navigate({ name: AppDestinationName.LOGIN });
      },
      onBack: onBack
    });
  }

  @Builder
  writePinContent(draftId: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    PinPublishPage({
      draftId: draftId,
      configurationFactory: this.pinPublishFactory,
      session: this.session,
      onBack: onBack,
      onLoginRequired: (): void => {
        navigate({ name: AppDestinationName.LOGIN });
      },
      onPublished: (contentId: string): void => {
        navigate({ name: AppDestinationName.PIN, id: contentId });
      }
    });
  }

  @Builder
  pinDraftInboxContent(navigate: (destination: AppDestination) => void, onBack: () => void) {
    PinDraftInboxPage({
      gateway: this.pinDraftResumeGateway,
      session: this.session,
      onBack: onBack,
      onOpen: (draftId: string): void => {
        navigate({ name: AppDestinationName.WRITE_PIN, draftId: draftId });
      },
      onGoLogin: (): void => {
        navigate({ name: AppDestinationName.LOGIN });
      }
    });
  }

  @Builder
  peopleContent(id: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    PeopleDetailPage({
      identifier: id,
      repository: this.peopleRepository,
      historyUploader: this.readHistoryUploader,
      contentRepository: this.peopleContentRepository,
      followRepository: this.followRepository,
      session: this.session,
      navigate: navigate,
      onBack: onBack,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore
    });
  }

  @Builder
  pinContent(id: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    PinDetailPage({
      contentId: id,
      repository: this.pinRepository,
      likeRepository: this.pinLikeRepository,
      linkCardMetaRepository: this.linkCardMetaRepository,
      session: this.session,
      openedContentStore: this.openedContentStore,
      historyUploader: this.readHistoryUploader,
      commentRepository: this.commentRepository,
      navigate: navigate,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore,
      onBack: onBack
    });
  }

  @Builder
  collectionsContent(id: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    CollectionPage({
      identifier: id,
      repository: this.collectionRepository,
      session: this.session,
      navigate: navigate,
      onBack: onBack
    });
  }

  @Builder
  collectionContentContent(id: string, navigate: (destination: AppDestination) => void, onBack: () => void) {
    CollectionContentPage({
      collectionId: id,
      repository: this.collectionRepository,
      exportCollectionRepositoryFactory: this.exportCollectionRepositoryFactory,
      exportContentRepositoryFactory: this.exportContentRepositoryFactory,
      session: this.session,
      navigate: navigate,
      onBack: onBack
    });
  }

  @Builder
  notificationContent(navigate: (destination: AppDestination) => void, onBack: () => void) {
    NotificationPage({
      repositoryFactory: this.notificationRepositoryFactory,
      settings: this.notificationSettings,
      session: this.session,
      navigate: navigate,
      onBack: onBack
    });
  }

  @Builder
  notificationSettingsContent(_navigate: (destination: AppDestination) => void, embedded: boolean) {
    NotificationSettingsPage({
      settings: this.notificationSettings,
      embedded: embedded
    });
  }
  @Builder
  notificationEntryContent(entryName: string, title: string, navigate: (destination: AppDestination) => void) {
    NotificationTimelinePage({
      entryName: entryName,
      repositoryFactory: this.notificationRepositoryFactory,
      settings: this.notificationSettings,
      session: this.session,
      navigate: navigate
    });
  }

  @Builder
  privateMessageContent(peerId: string, peerName: string, avatarUrl: string, navigate: (destination: AppDestination) => void) {
    PrivateMessagePage({
      peerId: peerId,
      peerName: peerName,
      avatarUrl: avatarUrl,
      repositoryFactory: this.notificationRepositoryFactory,
      session: this.session,
      navigate: navigate
    });
  }

  @Builder
  blockingRulesContent(onBack: () => void, embedded: boolean,
    registerActions: (handler: () => void) => void, releaseActions: () => void) {
    BlockingRulesPage({
      rules: this.blockingRuleStore,
      preferences: this.preferencesStore,
      onBack: onBack,
      embedded: embedded,
      onRegisterHeaderActions: registerActions,
      onReleaseHeaderActions: releaseActions
    });
  }

  @Builder
  blockedFeedHistoryContent(onBack: () => void, embedded: boolean,
    registerActions: (handler: () => void) => void, releaseActions: () => void) {
    BlockedFeedHistoryPage({
      history: this.blockedFeedHistoryStore,
      onBack: onBack,
      embedded: embedded,
      onRegisterHeaderActions: registerActions,
      onReleaseHeaderActions: releaseActions
    });
  }

  @Builder
  readHistoryContent(navigate: (destination: AppDestination) => void, _onBack: () => void, topLevel: boolean) {
    ReadHistoryPage({
      topLevel: topLevel,
      history: this.openedContentStore,
      onlineHistory: this.onlineHistoryRepository,
      session: this.session,
      onOpen: (target: ReadHistoryOpenTarget): void => {
        this.navigateReadHistoryTarget(navigate, target);
      },
      onGoLogin: (): void => {
        navigate({ name: AppDestinationName.LOGIN });
      },
      onNavigateLocal: (): void => {
        navigate({ name: AppDestinationName.LOCAL_HISTORY });
      }
    });
  }

  @Builder
  localHistoryContent(navigate: (destination: AppDestination) => void, _onBack: () => void) {
    LocalHistoryPage({
      history: this.openedContentStore,
      onOpen: (target: ReadHistoryOpenTarget): void => {
        this.navigateReadHistoryTarget(navigate, target);
      }
    });
  }

  private navigateReadHistoryTarget(navigate: (destination: AppDestination) => void,
    target: ReadHistoryOpenTarget): void {
    if (target.kind === ReadHistoryContentKind.QUESTION) {
      navigate({ name: AppDestinationName.QUESTION, id: target.id });
    } else if (target.kind === ReadHistoryContentKind.ANSWER) {
      navigate({ name: AppDestinationName.ANSWER, id: target.id });
    } else if (target.kind === ReadHistoryContentKind.ARTICLE) {
      navigate({ name: AppDestinationName.ARTICLE, id: target.id });
    } else {
      navigate({ name: AppDestinationName.PIN, id: target.id });
    }
  }

  @Builder
  loginContent(onBack: () => void, onAuthenticated: () => void, onScanDesktopLogin: () => void) {
    LoginPage({
      onBack: onBack,
      onAuthenticated: onAuthenticated,
      onScanDesktopLogin: onScanDesktopLogin
    });
  }

  @Builder
  technicalLabContent(navigate: (destination: AppDestination) => void, onDeveloperModeDisabled: () => void,
    embedded: boolean) {
    TechnicalLabPage({
      navigate: navigate,
      onDeveloperModeDisabled: onDeveloperModeDisabled,
      embedded: embedded
    });
  }

  @Builder
  readerProbeContent(onBack: () => void) {
    ReaderProbe({ onBack: onBack });
  }

  @Builder
  imageProbeContent(onBack: () => void) {
    ImageProbe({ onBack: onBack });
  }

  @Builder
  databaseProbeContent(onBack: () => void) {
    DatabaseProbePage({ onBack: onBack });
  }

  @Builder
  deepLinkProbeContent(onBack: () => void) {
    DeepLinkProbePage({ onBack: onBack });
  }

  @Builder
  qrScanProbeContent(onBack: () => void) {
    QrScanProbePage({ onBack: onBack });
  }

  @Builder
  qrDesktopLoginScanContent(onBack: () => void) {
    QrDesktopLoginScanPage({ onBack: onBack });
  }

  @Builder
  backgroundTaskProbeContent(onBack: () => void) {
    BackgroundTaskProbePage({ onBack: onBack });
  }

  @Builder
  domainFixtureProbeContent(onBack: () => void) {
    DomainFixtureProbe({ onBack: onBack });
  }

  @Builder
  continuousReadingProtoContent(onBack: () => void) {
    ContinuousReadingPrototype({ onBack: onBack });
  }

  @Builder
  continuousAnswerContent(questionId: string, answerId: string | undefined, sort: string | undefined,
    navigate: (destination: AppDestination) => void, onBack: () => void) {
    ContinuousAnswerPage({
      questionId: questionId,
      seedAnswerId: answerId ?? '',
      sortOrder: sort ?? 'default',
      navigate: navigate,
      onBack: onBack,
      feedRepository: this.questionAnswerFeedFactory(),
      repositoriesFactory: this.continuousRepositoriesFactory,
      collectionRepository: this.collectionRepository,
      session: this.session,
      openedContentStore: this.openedContentStore,
      historyUploader: this.readHistoryUploader,
      rules: this.blockingRuleStore,
      history: this.blockedFeedHistoryStore,
      blockingMatcher: this.contentBlockingMatcher,
      exportCommentRepositoryFactory: this.hotCommentRepositoryFactory
    });
  }

}
