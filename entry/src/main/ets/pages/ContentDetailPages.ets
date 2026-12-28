import { AnswerPanePreparation } from './AnswerPanePreparation';
import { AnswerPaneLayout } from './AnswerPaneLayout';
import { AnswerDetailPrefetcher } from './AnswerSwitchPrefetch';
import { QuestionAnswerDataSource } from './QuestionAnswerDataSource';
import { destinationScrollKey } from './DestinationScrollRegistry';
import {
  WIDE_CONTENT_MAX_WIDTH_VP,
  READER_TEXT_MAX_WIDTH_VP,
  contentCenteredPaddingVp,
  feedMinCardWidthVp,
  fitColumnsForContentWidth
} from './FeedWaterfallLayout';
import { QuestionAnswerNavigator, stageQuestionAnswerNavigator, takeQuestionAnswerNavigator } from './QuestionAnswerNavigator';
import { ContentImagePreview } from './NativeContentDocument';
import { publishQuestionTitle } from './QuestionTitleBar';
import { publishAnswerTitle } from './AnswerTitleBar';
import { AnswerTitleGeometry } from './AnswerTitleGeometry';
import { HarmonyOSCapabilities } from '../common/platform/HarmonyOSCapabilities';
import { publishArticleTitle } from './ArticleTitleBar';
import { FeedContentSummary } from './components/FeedContentSummary';
import { HotCommentSection } from './components/HotCommentSection';
import { AnswerCommentComposer } from './components/ReadingWidgets';
import {
  answerSwitchDurationMs,
  answerSwitchPaneOpacity,
  answerSwitchPaneScale,
  answerSwitchProgressRatio,
  answerSwitchStyleValue,
  answerSwitchTranslateWithBoundary
} from './ReadingTweaks';
import { COMMENT_LOGIN_REQUIRED_MESSAGE, commentActionError } from './CommentState';
import { preloadService } from './PreloadCenter';
import {
  HotCommentController,
  HotCommentPhase,
  hotCommentSectionVisible,
  HotCommentViewState
} from './HotCommentState';
import {
  AppPageStatusKind,
  AppPageStatusPanel,
  FeedPullDownIndicatorHost,
  FEED_DIVIDER_ITEM_HORIZONTAL_PADDING_VP,
  FLOATING_TITLE_BAR_OFFSET,
  ROOT_TITLE_BAR_CONTENT_HEIGHT,
  PULL_REFRESH_PULL_DOWN_RATIO,
  PULL_REFRESH_TRIGGER_OFFSET_VP,
  pullDownRefreshPlaceholder
} from './AppPageChrome';
import { pasteboard } from '@kit.BasicServicesKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Want } from '@kit.AbilityKit';
import { motion } from '@kit.MultimodalAwarenessKit';
import { SegmentButton, SegmentButtonOptions, curves } from '@kit.ArkUI';
import { contentLinkDestination } from './NotificationLinkResolver';
import {
  AppDestination,
  AppDestinationName
} from 'core';
import {
  AnswerDoubleTapAction,
  answerDoubleTapActionLabel,
  AnswerEndorsementDisplay,
  AppPreferencesStore,
  AuthorBadge,
  BlockedFeedHistoryGateway,
  BlockingRuleGateway,
  ChannelContentItem,
  CollectionRepository,
  CollectionSummary,
  CommentContentKind,
  CommentRepository,
  ContentDetailKind,
  ContentRepository,
  ContentVoteState,
  feedItemIdentity,
  FeedCardStyle,
  FabPosition,
  FollowMutationResult,
  FollowRepository,
  LoginSessionGateway,
  LinkCardMetaRepository,
  OpenedContentStore,
  QuestionAnswerFeedRepository,
  QuestionAnswerSortOrder,
  QuestionTopicSummary,
  ReadHistoryUploadRepository,
  readerPositionKey,
  SessionStatus,
  VoteRepository,
  SegmentReactionRepository,
  SegmentInfoParagraph,
  SegmentInfoMeta,
  SegmentInfoMark,
  effectiveSegmentMeta,
  HOT_COMMENT_PREVIEW_DEFAULT,
  AnswerSwitchStyle,
  Answer,
  Article,
  ArticleExportSource,
  exportSourceFromAnswer,
  exportSourceFromArticle,
  DEFAULT_THEME_COLOR,
  onThemeColor,
  themeColorContainerColor
} from 'data';
import { ReaderBlockKind } from 'reader';
import {
  BlockingActionContext,
  BlockingActionController,
  BlockingActionViewState,
  BlockingUserCandidate
} from './BlockingActionState';
import {
  QuestionAnswersController,
  QuestionAnswersPhase,
  QuestionAnswersViewState
} from './QuestionAnswersState';
import {
  ContentDetailController,
  ContentDetailPhase,
  ContentDetailViewState,
  acceptsContentDocumentEvent,
  LoadedContentDetail,
  OpenedRecordPhase
} from './ContentDetailState';
import {
  ContentVoteController,
  ContentVoteViewState,
  FollowController,
  FollowViewState
} from './ContentInteractionState';
import { CollectionDialogComponent } from './CollectionDialogComponent';
import { mergeSameRangeMarks } from './ContentAnnotations';
import { NativeContentDocument } from './NativeContentDocument';
import { stageVideoPlaybackContext } from './VideoPlaybackHandoff';
import { stageAnswerEditSeed } from './AnswerEditSeedStore';
import { getAbilityContext } from '../entryability/AbilityContextHolder';
import { createSystemShareService } from '../platform/SystemShareService';
import { setStatusBarHidden } from '../platform/SystemBars';
import { performConfirmHaptic } from '../platform/HapticFeedback';
import { ShareOutcome, SharePayloadKind, ShareTextPayload } from '../platform/ShareContracts';
import { hdsMaterial } from '@kit.UIDesignKit';
import { GlassCapsule } from './components/MaterialCanvas';
import { ReadingPlayerCapsule } from './components/ReadingPlayerCapsule';
import { hasReadingSession, isReadingItem, startReadingFrom, stopReading } from './ReadingPlayerRuntime';
import {
  feedReadingItem,
  loadNextPageForReading,
  ReadingContentKind,
  ReadingQueueItem,
  recordReadingSourceOpen
} from './ReadingQueue';
import { accumulateAnswerBoundaryDrag, accumulateAnswerSwitchDrag } from './AnswerSwitchGesture';
import { readerBottomInsetVp, readerCompactActions } from './ReaderViewportLayout';
import { SegmentPill } from './components/SegmentPill';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { adaptiveOverlayWidth, isWideOverlayContainer, ADAPTIVE_OVERLAY_TASK_MAX_WIDTH_VP, ADAPTIVE_OVERLAY_MENU_WIDTH_VP } from '../common/style/AdaptiveOverlayLayout';
import { ArticleExportService } from '../platform/ArticleExportService';
import { ExportDeliveryOutcome } from '../platform/ExportFileDelivery';
import { ArticleExportSheet } from './ArticleExportSheet';

let answerPaneSequence: number = 0;

interface AnswerPaneViewport {
  offset: number;
  atTop: boolean;
  atBottom: boolean;
  prepared: boolean;
}

@Component
struct ContentDetailPage {
  kind: ContentDetailKind = ContentDetailKind.QUESTION;
  contentId: string = '';
  @State private activeContentId: string = '';
  @State @Watch('syncAnswerRefreshIndicator') private refreshingAnswers: boolean = false;
  @State private navigatorBusy: boolean = false;
  @State private navigatorRevision: number = 0;
  /** 回答页过滑切换：纵向模式沿 Y 轴、横向模式沿 X 轴平移。 */
  @State private answerOverscrollOffset: number = 0;
  /** 无相邻回答时的边界阻力位移（独立于切答过滑，不触发候选与提交）。 */
  @State private answerBoundaryOffset: number = 0;
  /** 回答页可视宽度（vp）：横向相邻回答从左右整页之外随手势滑入。 */
  @State @Watch('onAnswerViewportWidthChanged') private answerViewportWidthVp: number = 0;
  /** 回答页可视高度（vp）：纵向相邻回答从上下整页之外随手势滑入。 */
  @State private answerViewportHeightVp: number = 0;
  /** 正文是否贴在列表底边（NativeContentDocument 回推）。 */
  @State private contentAtBottom: boolean = false;
  /** 正文是否贴在列表顶边（NativeContentDocument 回推）。 */
  @State private contentAtTop: boolean = true;
  /** overscroll 原始拖动累计量（阻尼换算前）。 */
  private overscrollRawDrag: number = 0;
  /** 边界反馈原始拖动累计量与边界方向（-1 下一答，1 上一答，0 未激活）。 */
  private boundaryRawDrag: number = 0;
  private boundaryDirection: number = 0;
  private readonly answerPaneScope: number = ++answerPaneSequence;
  @State private answerPanes: LoadedContentDetail[] = [];
  /** 已挂载邻答正文：-1 上一答、1 下一答（渲染集合由 answerPaneLayout 统一装配）。 */
  private readonly answerNeighborPanes: Map<number, LoadedContentDetail> = new Map();
  private readonly answerPaneLayout: AnswerPaneLayout = new AnswerPaneLayout();
  @State private answerPaneRevision: number = 0;
  @State private answerSwitchWaiting: boolean = false;
  /** 进行中的切答方向：等待提示按方向显示"上一答/下一答"。 */
  @State private answerSwitchWaitDirection: number = 0;
  private answerSwitchWaitTimer: number = -1;
  private readonly answerPanePreparation: AnswerPanePreparation = new AnswerPanePreparation();
  private readonly answerPaneViewports: Map<string, AnswerPaneViewport> = new Map();
  private readonly answerTitleGeometry: AnswerTitleGeometry = new AnswerTitleGeometry();
  /** 正文存在选区（长按建词/拖选扩展中）：过滑 pan 让位，防止拖选位移被误判为切换。 */
  private bodyTextSelectionActive: boolean = false;
  @StorageProp('resolvedThemeColor') @Watch('onResolvedThemeColorChanged') private resolvedThemeColor: string =
    DEFAULT_THEME_COLOR;
  /** 上一次 pan 手势 offsetY（换算单帧 delta）。 */
  private overscrollPanPrevY: number = 0;
  /** 悬浮"下一个回答"按钮拖动偏移（相对右下角默认位，负值向左/向上、正值向下），松手后水平吸附到较近一侧页边。 */
  @State private answerFabOffsetX: number = 0;
  @State private answerFabOffsetY: number = 0;
  /** 上一次按钮拖动 pan 手势 offset（换算单帧 delta）。 */
  private answerFabPanPrevX: number = 0;
  private answerFabPanPrevY: number = 0;
  /** 悬浮按钮拖动进行中：冻结正文过滑手势（同指不得同时驱动按钮与预览卡）。 */
  private answerFabDragging: boolean = false;
  /** 悬浮按钮实测宽度（vp）与所在悬浮层尺寸（vp）：拖动越界钳制用。 */
  private answerFabWidthVp: number = 0;
  private answerFabOverlayWidthVp: number = 0;
  private answerFabOverlayHeightVp: number = 0;
  /** 悬浮按钮位置持久化（对齐上游 SkipNext FAB：拖放位跨问题回答页/应用重启保持）：
   * 吸附后写 `<fabSkipAnswer>-x/y`，新实例恢复后首渲染即落位。
   * 对齐上游 DraggableRefreshButton 的 positionReady 门控：位置未就绪不渲染按钮，
   * 避免"默认位闪到设定位"。 */
  private answerFabPositionLoaded: boolean = false;
  @State private answerFabPositionReady: boolean = false;
  private answerFabPositionApplied: boolean = false;
  private savedAnswerFabPosition?: FabPosition = undefined;
  private answerFabPreferences?: AppPreferencesStore = undefined;
  /** 底部操作栏实测高度（vp）：悬浮按钮下拖下限 = 默认底距 - 栏高 - 间隔。 */
  private bottomActionLeftArea: Area | undefined = undefined;
  private bottomActionRightArea: Area | undefined = undefined;
  /** 朗读胶囊所在行的布局区域，与操作胶囊区域一起算出两侧缩进，让胶囊外缘与下方操作胶囊对齐。 */
  private readingCapsuleRowArea: Area | undefined = undefined;
  @State private readingCapsuleInsetStartVp: number = -1;
  @State private readingCapsuleInsetEndVp: number = -1;
  @State private bottomActionBarHeightVp: number = 0;
  @StorageProp('systemFontSizeScale') @Watch('onSystemFontSizeScaleChanged') private systemFontSizeScale: number = 1;
  @StorageProp('readerActiveRouteKey') @Watch('onReaderOwnerChanged') private readerVisibleOwner: string = '';
  @StorageProp('loginFeedReloadTick') @Watch('onLoginChanged') private loginTick: number = 0;
  /** 全屏图片查看器：正文/评论图点击后经 AppStorage 广播，在页面根 Stack 叠层渲染
   *（正文列表惰性树与模态覆盖层树内均无法可靠驱动状态更新，见 NativeContentDocument 注释）。 */
  @StorageProp('imagePreviewUrl') @Watch('onImagePreviewChanged') private imagePreviewUrl: string = '';
  @State private authenticated: boolean = false;
  private answerNavigator?: QuestionAnswerNavigator;
  private answerPrefetcher?: AnswerDetailPrefetcher;
  private answerSwitchEpoch: number = 0;
  private answerViewportWaiter?: (ready: boolean) => void;
  private answerViewportTimer: number = -1;
  private sessionReloadPending: boolean = false;
  private answerQuestionId: string = '';
  private readonly answerDataSource: QuestionAnswerDataSource = new QuestionAnswerDataSource();
  /** 问题页回答瀑布流列数（宽屏）：由页宽/字号驱动，呈现层经阅读器 documentFlow 段消费。 */
  @State private answerColumns: number = 1;
  private indicator?: FeedPullDownIndicatorHost = undefined;
  private questionScrolled: boolean = false;
  /** 回答页顶栏折叠：问题标题已滚出视口（经 AppStorage 驱动 HDS 标题栏折叠态）。 */
  @State private answerQuestionScrolled: boolean = false;
  @State private answerTitleMaterialVisible: boolean = false;
  /** 文章页顶栏折叠：文章标题已滚出视口（经 AppStorage 驱动 HDS 标题栏折叠态）。 */
  private articleTitleScrolled: boolean = false;
  /** 详情页滚动信息头中主标题实测高度（vp）：折叠阈值的动态基准；未测得前按单行估算。 */
  private contentTitleHeightVp: number = 0;
  private pageActive: boolean = false;
  repository: ContentRepository | undefined = undefined;
  answerPrefetchRepositoryFactory: () => ContentRepository | undefined = () => undefined;
  /** 推荐阅读卡片站内元数据仓库：赞同/评论计数与资源类型（正文 link-card 展示）。 */
  linkCardMetaRepository: LinkCardMetaRepository | undefined = undefined;
  openedContentStore: OpenedContentStore | undefined = undefined;
  /** 阅读历史上云仓库（对齐上游 addReadHistory；未配置或游客态时不上报）。 */
  historyUploader: ReadHistoryUploadRepository | undefined = undefined;
  rules: BlockingRuleGateway | undefined = undefined;
  history: BlockedFeedHistoryGateway | undefined = undefined;
  voteRepository: VoteRepository | undefined = undefined;
  /** 他人划线点赞/取消点赞仓库（对接知乎 segment_reaction 接口）。 */
  segmentReactionRepository: SegmentReactionRepository | undefined = undefined;
  followRepository: FollowRepository | undefined = undefined;
  collectionRepository: CollectionRepository | undefined = undefined;
  commentRepository: CommentRepository | undefined = undefined;
  session: LoginSessionGateway | undefined = undefined;
  navigate: (destination: AppDestination) => void = (_destination: AppDestination): void => {
  };
  questionAnswerFeedFactory: () => QuestionAnswerFeedRepository | undefined = () => undefined;
  onBack: () => void = (): void => {
  };
  @State private phase: ContentDetailPhase = ContentDetailPhase.IDLE;
  @State private exportSheetShown: boolean = false;
  @State private exportSheetBusy: boolean = false;
  @State private activeExportSource: ArticleExportSource | undefined = undefined;
  private readonly articleExportService: ArticleExportService = new ArticleExportService();
  @State private content: LoadedContentDetail | undefined = undefined;
  @State private errorMessage: string = '';
  @State private requiresLogin: boolean = false;
  @State private openedRecordPhase: OpenedRecordPhase = OpenedRecordPhase.NOT_CONFIGURED;
  @State private pendingUserBlock?: BlockingUserCandidate = undefined;
  @State private keywordBlockVisible: boolean = false;
  @State private keywordBlockInput: string = '';
  @State private blockingMessage: string = '';
  @State private blockingBusy: boolean = false;
  @State private voteState: ContentVoteState = ContentVoteState.NEUTRAL;
  @State private voteupCount: number = 0;
  @State private thanked: boolean = false;
  @State private thanksCount: number = 0;
  @State private following: boolean = false;
  @State private followerCount: number = 0;
  @State private interactionPending: boolean = false;
  @State private interactionErrorMessage: string = '';
  @State private interactionRequiresLogin: boolean = false;
  @State private favoriteDialogShown: boolean = false;
  @State private favoriteFormShown: boolean = false;
  @State private favoriteDraftDirty: boolean = false;
  /** 详情收藏态：任一收藏夹含此内容即已收藏（对齐上游 ArticleViewModel.isFavorited），驱动右下角书签图标 */
  @State private contentFavorited: boolean = false;
  private favoriteStateContentId: string = '';
  private favoriteStateEpoch: number = 0;
  @State private hotCommentState: HotCommentViewState = {
    answerId: '', phase: HotCommentPhase.IDLE, comments: []
  };
  private hotCommentController?: HotCommentController;
  /** 回答底部独立评论框的发送状态（与完整评论页互不影响）。 */
  @State private hotCommentSubmitting: boolean = false;
  private hotCommentSubmitRepository?: CommentRepository;
  hotCommentRepositoryFactory: () => CommentRepository | undefined = () => undefined;
  /** 详情页双击正文动作（对齐上游 answerDoubleTapAction）：AppStorage 广播跨页同步
   * （详情页 Ask 面板与设置页改动互见），默认询问并记住。 */
  @StorageProp('answerDoubleTapAction') private answerDoubleTapAction: AnswerDoubleTapAction =
    AnswerDoubleTapAction.ASK;
  @StorageProp('titleAutoHide') @Watch('onTitleAutoHideChanged') private titleAutoHide: boolean = false;
  /** 问题标题并入顶栏（外观设置）：开启后回答页正文信息头不再重复展示问题标题，
   *  首屏即由顶栏承载（两行，过长省略），滚动后折叠为单行 + 答主。 */
  @StorageProp('questionInTitleBar') @Watch('onAnswerTitleLayoutChanged') private questionInTitleBar: boolean = false;
  @StorageProp('autoHideArticleBottomBar') private autoHideArticleBottomBar: boolean = false;
  @StorageProp('buttonSkipAnswer') private buttonSkipAnswer: boolean = true;
  @StorageProp('autoHideSkipAnswerButton') private autoHideSkipAnswerButton: boolean = true;
  /** 回答页底部热评卡片开关：关闭后不拉取也不渲染。 */
  @StorageProp('showHotComments') @Watch('onHotCommentsChanged') private showHotComments: boolean = true;
  /** 回答底部热评条数：变更时就地重取（不改动正文）。 */
  @StorageProp('hotCommentPreviewCount') @Watch('onHotCommentCountChanged')
  private hotCommentPreviewCount: number = HOT_COMMENT_PREVIEW_DEFAULT;
  /** 操作跟随智感握姿（设置页广播）：开启后跳转按钮与收藏/评论/更多胶囊吸附握持侧。 */
  @StorageProp('gripFollowActions') @Watch('onGripFollowActionsChanged') private gripFollowActions: boolean = false;
  /** 原生智感握姿能力（SystemCapability.MultimodalAwareness.Motion，握持手识别 API 20+）：
   * 不支持的机型设置开关自动隐藏，跟随逻辑不生效（默认关闭）。 */
  private readonly gripMotionSupported: boolean = canIUse('SystemCapability.MultimodalAwareness.Motion');
  private gripMotionSubscribed: boolean = false;
  /** 最近一次握持手状态：双手/未握持/未识别不改写，保持上一次判定；初始按右手（默认布局）。 */
  @State private holdingHand: motion.HoldingHandStatus = motion.HoldingHandStatus.RIGHT_HAND_HELD;
  @StorageProp('pinAnswerDate') private pinAnswerDate: boolean = false;
  @StorageProp('answerSwitchMode') private answerSwitchMode: string = 'vertical';
  @StorageProp('answerSwitchSensitivity') private answerSwitchSensitivity: number = 1;
  /** 整页切答动画样式：slide 位移跟手 / fade 淡入淡出 / stack 新页盖上。 */
  @StorageProp('answerSwitchStyle') private answerSwitchStyle: string = AnswerSwitchStyle.SLIDE;
  @StorageProp('fabOpacity') private fabOpacity: number = 100;
  @StorageProp('shareActionMode') private shareActionMode: string = 'ask';
  @StorageProp('readingPlayerTick') private readingPlayerTick: number = 0;
  @StorageProp('pageTurnSwitchAnswer') private pageTurnSwitchAnswer: boolean = true;
  @State private chromeHiddenByScroll: boolean = false;
  private lastContentScrollOffset: number = 0;
  /** 双击动作询问面板（Ask 动作）可见性。 */
  @State private doubleTapAskSheetShown: boolean = false;
  /** 划线面板本次打开的时刻：onWillDismiss 用它拦截双击第二击造成的闪关。 */
  private segmentSheetOpenedAt: number = 0;
  /** 问题页回答信息流（P1）：状态由 QuestionAnswersController 推送。 */
  @State private answersState: QuestionAnswersViewState = {
    phase: QuestionAnswersPhase.IDLE,
    items: [],
    loadingMore: false,
    canLoadMore: false,
    sortOrder: QuestionAnswerSortOrder.DEFAULT,
    errorMessage: '',
    requiresLogin: false
  };
  @State private answersSortIndexes: number[] = [0];
  private answersController?: QuestionAnswersController;
  /** P3-9-C：底部菜单弹窗可见性。 */
  @State private actionMenuShown: boolean = false;
  @State private actionMenuWidth: number = 400;
  /** 他人划线（segment_infos）：由服务端返回，按段落 pid 对齐渲染蓝色高亮。 */
  @State private segmentInfos: SegmentInfoParagraph[] = [];
  /** 划线点赞/评论面板可见性。 */
  @State private segmentSheetShown: boolean = false;
  /** 面板当前展示的划线段落 pid 与 mark 下标（用 pid 而非对象引用，避免乐观更新后引用失效）。 */
  @State private segmentSheetPid: string = '';
  @State private segmentSheetMarkIndex: number = -1;
  /** 划线点赞请求进行中（防重复点击）。 */
  @State private segmentLikeBusy: boolean = false;
  /** 沉浸式阅读仅收起页面 Chrome，不改变正文、互动或滚动状态。
   * 变化经 AppStorage 广播给 AppShell 隐藏/恢复 NavDestination 顶栏（对齐上游 topBar={}）。 */
  @State @Watch('onImmersiveReadingChanged') private immersiveReading: boolean = false;
  /** AppShell Back 拦截发出的"先退沉浸式"信号（跨页面信号必须走 AppStorage 广播）。 */
  @StorageProp('detailImmersiveExitTick') @Watch('onImmersiveExitSignal') private immersiveExitTick: number = 0;
  /** 状态栏高度（vp，EntryAbility 广播）：沉浸式隐藏顶栏后正文的顶部留空。 */
  @StorageProp('statusBarHeightVp') @Watch('syncAnswerTitle') private statusBarHeightVp: number = 0;
  /** 列表样式偏好：驱动问题页回答列表卡片/分割线表面与行距即时切换。 */
  @StorageProp('feedCardStyle') private feedCardStyle: string = FeedCardStyle.DIVIDER;
  /** 底部导航条（安全区）高度（vp）：整页级"下一答"预览卡的底部留白基准（对齐上游 systemBars 底边距）。 */
  @StorageProp('bottomRectHeight') private bottomRectHeightVp: number = 0;
  /** 设备支持沉浸材质：玻璃胶囊走 HDS 画布，否则回落组件模糊。 */
  private immersiveMaterialSupported: boolean = false;
  private controller?: ContentDetailController;
  private blockingAction?: BlockingActionController;
  private voteController?: ContentVoteController;
  private followController?: FollowController;

  aboutToAppear(): void {
    this.pageActive = true;
    if (this.activeContentId.length === 0) { this.activeContentId = this.contentId; }
    this.authenticated = this.session?.getState().status === SessionStatus.AUTHENTICATED;
    // 双击动作偏好全局生效，返回栈重显时也刷新（可能刚在设置页改过）。
    void this.restoreAnswerDoubleTapAction();
    // 同步沉浸式初始/保留态给 AppShell（返回栈重显时实例与状态均保留）。
    AppStorage.setOrCreate('detailImmersiveActive', this.immersiveReading);
    this.indicator = new FeedPullDownIndicatorHost(this.getUIContext(), 0);
    if (this.kind === ContentDetailKind.ANSWER && this.answerNavigator === undefined) {
      this.answerNavigator = takeQuestionAnswerNavigator(this.activeContentId);
    }
    this.answerNavigator?.resume();
    this.publishActiveAnswerDocument();
    this.ensureAnswerPrefetcher();
    // 恢复"下一个回答"悬浮按钮上次拖放位（仅回答页；aboutToAppear 重入只加载一次）。
    if (this.kind === ContentDetailKind.ANSWER && !this.answerFabPositionLoaded) {
      this.loadAnswerFabPosition();
    }
    // 订阅系统智感握姿（握持手识别）：能力不支持时静默跳过（设置开关已隐藏）。
    this.subscribeHoldingHand();
    try {
      this.immersiveMaterialSupported =
        hdsMaterial.getSystemMaterialTypes().includes(hdsMaterial.MaterialType.IMMERSIVE);
    } catch (_error) {
      this.immersiveMaterialSupported = false;
    }
    // P3-7：返回栈重显（页面实例与状态保留）时 aboutToAppear 可能再次触发；
    // 控制器仍存活时直接复用，避免重建控制器并重载正文导致滚动位置丢失。
    if (this.controller !== undefined) {
      this.controller.activate();
      this.answersController?.activate();
      this.ensureAnswers();
      if (this.sessionReloadPending || this.phase === ContentDetailPhase.LOADING) {
        this.sessionReloadPending = false;
        void this.controller.load(this.kind, this.activeContentId);
      } else if (this.content !== undefined) {
        this.refreshHotComments(this.content);
      }
      return;
    }
    const repository = this.repository;
    if (repository === undefined) {
      this.phase = ContentDetailPhase.ERROR;
      this.errorMessage = '内容数据源未配置';
      return;
    }
    this.controller = new ContentDetailController(
      repository,
      this.openedContentStore,
      (state: ContentDetailViewState): void => this.applyState(state),
      this.historyUploader
    );
    this.controller.activate();
    this.controller.load(this.kind, this.activeContentId);
    this.createBlockingAction();
    this.ensureAnswers();
  }

  private ensureAnswers(): void {
    if (!this.pageActive || this.kind !== ContentDetailKind.QUESTION || !this.authenticated) { return; }
    if (this.answersController === undefined) {
      const repository = this.questionAnswerFeedFactory();
      if (repository === undefined) { return; }
      this.answersSortIndexes = [0];
      this.answersController = new QuestionAnswersController(repository, this.activeContentId,
        (state: QuestionAnswersViewState): void => {
          this.answersState = state;
          this.answerDataSource.replace(state.items);
          this.syncAnswerRowLayout();
        });
    }
    this.answersController.activate();
  }

  private onLoginChanged(): void {
    this.resetHotComments();
    this.invalidateAnswerSwitch();
    this.sessionReloadPending = true;
    this.favoriteStateEpoch += 1;
    this.favoriteStateContentId = '';
    this.contentFavorited = false;
    this.answerNavigator?.dispose();
    this.answerNavigator = undefined;
    this.voteController?.deactivate();
    this.voteController = undefined;
    this.authenticated = this.session?.getState().status === SessionStatus.AUTHENTICATED;
    if (!this.pageActive || (this.kind === ContentDetailKind.ANSWER && !this.answerPageVisible())) { return; }
    this.answersController?.deactivate();
    this.answersController = undefined;
    this.answerDataSource.replace([]);
    this.ensureAnswers();
    this.followController?.deactivate();
    this.followController = undefined;
    this.sessionReloadPending = false;
    void this.controller?.load(this.kind, this.activeContentId);
  }

  aboutToDisappear(): void {
    this.resetHotComments();
    this.invalidateAnswerSwitch();
    this.answerPrefetcher?.dispose();
    this.answerPrefetcher = undefined;
    this.favoriteStateEpoch += 1;
    this.pageActive = false;
    this.bottomActionLeftArea = undefined;
    this.bottomActionRightArea = undefined;
    if (this.content?.kind === ContentDetailKind.ANSWER &&
      AppStorage.get<string>('readerActiveAnswerDocument') === this.answerDocumentKey(this.content)) {
      AppStorage.setOrCreate('readerActiveAnswerDocument', '');
    }
    this.unsubscribeHoldingHand();
    this.indicator?.dispose();
    this.indicator = undefined;
    this.answersController?.deactivate();
    this.controller?.deactivate();
    this.voteController?.deactivate();
    this.followController?.deactivate();
    this.voteController = undefined;
    this.followController = undefined;
    this.answerNavigator?.pause();
    this.resetAnswerOverscroll(false);
    this.contentAtBottom = false;
    this.pendingUserBlock = undefined;
    this.keywordBlockVisible = false;
    this.keywordBlockInput = '';
    this.immersiveReading = false;
    AppStorage.setOrCreate('detailImmersiveActive', false);
    AppStorage.setOrCreate('detailTitleHiddenByScroll', false);
    AppStorage.setOrCreate('imagePreviewUrl', '');
    // 对齐上游 LeaveImmersiveModeCleanup：页面销毁时确保状态栏恢复。
    setStatusBarHidden(false);
  }

  /** 点击他人划线高亮：打开点赞/评论面板（仅当该划线带元信息）。 */
  private openSegmentSheet(paragraph: SegmentInfoParagraph, markIndex: number): void {
    const mark = paragraph.marks[markIndex];
    if (mark === undefined || effectiveSegmentMeta(mark) === undefined) {
      return;
    }
    this.segmentSheetPid = paragraph.pid;
    this.segmentSheetMarkIndex = markIndex;
    this.segmentSheetOpenedAt = Date.now();
    this.segmentSheetShown = true;
    // 小窗出现后再预热这一段段评（只热当前段），并插到预加载队列最前。
    const contentType: string = this.kind === ContentDetailKind.ARTICLE ? 'article' : 'answer';
    preloadService().prefetchSegmentComments(paragraph, markIndex, contentType, this.activeContentId);
  }

  /** 划线面板打开后极短时间内的交互式关闭一律拦截：双击划线句的第二击会落在
   * 刚弹出的面板遮罩上（约 200ms 后），不拦截会把面板"点开又点关"闪现一次。
   * 窗口仅 400ms，正常点遮罩/下拉关闭（面板已打开一段时间）不受影响。 */
  private guardSegmentSheetDismiss(action: DismissSheetAction): void {
    if (Date.now() - this.segmentSheetOpenedAt < 400) {
      return;
    }
    action.dismiss();
  }

  /** 当前面板展示划线的元信息（从最新 segmentInfos 实时读取，避免乐观更新后引用失效）。 */
  private currentSegmentMeta(): SegmentInfoMeta | undefined {
    const paragraph = this.segmentInfos.find((p: SegmentInfoParagraph): boolean => p.pid === this.segmentSheetPid);
    if (paragraph === undefined) {
      return undefined;
    }
    const mark = paragraph.marks[this.segmentSheetMarkIndex];
    return mark === undefined ? undefined : effectiveSegmentMeta(mark);
  }

  /** 当前面板展示划线的引用文本。 */
  private currentSegmentQuote(): string {
    const paragraph = this.segmentInfos.find((p: SegmentInfoParagraph): boolean => p.pid === this.segmentSheetPid);
    if (paragraph === undefined) {
      return '';
    }
    const mark = paragraph.marks[this.segmentSheetMarkIndex];
    if (mark === undefined) {
      return '';
    }
    const start = Math.max(0, Math.min(paragraph.text.length, mark.startIndex));
    const end = Math.max(0, Math.min(paragraph.text.length, mark.endIndex));
    return end > start ? paragraph.text.substring(start, end) : '';
  }

  /** 乐观更新某条划线的元信息（点赞数/是否已赞）。 */
  private applySegmentMeta(pid: string, markIndex: number, meta: SegmentInfoMeta): void {
    const next: Array<SegmentInfoParagraph> = [];
    this.segmentInfos.forEach((p: SegmentInfoParagraph): void => {
      if (p.pid !== pid) {
        next.push(p);
        return;
      }
      const marks: Array<SegmentInfoMark> = [];
      p.marks.forEach((m: SegmentInfoMark, index: number): void => {
        if (index !== markIndex) {
          marks.push(m);
          return;
        }
        const updated: SegmentInfoMark = {
          startIndex: m.startIndex,
          endIndex: m.endIndex,
          segInfo: m.segInfo !== undefined ? meta : m.segInfo,
          masterSegInfo: m.masterSegInfo !== undefined ? meta : m.masterSegInfo
        };
        marks.push(updated);
      });
      next.push({ pid: p.pid, text: p.text, marks: marks });
    });
    this.segmentInfos = next;
  }

  /**
   * 切换划线点赞（乐观更新 + 真实请求，失败回滚）。
   * 结构约束（曾导致"全功能失效"的坑）：翻转 `segmentLikeBusy` 与回滚必须无条件执行，
   * 收尾走 `finally`；失败分支里任何可能抛错的动作（toast 可能抛 BusinessError）都要自带
   * try 兜底——否则一次异常就会让 busy 永久为 true，后续点赞/取消全被守卫挡掉且毫无反馈。
   */
  private async onSegmentLike(): Promise<void> {
    if (this.segmentLikeBusy || this.segmentReactionRepository === undefined ||
      this.session === undefined || this.segmentSheetMarkIndex < 0) {
      return;
    }
    if (this.kind !== ContentDetailKind.ANSWER && this.kind !== ContentDetailKind.ARTICLE) {
      return;
    }
    const pid = this.segmentSheetPid;
    const markIndex = this.segmentSheetMarkIndex;
    const paragraph = this.segmentInfos.find((p: SegmentInfoParagraph): boolean => p.pid === pid);
    if (paragraph === undefined) {
      return;
    }
    const mark = paragraph.marks[markIndex];
    const before = mark === undefined ? undefined : effectiveSegmentMeta(mark);
    if (before === undefined) {
      return;
    }
    const contentType: 'answer' | 'article' = this.kind === ContentDetailKind.ANSWER ? 'answer' : 'article';
    // 乐观更新：先翻转点赞态与计数，失败再回滚。
    const optimistic: SegmentInfoMeta = {
      segIds: before.segIds,
      isLike: !before.isLike,
      likeCount: before.isLike ? Math.max(0, before.likeCount - 1) : before.likeCount + 1,
      commentCount: before.commentCount,
      myCommentCount: before.myCommentCount,
      isSpan: before.isSpan
    };
    this.segmentLikeBusy = true;
    try {
      this.applySegmentMeta(pid, markIndex, optimistic);
      const result = await this.segmentReactionRepository.toggleSegmentLike(contentType, this.activeContentId, paragraph, markIndex);
      this.applySegmentMeta(pid, markIndex, result);
    } catch (error) {
      hilog.warn(0xD001, 'SegmentReaction', 'toggle failed content=%{public}s like=%{public}s message=%{public}s',
        this.activeContentId, `${before.isLike}`,
        error instanceof Error ? error.message : `${error}`);
      this.applySegmentMeta(pid, markIndex, before);
      this.notifySegmentLikeFailure();
    } finally {
      this.segmentLikeBusy = false;
    }
  }

  /** 失败提示：toast 自身抛错（BusinessError 401/100001）不得影响点赞态回滚与 busy 释放。 */
  private notifySegmentLikeFailure(): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: '操作失败，请稍后重试' });
    } catch (error) {
      hilog.warn(0xD001, 'SegmentReaction', 'toast failed message=%{public}s',
        error instanceof Error ? error.message : `${error}`);
    }
  }

  /** 从详情内容提取他人划线（问题页无 segment_infos）。 */
  private extractSegmentInfos(content: LoadedContentDetail | undefined): SegmentInfoParagraph[] {
    if (content === undefined || content.kind === ContentDetailKind.QUESTION) {
      return [];
    }
    const value = content.value as Answer | Article;
    return mergeSameRangeMarks(value.segmentInfos ?? []);
  }

  /** 复制划线片段到系统剪贴板（面板复制按钮与长按引用文本共用）。 */
  private copySegmentQuote(): void {
    const quote = this.currentSegmentQuote();
    if (quote.length === 0) {
      return;
    }
    const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, quote);
    pasteboard.getSystemPasteboard().setData(pasteData).then((): void => {
      this.getUIContext().getPromptAction().showToast({ message: '已复制划线内容' });
    }).catch((): void => {
      this.getUIContext().getPromptAction().showToast({ message: '复制失败' });
    });
  }

  /**
   * 他人划线点赞/评论/复制操作面板。
   * 版式对齐上游段评弹层：小字标题"划线片段" + 放大并加引号的划线原文 + 胶囊化互动按钮，
   * 按钮统一使用 HarmonyOS 原生符号图标（点赞/评论带计数，复制为纯图标按钮）。
   * 互动胶囊用 SegmentPill 组件（@Prop 承接状态）而非带参 @Builder：@Builder 参数按值传入，
   * 已挂载节点不会随 @State 变化重新求值，点赞成功后胶囊会停在旧状态不刷新。
   */
  @Builder
  private segmentActionSheet() {
    Column({ space: $r('app.float.spacing_medium') }) {
      Text('划线片段')
        .id('segment_sheet_title')
        .fontSize($r('app.float.segment_sheet_title_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .width('100%')
      Text(`“${this.currentSegmentQuote()}”`)
        .id('segment_sheet_quote')
        .fontSize($r('app.float.segment_quote_font_size'))
        .lineHeight($r('app.float.segment_quote_line_height'))
        .fontColor($r('app.color.primary_text'))
        .copyOption(CopyOptions.LocalDevice)
        .width('100%')
      if (this.currentSegmentMeta() !== undefined) {
        Row({ space: $r('app.float.spacing_small') }) {
          // 点赞胶囊：状态开关——未赞为中性胶囊，已赞整块切主题色（对齐上游段评点赞态）。
          SegmentPill({
            icon: this.currentSegmentMeta()!.isLike
              ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'),
            count: `${this.currentSegmentMeta()!.likeCount}`,
            active: this.currentSegmentMeta()!.isLike,
            iconAccent: false,
            testId: 'segment_sheet_like',
            label: this.currentSegmentMeta()!.isLike ? '取消点赞该划线' : '点赞该划线',
            onTap: (): void => { void this.onSegmentLike(); }
          })

          // 评论胶囊：导航入口而非状态开关——底色与点赞同源，只让图标取强调色做区分。
          SegmentPill({
            icon: $r('sys.symbol.text_bubble_left_2'),
            count: `${this.currentSegmentMeta()!.commentCount}`,
            active: false,
            iconAccent: true,
            testId: 'segment_sheet_comment',
            label: '查看该划线的评论',
            onTap: (): void => {
              this.segmentSheetShown = false;
              this.openSegmentComments();
            }
          })

          // 复制：纯图标按钮（无胶囊底），使用鸿蒙原生复制符号。
          Button({ type: ButtonType.Normal, stateEffect: true }) {
            SymbolGlyph($r('sys.symbol.doc_filled_on_doc'))
              .fontSize(20)
              .fontColor([$r('app.color.secondary_text')])
          }
          .id('segment_sheet_copy')
          .width($r('app.float.segment_action_button_height'))
          .height($r('app.float.segment_action_button_height'))
          .padding(0)
          .backgroundColor(Color.Transparent)
          .accessibilityText('复制划线内容')
          .onClick((): void => { this.copySegmentQuote(); })
        }
        .width('100%')
      }
    }
    .id('segment_action_sheet')
    .width('100%')
    .padding({ top: 16, bottom: 24, left: 20, right: 20 })
  }

  private onImmersiveReadingChanged(): void {
    AppStorage.setOrCreate('detailImmersiveActive', this.immersiveReading);
    // 真全屏：沉浸中隐藏状态栏（对齐上游 WindowInsetsController.hide(statusBars)）。
    setStatusBarHidden(this.immersiveReading);
    this.onAnswerTitleLayoutChanged();
  }

  /** 全屏图片查看器打开时同步隐藏状态栏（对齐沉浸阅读的真全屏处理），关闭时恢复。 */
  private onImagePreviewChanged(): void {
    setStatusBarHidden(this.immersiveReading || this.imagePreviewUrl.length > 0);
  }

  private onImmersiveExitSignal(): void {
    if (this.immersiveReading) {
      this.immersiveReading = false;
    }
  }

  private async refreshQuestion(): Promise<void> {
    this.invalidateAnswerSwitch();
    this.refreshingAnswers = true;
    this.followController?.deactivate();
    this.followController = undefined;
    try {
      await Promise.all([this.controller?.load(this.kind, this.activeContentId) ?? Promise.resolve(),
        this.answersController?.refresh() ?? Promise.resolve()]);
    } finally { this.refreshingAnswers = false; }
  }

  /** 圆圈只在间隙展开时绘制（ArkUI 收起头部后不裁剪自定义内容），程序化刷新不走 onStateChange。 */
  private syncAnswerRefreshIndicator(): void {
    this.indicator?.setRefreshing(this.refreshingAnswers);
  }

  private createBlockingAction(): void {
    const rules = this.rules;
    const history = this.history;
    if (rules === undefined || history === undefined) {
      return;
    }
    this.blockingAction = new BlockingActionController(rules, history, (state: BlockingActionViewState): void => {
      this.blockingMessage = state.message;
      this.blockingBusy = state.busy;
    });
  }

  @Builder
  private answerTitleBlurMask() {
    Column()
      .width('100%')
      .height('100%')
      .linearGradient({
        direction: GradientDirection.Bottom,
        colors: [['#FFFFFFFF', 0],
          ['#FFFFFFFF', this.contentTopInsetVp() / (this.contentTopInsetVp() + 40)],
          ['#00FFFFFF', 1]]
      })
      .blendMode(BlendMode.DST_IN, BlendApplyType.OFFSCREEN)
      .hitTestBehavior(HitTestMode.None)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        // 页面页头（返回 + 标题）由 AppShell 的 HDS 标题栏 stackBuilder 承载。
        if (this.phase === ContentDetailPhase.LOADING || this.phase === ContentDetailPhase.IDLE) {
          this.statusPanel('正在加载内容…', false)
        } else if (this.phase === ContentDetailPhase.ERROR) {
          this.statusPanel(this.errorMessage, true)
        } else if (this.kind === ContentDetailKind.ANSWER) {
          Stack() {
            ForEach(this.answerPanes, (item: LoadedContentDetail): void => {
              Stack() { this.loadedContent(item) }
                .width('100%').height('100%')
                .backgroundColor($r('app.color.page_background'))
                .opacity(this.answerPaneOpacity(item))
                .zIndex(this.isDisplayedContent(item) ? 1 : 0)
                .translate(this.answerPaneTranslate(item))
                .scale({ x: this.answerPaneScale(item), y: this.answerPaneScale(item) })
                .hitTestBehavior(this.isDisplayedContent(item) ? HitTestMode.Default : HitTestMode.None)
                .enabled(this.isDisplayedContent(item))
                .accessibilityLevel(this.isDisplayedContent(item) ? 'auto' : 'no-hide-descendants')
            }, (item: LoadedContentDetail): string => this.answerDocumentKey(item))
          }.width('100%').layoutWeight(1)
        } else {
          // 问题和文章仍按内容实例键挂载。：回答切换命中正文缓存时 LOADING→READY 在同一帧内完成，
          // 加载态分支不会渲染，而 NativeContentDocument 的 html 与信息头/尾部 @BuilderParam
          // 都是普通成员，复用实例不会随父组件更新，表现为顶栏作者已切换、正文仍是上一答。
          // ForEach 必须直接挂在 build() 的状态树上（数据源引用 this.content），键变化才会
          // 真正销毁重建正文；放进 if 分支的 @Builder 里则不会被 this.content 驱动。
          ForEach(this.content === undefined ? [] : [this.content], (item: LoadedContentDetail): void => {
            Column() {
              // P3-9-B：顶栏作为占位（非覆盖），正文在其下方。
              // 回答/文章页信息头（标题/作者/时间）随正文滚动（对齐上游折叠顶栏），无固定信息条。
              Column() {
                if (this.kind === ContentDetailKind.QUESTION) {
                  this.questionDocument(item)
                } else {
                  this.loadedContent(item)
                }
              }
              .layoutWeight(1)
              .width('100%')
            }
            .width('100%')
            .layoutWeight(1)
          }, (item: LoadedContentDetail): string =>
            `${item.kind}_${item.value.id}_${item.loadGeneration}`)
        }
      }
      .id(`content_${this.kind}_detail_page`)
      .width('100%')
      .height('100%')
      // 覆盖式顶栏：视口不再为悬浮顶栏让位（padding 0），正文由 List 的
      // contentStartOffset 内缩让位——未滚动时正文仍从顶栏下方开始，滚动后正文穿过
      // 玻璃顶栏（占位式布局下列表视口被顶栏截断，正文永远到不了顶栏后面，无透光观感）。
      // 沉浸阅读隐藏顶栏后仅保留状态栏高度（对齐上游 topBar={}）。
      .padding({ top: this.immersiveReading ? Math.max(this.statusBarHeightVp, 0) : 0 })
      .backgroundColor($r('app.color.page_background'))

      // API 23 用实际背景采样模糊 + 30% 主题底兜底，HDS 仅绘制标题/返回键。
      // 遮罩只作用于装饰层，下沿 40vp 渐隐；不参与正文让位、过滑平移或手势命中。
      if (this.kind === ContentDetailKind.ANSWER && this.answerTitleMaterialVisible &&
        !HarmonyOSCapabilities.supportsImmersiveTitleBarStyle() && !this.immersiveReading &&
        !(this.titleAutoHide && this.chromeHiddenByScroll) && this.imagePreviewUrl.length === 0) {
        Column()
          .id('answer_title_fallback_blur')
          .width('100%')
          .height(this.contentTopInsetVp() + 40)
          .backgroundEffect({ radius: 24, saturation: 1, brightness: 1,
            color: $r('app.color.answer_title_fallback_background') })
          .overlay(this.answerTitleBlurMask())
          .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
      }

      // 正文未就绪时只展示明确等待区；不会用摘要伪装目标全文。
      // 提示贴在两页接缝一侧（上一答贴下缘、下一答贴上缘），只露出窄条时也不会落到屏外。
      if (this.kind === ContentDetailKind.ANSWER && this.phase === ContentDetailPhase.READY &&
        this.answerOverscrollOffset !== 0 && !this.answerDragCandidateReady()) {
        Stack({ alignContent: this.answerSwitchHintAlignment() }) {
          this.answerCandidateLoading(this.answerDragDirection())
        }
          .width('100%').height('100%')
          .translate(this.answerSwitchPageTranslate(this.answerSwitchHintOffset()))
          .hitTestBehavior(HitTestMode.None)
      }
      if (this.answerSwitchWaiting) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.resolvedThemeColor)
          Text(this.answerSwitchWaitText()).fontColor($r('app.color.secondary_text'))
        }
        .id('answer_switch_waiting')
        .padding(12).borderRadius(12)
        .backgroundColor($r('app.color.surface_background'))
        .align(Alignment.Center)
        .hitTestBehavior(HitTestMode.None)
      }

      // 只有可见胶囊阻止点击穿透；胶囊间隙和系统手势区不再铺设透明阻挡层。
      // 底部操作栏：全屏悬浮层单实例承载（正文从下方穿透直至物理底边）。
      // 切勿在布局流内再渲染第二份——两份会完全重叠绘制（06a2ab90 修复的错乱根源）。
      // 仅保留这份真实操作栏；候选不绘制或接管投票/收藏/分享。
      if (!this.immersiveReading && (!this.autoHideArticleBottomBar || !this.chromeHiddenByScroll) &&
        this.content !== undefined &&
        this.phase === ContentDetailPhase.READY) {
        Stack({ alignContent: Alignment.Bottom }) {
          this.bottomActionBar()
        }
        .width('100%')
        .height('100%')
        .onTouchIntercept((event: TouchEvent): HitTestMode => this.bottomActionHitTest(event))
        .hitTestBehavior(this.kind === ContentDetailKind.ANSWER && this.answerOverscrollOffset !== 0
          ? HitTestMode.None : HitTestMode.Transparent)
        .enabled(this.kind !== ContentDetailKind.ANSWER || (!this.navigatorBusy && this.answerOverscrollOffset === 0))
      }

      // 悬浮"下一个回答"按钮（对齐上游 SkipNext FAB）：右下角、底部操作栏上方，可拖动避让正文；
      // 底部"下一答"预览卡展开时隐藏，避免盖住预览卡。
      // 贴底时不回显（对齐上游 showSkipButton = !autoHideSkipAnswerButton || isScrollingUp || isAtTop：
      // 贴底既非上滑也非贴顶，自动隐藏开启时保持隐藏，避免盖住刚回显的底部操作栏）。
      // isAtTop 对应 contentAtTop：短回答一屏装下时 List 布局即触发 onReachEnd（contentAtBottom=true），
      // 但按上游 isAtTop 语义必须仍显示 FAB，否则碰到短回答按钮就消失且不再回来。
      if (this.kind === ContentDetailKind.ANSWER && this.buttonSkipAnswer && !this.immersiveReading &&
        this.answerFabPositionReady &&
        (!this.autoHideSkipAnswerButton ||
          (!this.chromeHiddenByScroll && (!this.contentAtBottom || this.contentAtTop))) &&
        this.content !== undefined && this.phase === ContentDetailPhase.READY &&
        this.answerOverscrollOffset >= 0 && this.navigatorHasNext()) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          this.answerNextFloatingButton()
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .onAreaChange((_oldArea: Area, newArea: Area): void => {
          const width = Number(newArea.width);
          const height = Number(newArea.height);
          if (width > 0 && Math.abs(width - this.answerFabOverlayWidthVp) > 1) {
            this.answerFabOverlayWidthVp = width;
          }
          if (height > 0 && Math.abs(height - this.answerFabOverlayHeightVp) > 1) {
            this.answerFabOverlayHeightVp = height;
          }
          // 持久化位置恢复依赖悬浮层实测尺寸（越界钳制），尺寸首次就绪时补试一次。
          this.applySavedAnswerFabPosition();
        })
      }

      if (this.pendingUserBlock !== undefined) {
        this.userBlockDialog()
      }
      if (this.keywordBlockVisible) {
        this.keywordBlockDialog()
      }
      Column()
        .bindSheet(this.doubleTapAskSheetShown, this.doubleTapAskSheet(), {
          preferType: SheetType.CENTER,
          height: SheetSize.FIT_CONTENT,
          dragBar: false,
          showClose: false,
          maskColor: '#66000000',
          backgroundColor: $r('app.color.surface_background'),
          onDisappear: (): void => {
            if (this.doubleTapAskSheetShown) {
              this.doubleTapAskSheetShown = false;
            }
          }
        })
      Column()
        .bindSheet(this.segmentSheetShown, this.segmentActionSheet(), {
          preferType: SheetType.CENTER,
          height: SheetSize.FIT_CONTENT,
          dragBar: false,
          showClose: false,
          maskColor: '#66000000',
          backgroundColor: $r('app.color.surface_background'),
          onWillDismiss: (action: DismissSheetAction): void => this.guardSegmentSheetDismiss(action),
          onDisappear: (): void => {
            if (this.segmentSheetShown) {
              this.segmentSheetShown = false;
              this.segmentSheetPid = '';
              this.segmentSheetMarkIndex = -1;
            }
          }
        })
      Column()
        .bindSheet(this.exportSheetShown && this.activeExportSource !== undefined, this.articleExportSheetBuilder(), {
          preferType: isWideOverlayContainer(this.answerViewportWidthVp) ? SheetType.CENTER : SheetType.BOTTOM,
          width: isWideOverlayContainer(this.answerViewportWidthVp)
            ? adaptiveOverlayWidth(this.answerViewportWidthVp, ADAPTIVE_OVERLAY_TASK_MAX_WIDTH_VP) : '100%',
          height: SheetSize.FIT_CONTENT,
          dragBar: !isWideOverlayContainer(this.answerViewportWidthVp),
          showClose: false,
          maskColor: '#99000000',
          backgroundColor: $r('app.color.surface_background'),
          onWillDismiss: (action: DismissSheetAction): void => {
            if (this.exportSheetBusy) {
              return;
            }
            action.dismiss();
          },
          onDisappear: (): void => {
            if (this.exportSheetShown) {
              this.exportSheetShown = false;
            }
            this.exportSheetBusy = false;
            this.activeExportSource = undefined;
          }
        })
      // 全屏图片查看器叠层：置于根 Stack 最后一个子节点，盖住正文/底部操作栏；
      // 标题栏由 AppShell 监听同一 AppStorage 键隐藏（hideTitleBar）。
      if (this.imagePreviewUrl.length > 0) {
        Stack({ alignContent: Alignment.Center }) {
          ContentImagePreview({
            url: this.imagePreviewUrl,
            onClose: (): void => {
              AppStorage.setOrCreate('imagePreviewUrl', '');
            }
          })
        }
        .id('image_preview_overlay')
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      const width = Number(newArea.width);
      const height = Number(newArea.height);
      if (width >= 0 && Math.abs(width - this.answerViewportWidthVp) > 1) {
        this.answerViewportWidthVp = width;
      }
      if (height >= 0 && Math.abs(height - this.answerViewportHeightVp) > 1) {
        this.answerViewportHeightVp = height;
      }
      if (width > 0 && height > 0) { this.finishAnswerViewportWait(true); }
    })
  }

  @Builder
  private favoriteDialog() {
    CollectionDialogComponent({
      contentType: this.kind === ContentDetailKind.ARTICLE ? 'article' : 'answer',
      contentId: this.activeContentId,
      repository: this.collectionRepository,
      session: this.session,
      navigate: this.navigate,
      onDismiss: (): void => {
        this.favoriteDialogShown = false;
      },
      onFormModeChanged: (editing: boolean): void => { this.favoriteFormShown = editing; },
      onDraftDirtyChanged: (dirty: boolean): void => {
        this.favoriteDraftDirty = dirty;
      },
      onFavoriteStateChange: (favorited: boolean): void => {
        this.contentFavorited = favorited;
      }
    })
  }

  /** 拉取详情收藏态（对齐上游 ArticleViewModel.loadCollections）；失败静默——
   * 收藏夹弹窗打开时会取消共享仓库的在途请求，图标保持当前态即可。 */
  private refreshContentFavoriteState(): void {
    const epoch = ++this.favoriteStateEpoch;
    const repository = this.collectionRepository;
    const session = this.session;
    if (repository === undefined || session === undefined ||
      session.getState().status !== SessionStatus.AUTHENTICATED ||
      this.kind === ContentDetailKind.QUESTION) {
      this.contentFavorited = false;
      return;
    }
    const contentType = this.kind === ContentDetailKind.ARTICLE ? 'article' : 'answer';
    const contentId = this.activeContentId;
    this.favoriteStateContentId = contentId;
    repository.getContentCollections(contentType, contentId)
      .then((collections: Array<CollectionSummary>): void => {
        if (!this.pageActive || epoch !== this.favoriteStateEpoch || this.favoriteStateContentId !== contentId) {
          return;
        }
        this.contentFavorited =
          collections.some((collection: CollectionSummary): boolean => collection.isFavorited);
      })
      .catch((_error: Object): void => {
      });
  }

  private resetHotComments(): void {
    this.hotCommentController?.reset();
  }

  private onHotCommentsChanged(): void {
    if (this.content !== undefined) { this.refreshHotComments(this.content); }
    else { this.resetHotComments(); }
  }

  private onHotCommentCountChanged(): void {
    if (this.content !== undefined && this.isDisplayedContent(this.content)) {
      this.refreshHotComments(this.content, true);
    }
  }

  /**
   * 回答底部独立评论框：写一条根评论；成功后作废该正文的评论预取并原地重取热评，
   * 让新评论立刻出现在热评区，不必等下一次进入正文。
   */
  private async submitHotComment(content: LoadedContentDetail, text: string): Promise<string> {
    const session = this.session;
    if (session === undefined || session.getState().status !== SessionStatus.AUTHENTICATED) {
      return COMMENT_LOGIN_REQUIRED_MESSAGE;
    }
    const repository = this.hotCommentSubmitRepository ?? this.hotCommentRepositoryFactory();
    if (repository === undefined) {
      return '评论暂不可用，请稍后重试';
    }
    this.hotCommentSubmitRepository = repository;
    this.hotCommentSubmitting = true;
    const commentKind: CommentContentKind = this.commentContentKind();
    try {
      await repository.submitComment({
        contentType: commentKind,
        contentId: content.value.id,
        content: text
      });
      this.refreshHotComments(content, true);
      return '';
    } catch (error) {
      return commentActionError(error, '评论发送失败，请重试');
    } finally {
      this.hotCommentSubmitting = false;
    }
  }

  /** 正文类型 → 评论内容类型：三个枚举值同名同值，直接按 kind 映射避免两处判断漂移。 */
  private commentContentKind(): CommentContentKind {
    if (this.kind === ContentDetailKind.ARTICLE) {
      return CommentContentKind.ARTICLE;
    }
    if (this.kind === ContentDetailKind.QUESTION) {
      return CommentContentKind.QUESTION;
    }
    return CommentContentKind.ANSWER;
  }

  /** 正文可见文档才发起热评请求；候选及离屏页既不请求，也不接纳迟到数据。 */
  private refreshHotComments(content: LoadedContentDetail, force: boolean = false): void {
    if (content.kind !== ContentDetailKind.ANSWER || !this.showHotComments) {
      this.resetHotComments();
      return;
    }
    if (!this.isDisplayedContent(content)) { return; }
    if (this.hotCommentController === undefined) {
      this.hotCommentController = new HotCommentController(this.hotCommentRepositoryFactory,
        (state: HotCommentViewState): void => { this.hotCommentState = state; });
    }
    const session = this.session?.getState();
    const accountKey = JSON.stringify([session?.status ?? 'guest', session?.profile?.id ?? '', this.loginTick]);
    void this.hotCommentController.load(content.value.id, this.answerDocumentKey(content), accountKey, force,
      this.hotCommentPreviewCount);
  }

  @Builder
  private statusPanel(message: string, retry: boolean) {
    Column({ space: $r('app.float.spacing_medium') }) {
      if (!retry) {
        LoadingProgress()
          .id(`content_${this.kind}_detail_loading_progress`)
          .width(40)
          .height(40)
          .color(this.resolvedThemeColor)
      }
      Text(message)
        .id(`content_${this.kind}_detail_status`)
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .textAlign(TextAlign.Center)
        .width('100%')
      if (retry) {
        if (this.requiresLogin) {
          Button('去登录')
            .backgroundColor(this.resolvedThemeColor)
            .fontColor(onThemeColor(this.resolvedThemeColor))
            .id(`content_${this.kind}_detail_login`)
            .onClick((): void => {
              this.navigate({ name: AppDestinationName.LOGIN });
            })
        } else {
          Button('重新加载')
            .backgroundColor(this.resolvedThemeColor)
            .fontColor(onThemeColor(this.resolvedThemeColor))
            .id(`content_${this.kind}_detail_retry`)
            .onClick((): void => {
              this.controller?.load(this.kind, this.activeContentId);
            })
        }
      }
    }
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .width('100%')
    .layoutWeight(1)
    .padding($r('app.float.page_padding'))
  }

  @Builder
  private loadedContent(content: LoadedContentDetail) {
    Stack({ alignContent: Alignment.Bottom }) {
      // 过滑预览卡已提升至根 Stack 整页级叠层（见 build()），此处仅承载随 overscroll 平移的主内容。

      // 上层：主内容，跟随 overscroll 偏移平移。
      Column() {
        // 回答/文章页：信息头（标题/作者/时间）入列随正文滚动（对齐上游折叠顶栏），
        // 身份区下缘离开有效视口后，经 AppStorage 接管问题与作者摘要。
        NativeContentDocument({
          html: contentHtml(content),
          emptyMessage: contentEmptyMessage(content),
          linkCardMetaRepository: this.linkCardMetaRepository,
          disableEdgeSpring: this.kind === ContentDetailKind.ANSWER,
          readingLayout: true,
          scrollBindingKey: content.kind === ContentDetailKind.ARTICLE
            ? destinationScrollKey(AppDestinationName.ARTICLE, content.value.id) : '',
          positionKey: readerPositionKey(content.kind, content.value.id),
          positionOwnerKey: readerPositionKey(this.kind, this.contentId),
          answerDocumentKey: content.kind === ContentDetailKind.ANSWER ? this.answerDocumentKey(content) : '',
          candidatePane: content.kind === ContentDetailKind.ANSWER && !this.isDisplayedContent(content),
          onDocumentPrepared: (): void => { this.onAnswerDocumentPrepared(content); },
          onViewportPrepared: (ready: boolean): void => { this.onAnswerViewportPrepared(content, ready); },
          topInsetVp: this.contentTopInsetVp(),
          bottomInsetVp: readerBottomInsetVp(this.bottomActionBarHeightVp, this.immersiveReading),
          onVideoOpen: (videoId: string): void => { if (this.isDisplayedContent(content)) { this.openVideo(videoId); } },
          onLinkClick: (url: string): void => { if (this.isDisplayedContent(content)) { this.openContentLink(url); } },
          // 文段上双击由正文 Text 的 onTouch 自行识别（见 DoubleTapDetector）；
          // 此回调与下方父容器手势共同覆盖整个正文区域，onContentDoubleTap 内部幂等。
          onBodyDoubleTap: (): void => { if (this.isDisplayedContent(content)) { this.onContentDoubleTap(); } },
          documentHeader: (): void => { this.contentHeader(content) },
          // 回答/文章日期紧接正文（不得与热评同处一个 ListItem：多子组件会被热评卡片覆盖）。
          documentBodyFooter: (): void => { this.contentDateFooter(content) },
          documentFooter: (): void => { this.answerFooter(content) },
          onScrollOffset: (offset: number): void => {
            // 按正文实例过滤旧 List 的残余事件；新正文 READY 时可能仍在写阅读记录，
            // 不能用 navigatorBusy 丢弃其初始滚动/边界通知。
            this.trackAnswerPaneViewport(content, offset);
            if (!this.isDisplayedContent(content)) { return; }
            this.updateChromeHiddenByScroll(offset);
            if (this.kind === ContentDetailKind.ANSWER) {
              this.updateAnswerTitleScrolled(content, offset);
            } else {
              this.updateArticleTitleScrolled(content, offset);
            }
          },
          onBottomEdgeChange: (atBottom: boolean): void => {
            this.trackAnswerPaneEdges(content, false, atBottom);
            if (!this.isDisplayedContent(content)) { return; }
            this.contentAtBottom = atBottom;
            // 贴底回显上下栏（对齐上游 ArticleTopBarState/ArticleBottomBarState 的
            // distanceFromBottom < heightPx 分支：拉到底/翻页到底时两栏强制回显）。
            this.revealChromeAtBottom(atBottom);
          },
          onTopEdgeChange: (atTop: boolean): void => {
            this.trackAnswerPaneEdges(content, true, atTop);
            if (!this.isDisplayedContent(content)) { return; }
            this.contentAtTop = atTop;
          },
          onPageTurnPastStart: (): void => {
            if (this.isDisplayedContent(content) && this.pageTurnSwitchAnswer && this.kind === ContentDetailKind.ANSWER) void this.moveAnswer(-1);
          },
          onPageTurnPastEnd: (): void => {
            if (this.pageTurnSwitchAnswer && this.kind === ContentDetailKind.ANSWER) void this.moveAnswer(1);
          },
          segmentInfos: this.isDisplayedContent(content) ? this.segmentInfos : this.extractSegmentInfos(content),
          onSegmentClick: (paragraph: SegmentInfoParagraph, markIndex: number): void => {
            if (this.isDisplayedContent(content)) { this.openSegmentSheet(paragraph, markIndex); }
          },
          onBodySelectionActive: (active: boolean): void => {
            if (this.isDisplayedContent(content)) { this.bodyTextSelectionActive = active; }
          }
        })
          .layoutWeight(1)
      }
      .width('100%')
      .height('100%')

    }
    .width('100%')
    .height('100%')
    .clip(true)
    // 并行手势：与正文 List 滚动同时识别，贴边后的继续滑动量由本容器转为 overscroll
    // （List 的 edgeEffect 已在回答页关闭，不会自身回弹）。
    .parallelGesture(
      PanGesture({ fingers: 1, direction: this.answerSwitchMode === 'horizontal'
        ? PanDirection.Horizontal : PanDirection.Vertical })
        .onActionStart((event: GestureEvent): void => {
          if (!this.isDisplayedContent(content) || this.navigatorBusy) { return; }
          this.resetAnswerBoundaryDrag(false);
          this.overscrollPanPrevY = this.answerSwitchMode === 'horizontal' ? event.offsetX : event.offsetY;
          // 起手只预取已知相邻答，不推进索引或写阅读记录。
          if (this.answerSwitchMode === 'horizontal') {
            this.prefetchNeighborAnswers();
          }
        })
        .onActionUpdate((event: GestureEvent): void => {
          if (this.isDisplayedContent(content)) { this.onAnswerOverscrollPanUpdate(event); }
        })
        .onActionEnd((): void => {
          if (this.isDisplayedContent(content)) { this.onAnswerOverscrollPanEnd(); }
        })
        // 手势被系统打断（手势仲裁让位/弹层抢占）时不回调 onActionEnd：偏移会卡在
        // 拖动中间值，横向模式负偏移会连带隐藏"下一个回答"FAB——取消即弹簧回位。
        .onActionCancel((): void => {
          if (this.isDisplayedContent(content)) { this.cancelAnswerOverscrollPan(); }
        })
      )
    // 双击正文赞同一键：父容器手势只覆盖 Text 之外的正文空白（段落间隙/图文周围）；
    // 开启选词的 Text 会吞掉手势系统事件，文段上的双击由正文 Text onTouch 自行识别
    // （DoubleTapDetector → onBodyDoubleTap）。图片/链接等可点区域不触发（子组件优先）。
    .gesture(
      TapGesture({ count: 2 })
        .onAction((): void => {
          if (this.isDisplayedContent(content)) { this.onContentDoubleTap(); }
        })
    )
  }

  @Builder
  private answerCandidateLoading(direction: number) {
    Column({ space: 8 }) {
      LoadingProgress().width(24).height(24).color(this.resolvedThemeColor)
      Text(direction < 0 ? '正在准备上一答…' : '正在准备下一答…').fontColor($r('app.color.secondary_text'))
    }
    .id('answer_candidate_loading')
    .width('100%')
    .padding({ top: 32, bottom: 32 })
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.page_background'))
  }

  @Builder
  private answerNextFloatingButton() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      SymbolGlyph($r('sys.symbol.forward_end_fill'))
        .fontSize(22)
        .fontColor([onThemeColor(this.resolvedThemeColor)])
    }
    .id('answer_next_floating')
    .width(44)
    .height(44)
    .padding(0)
    .backgroundColor(this.resolvedThemeColor)
    .shadow({ radius: 12, color: '#33000000', offsetY: 4 })
    .opacity(Math.min(100, Math.max(10, this.fabOpacity)) / 100)
    .margin({
      // 对齐上游 DraggableRefreshButton 默认位：右缘贴屏幕边、按钮顶边在屏幕底边上方 250vp
      //（BottomEnd 锚定下 bottom = 250 - 按钮高 44）。
      right: 0,
      bottom: 206
    })
    .offset({ x: this.answerFabOffsetX, y: this.answerFabOffsetY })
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      const width = Number(newArea.width);
      if (width > 0 && Math.abs(width - this.answerFabWidthVp) > 1) {
        this.answerFabWidthVp = width;
      }
      // 恢复依赖悬浮层与按钮两组实测尺寸；两回调触发顺序不保证，
      // 任一就绪都补试一次（apply 内部有幂等与就绪门控）。
      this.applySavedAnswerFabPosition();
    })
    .enabled(!this.navigatorBusy)
    .accessibilityText('下一个回答')
    .gesture(
      PanGesture({ fingers: 1 })
        .onActionStart((event: GestureEvent): void => {
          this.answerFabPanPrevX = event.offsetX;
          this.answerFabPanPrevY = event.offsetY;
          this.answerFabDragging = true;
        })
        .onActionUpdate((event: GestureEvent): void => {
          this.onAnswerFabPanUpdate(event);
        })
        .onActionEnd((): void => {
          this.answerFabPanPrevX = 0;
          this.answerFabPanPrevY = 0;
          this.answerFabDragging = false;
          this.snapAnswerFabToEdge();
        })
        .onActionCancel((): void => {
          this.answerFabPanPrevX = 0;
          this.answerFabPanPrevY = 0;
          this.answerFabDragging = false;
          this.snapAnswerFabToEdge();
        })
    )
    .onClick((): void => {
      // 按钮切换与滑动手势共用同一套整页翻页过渡。
      void this.commitAnswerSwitch(false);
    })
  }

  /** 悬浮"下一个回答"按钮拖动：累计偏移并钳制在页面可视域内
   * （左/上不越过页边距与页头区，右不越过默认位，下不越过底部操作栏上沿——再低会压住赞同栏）。 */
  private onAnswerFabPanUpdate(event: GestureEvent): void {
    const deltaX = event.offsetX - this.answerFabPanPrevX;
    const deltaY = event.offsetY - this.answerFabPanPrevY;
    this.answerFabPanPrevX = event.offsetX;
    this.answerFabPanPrevY = event.offsetY;
    if (deltaX === 0 && deltaY === 0) {
      return;
    }
    this.answerFabOffsetX = Math.min(0, Math.max(this.answerFabMinX(), this.answerFabOffsetX + deltaX));
    this.answerFabOffsetY = Math.min(this.answerFabMaxDownY(), Math.max(this.answerFabMinY(), this.answerFabOffsetY + deltaY));
  }

  /** 水平下限：按钮左缘贴 pagePadding（与 page_padding 12vp 一致）。 */
  private answerFabMinX(): number {
    return this.answerFabWidthVp + 12 - this.answerFabOverlayWidthVp;
  }

  /** 垂直下限：按钮顶边不得低于页头（返回 + 标题约 94vp）下沿。 */
  private answerFabMinY(): number {
    // 默认位底距 206vp（对齐上游初始位，见 answerNextFloatingButton 注释）。
    const defaultBottom = 206;
    return 94 + 12 + 44 + defaultBottom - this.answerFabOverlayHeightVp;
  }

  /** 垂直上限：下可拖到贴住底部操作栏上沿（栏高实测，兜底 48），再留 4vp 间隔。 */
  private answerFabMaxDownY(): number {
    const barHeight = this.bottomActionBarHeightVp > 0 ? this.bottomActionBarHeightVp : 48;
    return Math.max(0, 206 - barHeight - 4);
  }

  /** 松手吸附：水平贴向较近一侧页边（对齐上游 DraggableRefreshButton 松手贴边），带 300ms 动画；
   * 吸附结果持久化，跨问题回答页/应用重启保持拖放位。 */
  private snapAnswerFabToEdge(): void {
    if (this.answerFabOverlayWidthVp <= 0 || this.answerFabWidthVp <= 0) {
      return;
    }
    const target = this.answerFabSnapTargetX();
    if (Math.abs(target - this.answerFabOffsetX) >= 1) {
      this.getUIContext().animateTo({ duration: 300, curve: Curve.EaseOut }, (): void => {
        this.answerFabOffsetX = target;
      });
    }
    this.persistAnswerFabPosition(target);
  }

  /** 吸附目标：按钮中心过中线则吸左侧（左缘贴 pagePadding），否则回默认位（右缘贴屏）。 */
  private answerFabSnapTargetX(): number {
    const leftLimit = this.answerFabWidthVp + 12 - this.answerFabOverlayWidthVp;
    const center = this.answerFabOverlayWidthVp - this.answerFabWidthVp
      + this.answerFabOffsetX + this.answerFabWidthVp / 2;
    return center < this.answerFabOverlayWidthVp / 2 ? leftLimit : 0;
  }

  /** 左手握持判定：智感握姿未支持/未识别时按右手（默认布局，收藏/评论/更多胶囊在右侧）。 */
  private gripIsLeftHand(): boolean {
    return this.gripMotionSupported && this.holdingHand === motion.HoldingHandStatus.LEFT_HAND_HELD;
  }

  /** 底部胶囊换位过渡：结构分支切换会重挂载组件，用位移+淡入淡出的过渡模拟平移换位，
   * 弹簧曲线（慢响应）让互换柔和不生硬。slideVp 为进场起点相对终点的水平偏移，
   * 退场自动反向——两侧取相反符号即可让新旧胶囊沿同方向滑动。 */
  private gripSwapTransition(slideVp: number): TransitionEffect {
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ x: slideVp }))
      .animation({ curve: curves.springMotion(0.5, 0.85) });
  }

  /** 系统握持手回调（motion.on('holdingHandChanged')）：仅明确单手状态才更新判定。
   * 双手/未握持/未识别保持现状，避免按钮与胶囊来回跳动。 */
  private onHoldingHandChanged: Callback<motion.HoldingHandStatus> =
    (status: motion.HoldingHandStatus): void => {
      if (status !== motion.HoldingHandStatus.LEFT_HAND_HELD &&
        status !== motion.HoldingHandStatus.RIGHT_HAND_HELD) {
        return;
      }
      if (status === this.holdingHand) {
        return;
      }
      this.holdingHand = status;
      this.snapAnswerFabToHand();
    };

  /** 智感握姿开关切换：开启当下即按当前判定侧吸附跳转按钮（Y 轴不变）。 */
  private onGripFollowActionsChanged(): void {
    if (this.gripFollowActions) {
      this.snapAnswerFabToHand();
    }
  }

  /** 握持手变化/开关开启时吸附跳转按钮：保持 Y 轴不变，仅水平吸附到握持侧页边，
   * 带 300ms 动画并持久化拖放位；收藏/评论/更多胶囊的换位由 holdingHand 状态驱动渲染。 */
  private snapAnswerFabToHand(): void {
    if (!this.gripFollowActions || this.kind !== ContentDetailKind.ANSWER ||
      this.answerFabOverlayWidthVp <= 0 || this.answerFabWidthVp <= 0) {
      return;
    }
    const target = this.gripIsLeftHand() ? this.answerFabMinX() : 0;
    if (Math.abs(target - this.answerFabOffsetX) >= 1) {
      this.getUIContext().animateTo({ duration: 300, curve: Curve.EaseOut }, (): void => {
        this.answerFabOffsetX = target;
      });
    }
    this.persistAnswerFabPosition(target);
  }

  /** 订阅系统智感握姿。canIUse 已挡不支持机型；801（能力不存在）在 catch 中兜底降级。 */
  private subscribeHoldingHand(): void {
    if (!this.gripMotionSupported || this.gripMotionSubscribed) {
      return;
    }
    try {
      motion.on('holdingHandChanged', this.onHoldingHandChanged);
      this.gripMotionSubscribed = true;
    } catch (error) {
      const e = error as BusinessError;
      console.error(`subscribeHoldingHand failed, code=${e.code}`);
      this.gripMotionSubscribed = false;
    }
  }

  private unsubscribeHoldingHand(): void {
    if (!this.gripMotionSubscribed) {
      return;
    }
    try {
      motion.off('holdingHandChanged', this.onHoldingHandChanged);
    } catch (error) {
      const e = error as BusinessError;
      console.error(`unsubscribeHoldingHand failed, code=${e.code}`);
    }
    this.gripMotionSubscribed = false;
  }

  /** 加载持久化的悬浮按钮位置（键 fabSkipAnswer-x/y，与 DraggableRefreshButton 同库同口径）。
   * 读到位置直接写入偏移（钳制待悬浮层实测尺寸就绪后补），随后放行渲染——首帧即落位不闪。 */
  private loadAnswerFabPosition(): void {
    this.answerFabPositionLoaded = true;
    const context = getAbilityContext();
    if (context === undefined) {
      this.answerFabPositionReady = true;
      return;
    }
    this.answerFabPreferences = new AppPreferencesStore(context);
    void this.answerFabPreferences.loadFabPosition('fabSkipAnswer')
      .then((position: FabPosition | undefined): void => {
        if (position !== undefined) {
          this.savedAnswerFabPosition = position;
          this.answerFabOffsetX = position.x;
          this.answerFabOffsetY = position.y;
        }
        this.answerFabPositionReady = true;
        this.applySavedAnswerFabPosition();
      })
      .catch((_error: Object): void => {
        this.answerFabPositionReady = true;
      });
  }

  /** 悬浮层实测尺寸就绪后把恢复的位置钳制进当前可视域（仅一次；正常加载路径在渲染前已写入偏移）。 */
  private applySavedAnswerFabPosition(): void {
    if (this.answerFabPositionApplied || !this.answerFabPositionLoaded ||
      this.savedAnswerFabPosition === undefined) {
      return;
    }
    if (this.answerFabOverlayWidthVp <= 0 || this.answerFabOverlayHeightVp <= 0 ||
      this.answerFabWidthVp <= 0) {
      return;
    }
    this.answerFabPositionApplied = true;
    this.answerFabOffsetX = Math.min(0, Math.max(this.answerFabMinX(), this.savedAnswerFabPosition.x));
    this.answerFabOffsetY = Math.min(this.answerFabMaxDownY(),
      Math.max(this.answerFabMinY(), this.savedAnswerFabPosition.y));
  }

  /** 吸附结果写入偏好：保存偏移语义与运行时一致（相对右下默认位，x≤0 为向左）。 */
  private persistAnswerFabPosition(targetX: number): void {
    if (this.answerFabPreferences === undefined) {
      const context = getAbilityContext();
      if (context === undefined) {
        return;
      }
      this.answerFabPreferences = new AppPreferencesStore(context);
    }
    const position: FabPosition = { x: targetX, y: this.answerFabOffsetY };
    void this.answerFabPreferences.saveFabPosition('fabSkipAnswer', position)
      .catch((_error: Object): void => {});
  }

  private contentTopInsetVp(): number {
    return this.immersiveReading ? 0 : Math.max(FLOATING_TITLE_BAR_OFFSET,
      this.statusBarHeightVp + ROOT_TITLE_BAR_CONTENT_HEIGHT);
  }

  private onAnswerTitleLayoutChanged(): void {
    for (const pane of this.answerPanes) {
      const key = this.answerDocumentKey(pane);
      const wasReady = this.answerPanePreparation.ready(key);
      this.answerPanePreparation.viewportPrepared(key, this.answerPaneViewports.get(key)?.prepared === true &&
        this.answerTitleGeometry.measured(key, this.answerIdentityLayout()));
      if (wasReady !== this.answerPanePreparation.ready(key)) { this.answerPaneRevision += 1; }
    }
    this.syncAnswerTitle();
  }

  private answerIdentityLayout(): string {
    return this.immersiveReading ? 'immersive' : (this.questionInTitleBar ? 'persistent' : 'body');
  }

  private measureAnswerIdentity(content: LoadedContentDetail, area: Area): void {
    const key = this.answerDocumentKey(content);
    if (content.kind !== ContentDetailKind.ANSWER || !this.answerPanePreparation.has(key)) { return; }
    if (!this.answerTitleGeometry.measure(key, this.answerIdentityLayout(), Number(area.height))) { return; }
    if (this.answerPaneViewports.get(key)?.prepared && this.answerPanePreparation.viewportPrepared(key, true)) {
      this.answerPaneRevision += 1;
    }
    if (this.isDisplayedContent(content)) { this.syncAnswerTitle(); }
  }

  @Builder
  private contentIdentity(content: LoadedContentDetail) {
    Column({ space: $r('app.float.spacing_small') }) {
      // 主标题保留在正文信息头：回答页显示问题标题（随正文滚动、完整不截断），
      // 问题页显示问题标题，文章页显示文章标题，避免仅依赖通用路由标题。
      // 回答页开启"问题标题集成到顶栏"后标题改由 HDS 顶栏常驻，这里不再重复；
      // 未开启时标题可点击进入问题页（与顶栏折叠态标题一致）。
      if (contentContextTitle(content).length > 0 &&
        !(content.kind === ContentDetailKind.ANSWER && this.questionInTitleBar)) {
        Text(contentContextTitle(content))
          .id(`${content.kind}_detail_context_title`)
          .fontSize(content.kind === ContentDetailKind.ARTICLE
            ? $r('app.float.reader_title_font_size') : $r('app.float.heading_font_size'))
          .lineHeight(content.kind === ContentDetailKind.ARTICLE
            ? $r('app.float.reader_title_line_height') : 28)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.primary_text'))
          .copyOption(CopyOptions.LocalDevice)
          .accessibilityDescription(content.kind === ContentDetailKind.ANSWER ? '点击查看问题和全部回答' : '')
          .width('100%')
          // 标题到作者为 18vp（外层 space 10 + margin 8），作者内部仍保持紧凑。
          .margin({ bottom: content.kind !== ContentDetailKind.QUESTION &&
            contentAuthorName(content).length > 0 ? 8 : 0 })
          .onAreaChange((_oldArea: Area, newArea: Area): void => {
            const height = Number(newArea.height);
            if (this.isDisplayedContent(content) && height > 0 && Math.abs(height - this.contentTitleHeightVp) > 1) {
              this.contentTitleHeightVp = height;
            }
          })
          .onClick((): void => {
            if (this.isDisplayedContent(content) && content.kind === ContentDetailKind.ANSWER && content.value.questionId.length > 0) {
              this.navigate({ name: AppDestinationName.QUESTION, id: content.value.questionId });
            }
          })
      }

      // 回答/文章页作者信息随信息头滚动（对齐上游展开顶栏）：头像 + 名称 + 一句话简介。
      if (content.kind === ContentDetailKind.ANSWER || content.kind === ContentDetailKind.ARTICLE) {
        this.contentHeaderAuthorRow(content)
      }

    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .onAreaChange((_oldArea: Area, area: Area): void => { this.measureAnswerIdentity(content, area); })
  }

  @Builder
  private contentHeader(content: LoadedContentDetail) {
    if ((content.kind === ContentDetailKind.ANSWER || content.kind === ContentDetailKind.ARTICLE) &&
      this.immersiveReading) {
      // 沉浸式：收起问题标题/时间/统计等完整信息头，仅留窄作者行（对齐上游 isImmersiveMode 分支）。
      Column() { this.immersiveAuthorRow(content) }
        .width('100%')
        .onAreaChange((_oldArea: Area, area: Area): void => { this.measureAnswerIdentity(content, area); })
    } else {
      Column({ space: $r('app.float.spacing_small') }) {
        this.contentIdentity(content)

        // 时间与统计归为次要信息组，避免每个字段都占用一段组间留白。
        Column({ space: $r('app.float.spacing_xsmall') }) {
          // 编辑时间与发布不同才显示；继续尊重置顶日期设置。
          if ((this.pinAnswerDate || content.kind === ContentDetailKind.QUESTION) &&
            contentCreatedAtText(content).length > 0) {
            Text(contentCreatedAtText(content))
              .id(`content_header_${content.kind}_created_at`)
              .fontSize($r('app.float.caption_font_size'))
              .fontColor($r('app.color.secondary_text'))
              .width('100%')
          }
          if ((this.pinAnswerDate || content.kind === ContentDetailKind.QUESTION) &&
            contentUpdatedAtText(content).length > 0) {
            Text(contentUpdatedAtText(content))
              .id(`content_header_${content.kind}_updated_at`)
              .fontSize($r('app.float.caption_font_size'))
              .fontColor($r('app.color.secondary_text'))
              .width('100%')
          }

          if (content.kind === ContentDetailKind.QUESTION) {
            Flex({ wrap: FlexWrap.Wrap }) {
              this.questionStatItem($r('sys.symbol.eye'), `${content.value.visitCount ?? 0} 浏览`)
              // 动态计数直接由 Text 读取 @State，避免作为 @Builder 的值参数保留首次渲染快照。
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.heart'))
                  .fontSize(14)
                  .fontColor([$r('app.color.secondary_text')])
                Text(`${this.followController === undefined ? content.value.followerCount : this.followerCount} 关注`)
                  .id('question_detail_follower_count')
                  .fontSize($r('app.float.secondary_font_size'))
                  .fontColor($r('app.color.secondary_text'))
              }
              .alignItems(VerticalAlign.Center)
              .margin({ right: $r('app.float.spacing_medium'), bottom: 4 })
              this.questionStatItem($r('sys.symbol.message'), `${content.value.commentCount} 评论`)
            }
            .id('question_detail_statistics')
            .width('100%')
          } else {
            Text(this.displayedContentStatistics(content))
              .id(`${content.kind}_detail_statistics`)
              .fontSize($r('app.float.caption_font_size'))
              .fontColor($r('app.color.secondary_text'))
              .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // 文章话题胶囊流（对齐上游 ArticleScreen topics FlowRow：仅文章页在信息头展示，
        // 问题页话题在回答列表尾部 questionBodyFooter 中展示）。
        if (content.kind === ContentDetailKind.ARTICLE && (content.value.topics?.length ?? 0) > 0) {
          this.articleTopicsFlow(content.value.topics ?? [])
        }

        if (contentEndorsements(content).length > 0) {
          this.endorsementFlow(contentEndorsements(content))
        }

        // IP 属地不进信息头：上游仅在正文尾部（日期下方）右对齐显示，见 contentDateFooter。

        if (this.blockingMessage.length > 0) {
          Text(this.blockingMessage)
            .id(`${content.kind}_blocking_status`)
            .fontSize($r('app.float.secondary_font_size'))
            .fontColor($r('app.color.secondary_text'))
            .width('100%')
        }

        if (this.openedRecordPhase === OpenedRecordPhase.FAILED) {
          Text('本次打开记录未能保存，阅读不受影响')
            .id(`${content.kind}_opened_record_failed`)
            .fontSize($r('app.float.secondary_font_size'))
            .fontColor($r('app.color.secondary_text'))
            .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      // 问题页宽屏限宽：信息头（标题/统计浅底带）收窄到长文口径并随列表居中。
      .constraintSize({ maxWidth: content.kind === ContentDetailKind.QUESTION
        ? READER_TEXT_MAX_WIDTH_VP : '100%' })
      .padding({
        // 回答/文章页信息头在列表内滚动：左右与顶部留白由 List 统一提供，避免双重内边距。
        left: content.kind === ContentDetailKind.ANSWER || content.kind === ContentDetailKind.ARTICLE
          ? 0 : $r('app.float.page_padding'),
        right: content.kind === ContentDetailKind.ANSWER || content.kind === ContentDetailKind.ARTICLE
          ? 0 : $r('app.float.page_padding'),
        top: content.kind === ContentDetailKind.ANSWER || content.kind === ContentDetailKind.ARTICLE
          ? 0 : $r('app.float.spacing_medium'),
        // 回答/文章由正文列表补足到 24vp，避免信息头 padding 与 List.space 重复叠加。
        bottom: content.kind === ContentDetailKind.QUESTION ? $r('app.float.spacing_medium') : 0
      })
      .backgroundColor(content.kind === ContentDetailKind.QUESTION
        ? $r('app.color.surface_background') : Color.Transparent)
    }
  }

  @Builder
  private contentDateFooter(content: LoadedContentDetail) {
    // 对齐上游正文尾部：未钉住日期时显示发布/编辑时间，IP 属地（接口有值时）始终显示；
    // 整块右对齐灰色小字（上游 footer Column horizontalAlignment = End）。
    if (content.kind === ContentDetailKind.ANSWER || content.kind === ContentDetailKind.ARTICLE) {
      Column({ space: $r('app.float.spacing_xsmall') }) {
        if (!this.pinAnswerDate && contentCreatedAtText(content).length > 0) {
          Text(contentCreatedAtText(content))
            .id(`content_footer_${content.kind}_created_at`)
            .fontSize($r('app.float.caption_font_size'))
            .fontColor($r('app.color.secondary_text'))
        }
        if (!this.pinAnswerDate && contentUpdatedAtText(content).length > 0) {
          Text(contentUpdatedAtText(content))
            .id(`content_footer_${content.kind}_updated_at`)
            .fontSize($r('app.float.caption_font_size'))
            .fontColor($r('app.color.secondary_text'))
        }
        if (contentIpInfo(content).length > 0) {
          Text(`IP属地：${contentIpInfo(content)}`)
            .id(`${content.kind}_detail_ip`)
            .fontSize($r('app.float.caption_font_size'))
            .fontColor($r('app.color.secondary_text'))
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.End)
      .padding({ top: $r('app.float.spacing_medium') })
    }
  }

  /**
   * 正文页脚：回答页显示「热门评论」预览（日期已前移到正文页脚，避免与热评同层互相覆盖）。
   * 热评只对回答生效；没有可展示热评（无评论/评论都没赞/已折叠）时整块不渲染，
   * 不在正文末尾留一张只有「暂无热评」的空卡片。区块在文档末尾，隐藏不会推移上方正文。
   */
  @Builder
  private answerFooter(content: LoadedContentDetail) {
    if (content.kind === ContentDetailKind.ANSWER && this.isDisplayedContent(content) &&
      this.phase === ContentDetailPhase.READY) {
      // 必须是单一 Column：ListItem 里放多个兄弟组件会互相重叠（热评卡片会盖住评论框）。
      Column({ space: $r('app.float.spacing_medium') }) {
        // 热评区只在真正拿到热评时才出现（加载中/空/失败都不画框，避免先画再消失）。
        if (this.hotCommentState.answerId === content.value.id &&
          hotCommentSectionVisible(this.hotCommentState.phase)) {
          HotCommentSection({
            comments: this.hotCommentState.comments,
            totalCount: contentCommentCount(content),
            loading: false,
            failed: false,
            onOpenAll: (): void => {
              if (this.isDisplayedContent(content)) { this.openComments(); }
            },
            onImagePreview: (url: string): void => {
              if (this.isDisplayedContent(content)) { AppStorage.setOrCreate('imagePreviewUrl', url); }
            }
          })
        }
        AnswerCommentComposer({
          submitting: this.hotCommentSubmitting,
          onSubmit: (text: string): Promise<string> => {
            if (!this.isDisplayedContent(content)) { return Promise.resolve('当前正文已切换，请重试'); }
            return this.submitHotComment(content, text);
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
  }

  /** 沉浸式窄作者行（对齐上游 isImmersiveMode 分支）：24vp 头像 + 名称，点击进作者主页。 */
  @Builder
  private immersiveAuthorRow(content: LoadedContentDetail) {
    if (contentAuthorName(content).length > 0) {
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          Circle()
            .width(24)
            .height(24)
            .fill($r('app.color.control_background'))
          Text(contentAuthorName(content).substring(0, 1))
            .fontSize($r('app.float.caption_font_size'))
            .fontColor($r('app.color.secondary_text'))
          if (contentAuthorAvatarUrl(content).length > 0) {
            Image(contentAuthorAvatarUrl(content))
              .id(`${content.kind}_immersive_author_avatar`)
              .width(24)
              .height(24)
              .borderRadius(12)
              .objectFit(ImageFit.Cover)
          }
        }
          .width(24)
          .height(24)
          .clip(true)

        Text(contentAuthorName(content))
          .id(`${content.kind}_immersive_author_name`)
          .fontSize($r('app.float.body_font_size'))
          .fontColor($r('app.color.primary_text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .id(`${content.kind}_immersive_author_row`)
      .width('100%')
      .padding({ top: 8, bottom: 8 })
      .onClick((): void => {
        const author = content.value.author;
        if (author !== undefined && author.id.trim().length > 0) {
          const urlToken = author.urlToken ?? author.id;
          this.navigate({ name: AppDestinationName.PEOPLE, id: urlToken });
        }
      })
    }
  }

  /** 回答/文章页滚动信息头作者行（对齐上游展开顶栏 subtitle）：头像 + 名称 + 简介，点击进入用户主页。 */
  @Builder
  private contentHeaderAuthorRow(content: LoadedContentDetail) {
    if (contentAuthorName(content).length > 0) {
      Row({ space: $r('app.float.spacing_small') }) {
        Stack({ alignContent: Alignment.Center }) {
          Circle()
            .width(40)
            .height(40)
            .fill($r('app.color.control_background'))
          Text(contentAuthorName(content).substring(0, 1))
            .fontSize($r('app.float.body_font_size'))
            .fontColor($r('app.color.secondary_text'))
          if (contentAuthorAvatarUrl(content).length > 0) {
            Image(contentAuthorAvatarUrl(content))
              .id(`${content.kind}_detail_header_avatar`)
              .width(40)
              .height(40)
              .borderRadius(20)
              .objectFit(ImageFit.Cover)
          }
        }
          .width(40)
          .height(40)
          .clip(true)

        Column({ space: 2 }) {
          Row({ space: 4 }) {
            Text(contentAuthorName(content))
              .id(`${content.kind}_detail_header_author`)
              .fontSize($r('app.float.body_font_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.primary_text'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
            // 作者认证徽章（对齐上游 AuthorBadge：名称旁 18vp 图标）。
            if (contentAuthorBadge(content) !== undefined) {
              Image(contentAuthorBadge(content)?.iconUrl ?? '')
                .id(`${content.kind}_detail_header_author_badge`)
                .width(18)
                .height(18)
                .objectFit(ImageFit.Contain)
                .draggable(false)
                .flexShrink(0)
            }
          }
          .alignItems(VerticalAlign.Center)
          .width('100%')
          if (contentAuthorHeadline(content).length > 0) {
            Text(contentAuthorHeadline(content))
              .fontSize($r('app.float.caption_font_size'))
              .fontColor($r('app.color.secondary_text'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
      }
      .id(`${content.kind}_detail_header_author_row`)
      .width('100%')
      .onClick((): void => {
        const author = content.value.author;
        if (author !== undefined && author.id.trim().length > 0) {
          const urlToken = author.urlToken ?? author.id;
          this.navigate({ name: AppDestinationName.PEOPLE, id: urlToken });
        }
      })
    }
  }

  /** 只从已提交正文发布路由标题；候选测量保留在自己的 id + generation 下。 */
  private syncAnswerTitle(): void {
    const content = this.content;
    if (content?.kind !== ContentDetailKind.ANSWER || !this.isDisplayedContent(content)) { return; }
    const key = this.answerDocumentKey(content);
    const offset = this.answerPaneViewports.get(key)?.offset ?? 0;
    const state = this.answerTitleGeometry.resolve(key, this.answerIdentityLayout(), offset,
      this.contentTopInsetVp(), this.immersiveReading || (this.titleAutoHide && this.chromeHiddenByScroll)
        ? 0 : this.contentTopInsetVp(), this.questionInTitleBar, contentAuthorName(content).length > 0);
    this.answerQuestionScrolled = state.compact;
    this.answerTitleMaterialVisible = state.materialVisible;
    publishAnswerTitle({
      id: this.contentId,
      activeAnswerId: content.value.id,
      documentKey: key,
      questionId: content.value.questionId,
      questionTitle: contentContextTitle(content),
      authorName: contentAuthorName(content),
      authorAvatarUrl: contentAuthorAvatarUrl(content),
      authorBadgeIconUrl: contentAuthorBadge(content)?.iconUrl ?? '',
      scrolled: state.compact,
      authorVisible: state.authorVisible,
      materialVisible: state.materialVisible
    });
  }

  private updateAnswerTitleScrolled(content: LoadedContentDetail, offset: number): void {
    if (!this.isDisplayedContent(content)) { return; }
    this.trackAnswerPaneViewport(content, offset);
    this.syncAnswerTitle();
  }

  private onTitleAutoHideChanged(): void {
    if (!this.pageActive || this.readerVisibleOwner !== readerPositionKey(this.kind, this.contentId)) { return; }
    AppStorage.setOrCreate('detailTitleHiddenByScroll', this.titleAutoHide && this.chromeHiddenByScroll);
    this.syncAnswerTitle();
  }

  private updateChromeHiddenByScroll(offset: number): void {
    const delta = offset - this.lastContentScrollOffset;
    this.lastContentScrollOffset = offset;
    if (offset <= 2) {
      this.chromeHiddenByScroll = false;
    } else if (delta > 4) {
      this.chromeHiddenByScroll = true;
    } else if (delta < -4) {
      this.chromeHiddenByScroll = false;
    }
    AppStorage.setOrCreate('detailTitleHiddenByScroll', this.titleAutoHide && this.chromeHiddenByScroll);
  }

  /** 贴底回显：对齐上游 ArticleTopBarState/ArticleBottomBarState——距底不足一个栏高时
   * offset 强制归零（本页为二元显隐，用贴底布尔近似），无论滚动方向，拉到底即回显
   * 折叠标题栏与底部操作栏（"下一个回答"悬浮按钮除外，上游贴底时它保持隐藏）。 */
  private revealChromeAtBottom(atBottom: boolean): void {
    if (atBottom && this.chromeHiddenByScroll) {
      this.chromeHiddenByScroll = false;
      AppStorage.setOrCreate('detailTitleHiddenByScroll', this.titleAutoHide && this.chromeHiddenByScroll);
      this.syncAnswerTitle();
    }
  }

  /** 文章页顶栏折叠联动：信息头入列随正文滚动，滚过文章主标题（高度经 onAreaChange 实测，
   * 未测得前用 64vp 兜底）即折叠为顶栏"标题 + 作者"两行，滚回复原；经 AppStorage 广播给
   * HDS 标题栏（对齐回答页模式，通道键固定用路由 contentId，陈旧回调按内容 id 丢弃）。 */
  private updateArticleTitleScrolled(content: LoadedContentDetail, offset: number): void {
    if (content.kind !== ContentDetailKind.ARTICLE || content.value.id !== this.content?.value.id) {
      return;
    }
    const threshold = this.contentTitleHeightVp > 0 ? this.contentTitleHeightVp + 8 : 64;
    const scrolled = offset > threshold;
    if (scrolled !== this.articleTitleScrolled) {
      this.articleTitleScrolled = scrolled;
      this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseInOut }, (): void => {
        publishArticleTitle({
          id: this.contentId,
          title: contentContextTitle(content),
          authorName: contentAuthorName(content),
          authorAvatarUrl: contentAuthorAvatarUrl(content),
          authorBadgeIconUrl: contentAuthorBadge(content)?.iconUrl ?? '',
          scrolled: scrolled
        });
      });
    }
  }

  @Builder
  private questionDocument(content: LoadedContentDetail) {
    Refresh({
      refreshing: $$this.refreshingAnswers,
      builder: pullDownRefreshPlaceholder,
      refreshingContent: this.indicator?.view()
    }) {
      NativeContentDocument({
        html: contentHtml(content), emptyMessage: contentEmptyMessage(content), collapsible: true,
        scrollBindingKey: destinationScrollKey(AppDestinationName.QUESTION, content.value.id),
        linkCardMetaRepository: this.linkCardMetaRepository,
        // 宽屏：整页内容 1120vp 居中，长文（信息头/正文块/尾部操作）再限 720，
        // 回答列表经 documentFlow 段进 WaterFlow（高度不齐的多列瀑布流，与首页一致）。
        contentMaxWidthVp: WIDE_CONTENT_MAX_WIDTH_VP,
        bodyMaxWidthVp: READER_TEXT_MAX_WIDTH_VP,
        topInsetVp: this.contentTopInsetVp(),
        bottomInsetVp: readerBottomInsetVp(this.bottomActionBarHeightVp, this.immersiveReading),
        onVideoOpen: (videoId: string): void => this.openVideo(videoId),
        onLinkClick: (url: string): void => this.openContentLink(url),
        documentHeader: (): void => { this.contentHeader(content) },
        onBodyDoubleTap: (): void => this.onContentDoubleTap(),
        documentBodyFooter: (): void => { this.questionBodyFooter(content) },
        documentFlowSource: this.answerDataSource,
        documentFlowColumns: this.answerColumns,
        documentFlowCardSurface: this.usesAnswerCardSurface(),
        documentFlowKey: (item: Object): string =>
          feedItemIdentity((item as ChannelContentItem).feedItem),
        documentFlowItem: (item: Object): void => {
          this.answerFeedCard(item as ChannelContentItem);
        },
        documentFooter: (): void => { this.questionAnswersFooter() },
        onListReachEnd: (): void => { this.answersController?.loadMore(); },
        onScrollOffset: (offset: number): void => {
          const scrolled = offset > 160;
          if (scrolled !== this.questionScrolled) {
            this.questionScrolled = scrolled;
            this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseInOut }, (): void => {
              publishQuestionTitle({ id: this.activeContentId, title: contentTitle(content), scrolled: scrolled });
            });
          }
        }
      })
    }.height('100%').width('100%')
      .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
      .pullDownRatio(PULL_REFRESH_PULL_DOWN_RATIO)
      .onOffsetChange((distance: number): void => this.indicator?.onOffsetChange(distance))
      .onRefreshing((): void => { void this.refreshQuestion(); })
      .onStateChange((status: RefreshStatus): void => this.indicator?.onStateChange(status))
  }

  private openVideo(videoId: string): void {
    const contentType = this.kind === ContentDetailKind.ANSWER ? 'answer'
      : this.kind === ContentDetailKind.ARTICLE ? 'article' : 'question';
    stageVideoPlaybackContext({
      videoId: videoId,
      contentId: this.activeContentId,
      contentType: contentType
    });
    this.navigate({ name: AppDestinationName.VIDEO, id: videoId });
  }

  /** 正文内联链接：站内内容（问题/回答/文章/想法/用户）走应用内导航，其余 http(s) 交系统浏览器。 */
  private openContentLink(url: string): void {
    const destination = contentLinkDestination(url);
    if (destination !== undefined) {
      this.navigate(destination);
      return;
    }
    if (!/^https?:\/\//i.test(url)) {
      return;
    }
    const context = getAbilityContext();
    if (context === undefined) {
      return;
    }
    const want: Want = { action: 'ohos.want.action.viewData', uri: url };
    context.startAbility(want).catch((_error: BusinessError): void => {
      this.getUIContext().getPromptAction().showToast({ message: '暂时无法打开链接' });
    });
  }

  /** 页宽变化（窗口/旋转）与字号缩放共同驱动问题页回答多列重排。 */
  private onAnswerViewportWidthChanged(): void {
    this.syncAnswerRowLayout();
  }

  private onSystemFontSizeScaleChanged(): void {
    this.syncAnswerTitle();
    this.syncAnswerRowLayout();
  }

  /**
   * 问题页回答瀑布流列数：按页宽（1120vp 居中限宽后的内容宽）与字号缩放求列数；
   * 列数经 documentFlowColumns 传给阅读器，回答逐条由 WaterFlow 按最短列放置。
   */
  private syncAnswerRowLayout(): void {
    if (this.kind !== ContentDetailKind.QUESTION) {
      return;
    }
    const viewport = this.answerViewportWidthVp;
    if (viewport <= 0) {
      return;
    }
    const contentWidth: number = Math.max(0, viewport -
      contentCenteredPaddingVp(viewport, WIDE_CONTENT_MAX_WIDTH_VP) * 2);
    this.answerColumns = fitColumnsForContentWidth(contentWidth, feedMinCardWidthVp(this.systemFontSizeScale));
  }

  @Builder
  private questionBodyFooter(content: LoadedContentDetail) {
    Column({ space: 12 }) {
        if (content.kind === ContentDetailKind.QUESTION &&
          (content.value.topics?.length ?? 0) > 0) {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(content.value.topics, (topic: QuestionTopicSummary): void => {
              Button(`# ${topic.name}`, { type: ButtonType.Normal, stateEffect: true })
                .id(`question_topic_${topic.id}`)
                .height(30)
                .fontSize($r('app.float.caption_font_size'))
                .fontColor($r('app.color.secondary_text'))
                .backgroundColor($r('app.color.surface_background'))
                .borderRadius(15)
                .margin({ right: 8, bottom: 8 })
                .onClick((): void => this.navigate({ name: AppDestinationName.SEARCH, query: topic.name }))
            }, (topic: QuestionTopicSummary): string => topic.id)
          }
          .width('100%')
        }


      Button('写回答')
        .id('question_write_answer').width('100%')
        .fontColor(onThemeColor(this.resolvedThemeColor))
        .backgroundColor(this.resolvedThemeColor)
        .onClick((): void => this.navigate(this.authenticated
          ? { name: AppDestinationName.WRITE_ANSWER, questionId: this.activeContentId }
          : { name: AppDestinationName.LOGIN }))
      Row() {
        Text(this.questionAnswerCount().toString() + ' 回答').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.primary_text')).layoutWeight(1)
        SegmentButton({ options: this.answersSortOptions, selectedIndexes: $answersSortIndexes,
          onItemClicked: (index: number): void => this.selectAnswerSort(index) })
          .id('question_sort').width(168).height(36)
      }.width('100%')
    }.width('100%')
      // 话题/写回答/排序行随长文口径限宽居中（问题页专属尾部）。
      .constraintSize({ maxWidth: READER_TEXT_MAX_WIDTH_VP })
  }

  @Builder
  private userBlockDialog() {
    Column({ space: $r('app.float.spacing_small') }) {
      Text(`确定要屏蔽用户「${this.pendingUserBlock?.userName ?? ''}」吗？`)
        .fontSize($r('app.float.body_font_size'))
        .width('100%')
      Text('屏蔽后，该作者的内容将不再显示。')
        .fontSize($r('app.float.secondary_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .width('100%')
      Row({ space: $r('app.float.spacing_small') }) {
        Button('取消')
          .backgroundColor($r('app.color.control_background'))
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
          .enabled(!this.blockingBusy)
          .onClick((): void => {
            this.pendingUserBlock = undefined;
          })
        Button('确定屏蔽')
          .backgroundColor(this.resolvedThemeColor)
          .fontColor(onThemeColor(this.resolvedThemeColor))
          .id(`${this.kind}_confirm_block_user`)
          .layoutWeight(1)
          .enabled(!this.blockingBusy)
          .onClick((): void => this.confirmUserBlock())
      }
      .width('100%')
    }
    .width('100%')
    .padding($r('app.float.spacing_medium'))
    .backgroundColor($r('app.color.card_background'))
    .borderRadius($r('app.float.card_radius'))
  }

  @Builder
  private keywordBlockDialog() {
    Column({ space: $r('app.float.spacing_small') }) {
      Text('输入要屏蔽的关键词（普通文本，不区分大小写）')
        .fontSize($r('app.float.body_font_size'))
        .width('100%')
      TextInput({ text: this.keywordBlockInput, placeholder: '输入关键词' })
        .id(`${this.kind}_keyword_block_input`)
        .maxLength(200)
        .onChange((value: string): void => {
          this.keywordBlockInput = value;
        })
      Row({ space: $r('app.float.spacing_small') }) {
        Button('取消')
          .backgroundColor($r('app.color.control_background'))
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
          .enabled(!this.blockingBusy)
          .onClick((): void => {
            this.keywordBlockVisible = false;
            this.keywordBlockInput = '';
          })
        Button('确认屏蔽')
          .backgroundColor(this.resolvedThemeColor)
          .fontColor(onThemeColor(this.resolvedThemeColor))
          .id(`${this.kind}_confirm_block_keyword`)
          .layoutWeight(1)
          .enabled(!this.blockingBusy && this.keywordBlockInput.trim().length > 0)
          .onClick((): void => this.confirmKeywordBlock())
      }
      .width('100%')
    }
    .width('100%')
    .padding($r('app.float.spacing_medium'))
    .backgroundColor($r('app.color.card_background'))
    .borderRadius($r('app.float.card_radius'))
  }

  private confirmUserBlock(): void {
    const pending = this.pendingUserBlock;
    const action = this.blockingAction;
    const content = this.content;
    if (pending === undefined || action === undefined || content === undefined) {
      return;
    }
    this.pendingUserBlock = undefined;
    action.blockUser(pending.userId, pending.userName, this.blockContext(content));
  }

  private confirmKeywordBlock(): void {
    const action = this.blockingAction;
    const input = this.keywordBlockInput;
    const content = this.content;
    this.keywordBlockVisible = false;
    this.keywordBlockInput = '';
    if (action === undefined || input.trim().length === 0 || content === undefined) {
      return;
    }
    action.blockKeyword(input, this.blockContext(content));
  }

  private blockContext(content: LoadedContentDetail): BlockingActionContext {
    return {
      contentTitle: contentBlockingTitle(content),
      contentKind: content.kind,
      contentId: content.value.id
    };
  }

  /** 根层保留 HDS 全屏定位；仅在可见胶囊内阻断下层兄弟，子按钮仍参与命中。 */
  private bottomActionHitTest(event: TouchEvent): HitTestMode {
    if (!this.pageActive || this.immersiveReading ||
      (this.kind === ContentDetailKind.ANSWER && this.answerOverscrollOffset !== 0)) { return HitTestMode.None; }
    if (event.touches.length === 0) { return HitTestMode.Transparent; }
    const touch = event.touches[0];
    return this.bottomActionAreaContains(this.bottomActionLeftArea, touch.windowX, touch.windowY) ||
      this.bottomActionAreaContains(this.bottomActionRightArea, touch.windowX, touch.windowY)
      ? HitTestMode.Default : HitTestMode.Transparent;
  }

  private bottomActionAreaContains(area: Area | undefined, x: number, y: number): boolean {
    if (area === undefined) { return false; }
    const left = Number(area.globalPosition.x);
    const top = Number(area.globalPosition.y);
    const width = Number(area.width);
    const height = Number(area.height);
    return width > 0 && height > 0 && x >= left && x < left + width && y >= top && y < top + height;
  }

  @Builder
  private bottomActionBar() {
    // 沉浸光感玻璃胶囊：左右两块独立悬浮胶囊（PR 的空 HdsTabs 材质画布方案），
    // 由全屏悬浮层单实例承载，正文从下方穿透直至物理底边（窗口为全屏布局，无避让空带）。
    Column({ space: $r('app.float.spacing_xsmall') }) {
      if (this.interactionErrorMessage.length > 0) {
        this.interactionStatusRow()
      }
      // 连续朗读播放胶囊：叠在收藏/评论/更多操作胶囊这一侧的上方，随智感握姿换边（无朗读时不占位）。
      if (this.readingSessionActive()) {
        Row() {
          // 换边复用底部胶囊的换位过渡（位移 + 淡入淡出、同一弹簧曲线），与操作胶囊同步滑动。
          if (this.gripFollowActions && this.gripIsLeftHand()) {
            Row() {
              ReadingPlayerCapsule({ useMaterial: this.immersiveMaterialSupported })
            }
            .transition(this.gripSwapTransition(240))

            Blank()
              .layoutWeight(1)
          } else {
            Blank()
              .layoutWeight(1)

            Row() {
              ReadingPlayerCapsule({ useMaterial: this.immersiveMaterialSupported })
            }
            .transition(this.gripSwapTransition(-240))
          }
        }
        .width('100%')
        // 只在对齐的一侧用测得的缩进（另一侧留页边距）：两侧都缩进会把胶囊挤成从操作胶囊左缘起排，右侧时就成了左对齐。
        .padding({
          left: this.gripFollowActions && this.gripIsLeftHand() && this.readingCapsuleInsetStartVp >= 0 ?
            this.readingCapsuleInsetStartVp : 16,
          right: !(this.gripFollowActions && this.gripIsLeftHand()) && this.readingCapsuleInsetEndVp >= 0 ?
            this.readingCapsuleInsetEndVp : 16
        })
        .hitTestBehavior(HitTestMode.Transparent)
        .onAreaChange((_oldArea: Area, newArea: Area): void => {
          this.readingCapsuleRowArea = newArea;
          this.updateReadingCapsuleInsets();
        })
      }
      Row({ space: $r('app.float.spacing_small') }) {
        if (this.kind === ContentDetailKind.QUESTION) {
          // 智感握姿对问题页同样生效：收藏/评论/更多等操作胶囊吸附握持侧，关注问题胶囊留在另一侧；
          // 右手判定走默认布局，与关闭开关时一致。
          if (this.gripFollowActions && this.gripIsLeftHand()) {
            Row() {
              GlassCapsule({ useMaterial: this.immersiveMaterialSupported,
                onBoundsMeasured: (area: Area): void => {
                  this.bottomActionLeftArea = area;
                  this.updateReadingCapsuleInsets();
                } }) {
                this.questionRightActions()
              }
            }
              .transition(this.gripSwapTransition(240))

            Blank()
              .layoutWeight(1)

            Row() {
              GlassCapsule({ useMaterial: this.immersiveMaterialSupported,
                onBoundsMeasured: (area: Area): void => {
                  this.bottomActionRightArea = area;
                  this.updateReadingCapsuleInsets();
                } }) {
                if (this.followController !== undefined) {
                  this.followQuestionAction()
                }
              }
            }
              .transition(this.gripSwapTransition(-240))
          } else {
            GlassCapsule({ useMaterial: this.immersiveMaterialSupported,
                onBoundsMeasured: (area: Area): void => {
                  this.bottomActionLeftArea = area;
                  this.updateReadingCapsuleInsets();
                } }) {
              if (this.followController !== undefined) {
                this.followQuestionAction()
              }
            }

            Blank()
              .layoutWeight(1)

            GlassCapsule({ useMaterial: this.immersiveMaterialSupported,
                onBoundsMeasured: (area: Area): void => {
                  this.bottomActionRightArea = area;
                  this.updateReadingCapsuleInsets();
                } }) {
              this.questionRightActions()
            }
          }
        } else {
          if (this.gripFollowActions && this.gripIsLeftHand()) {
            // 智感握姿（系统判定左手握持）：收藏/评论/更多胶囊吸附握持侧，赞同/反对胶囊留在另一侧；
            // 覆盖回答页、文章页等所有双胶囊详情页；右手判定走默认布局（操作胶囊在右侧），与关闭开关时一致。
            // GlassCapsule 是自定义组件不能链式通用属性，过渡挂在内容自适应的包裹容器上。
            Row() {
              GlassCapsule({ useMaterial: this.immersiveMaterialSupported,
                onBoundsMeasured: (area: Area): void => {
                  this.bottomActionLeftArea = area;
                  this.updateReadingCapsuleInsets();
                } }) {
                this.answerRightActions()
              }
            }
              .transition(this.gripSwapTransition(240))

            Blank()
              .layoutWeight(1)

            Row() {
              GlassCapsule({ useMaterial: this.immersiveMaterialSupported,
                onBoundsMeasured: (area: Area): void => {
                  this.bottomActionRightArea = area;
                  this.updateReadingCapsuleInsets();
                } }) {
                this.answerVoteCapsule()
              }
            }
              .transition(this.gripSwapTransition(-240))
          } else {
            Row() {
              GlassCapsule({ useMaterial: this.immersiveMaterialSupported,
                onBoundsMeasured: (area: Area): void => {
                  this.bottomActionLeftArea = area;
                  this.updateReadingCapsuleInsets();
                } }) {
                this.answerVoteCapsule()
              }
            }
              .transition(this.gripSwapTransition(240))

            Blank()
              .layoutWeight(1)

            Row() {
              GlassCapsule({ useMaterial: this.immersiveMaterialSupported,
                onBoundsMeasured: (area: Area): void => {
                  this.bottomActionRightArea = area;
                  this.updateReadingCapsuleInsets();
                } }) {
                this.answerRightActions()
              }
            }
              .transition(this.gripSwapTransition(-240))
          }
        }
      }
      .width('100%')
      .padding({
        left: $r('app.float.page_padding'),
        right: $r('app.float.page_padding'),
        // 与主页导航栏同口径：ZhihuHdsTabs 的 barBottomMargin 取 bottomRectHeight，
        // 底栏离物理底边的高度随手势条避让区（0 时贴底）
        bottom: Math.max(this.bottomRectHeightVp, 0)
      })
    }
    .width('100%')
    .zIndex(2)
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      const height = Number(newArea.height);
      if (height > 0 && Math.abs(height - this.bottomActionBarHeightVp) > 1) {
        this.bottomActionBarHeightVp = height;
      }
    })
  }

  /** 赞同/反对胶囊：智感握姿换位与默认布局共用同一份投票动作。 */
  private compactDetailActions(): boolean {
    return readerCompactActions(this.answerViewportWidthVp, this.systemFontSizeScale);
  }

  @Builder
  private answerVoteCapsule() {
    Row({ space: 0 }) {
      if (this.voteState !== ContentVoteState.DOWN) {
        this.voteUpAction()
      }
      if (this.voteState !== ContentVoteState.UP) {
        this.voteDownAction()
      }
    }
  }

  @Builder
  private answerRightActions() {
    if (this.canEditExistingAnswer()) {
      Button('编辑')
        .backgroundColor(this.resolvedThemeColor)
        .fontColor(onThemeColor(this.resolvedThemeColor))
        .id('answer_edit_existing')
        .constraintSize({ minHeight: 36 })
        .fontSize($r('app.float.secondary_font_size'))
        .maxFontScale(1.3)
        .padding({ left: 8, right: 8 })
        .onClick((): void => this.openExistingAnswerEditor())
    }

    Button({ type: ButtonType.Normal, stateEffect: false }) {
      SymbolGlyph(this.contentFavorited ? $r('sys.symbol.bookmark_fill') : $r('sys.symbol.bookmark'))
        .fontSize('20vp')
        .fontColor([this.contentFavorited ? this.resolvedThemeColor : $r('app.color.secondary_text')])
    }
    .id(`content_${this.kind}_detail_favorite_bar`)
    .width(36)
    .height(36)
    .backgroundColor(Color.Transparent)
    .accessibilityText(this.contentFavorited ? '已收藏' : '未收藏')
    .bindSheet(this.favoriteDialogShown && this.phase === ContentDetailPhase.READY &&
      this.collectionRepository !== undefined && this.session !== undefined, this.favoriteDialog(), {
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      preferType: isWideOverlayContainer(this.answerViewportWidthVp) ? SheetType.CENTER : SheetType.BOTTOM,
      width: isWideOverlayContainer(this.answerViewportWidthVp)
        ? adaptiveOverlayWidth(this.answerViewportWidthVp, ADAPTIVE_OVERLAY_TASK_MAX_WIDTH_VP) : '100%',
      height: this.favoriteFormShown ? '80%' : SheetSize.FIT_CONTENT,
      dragBar: !isWideOverlayContainer(this.answerViewportWidthVp),
      showClose: false,
      maskColor: '#99000000',
      backgroundColor: $r('app.color.surface_background'),
      onWillDismiss: (action: DismissSheetAction): void => {
        if (this.favoriteDraftDirty) {
          this.getUIContext().getPromptAction().showToast({
            message: '存在未保存内容，请在面板内确认是否放弃',
            duration: 2000
          });
          return;
        }
        action.dismiss();
      },
      onDisappear: (): void => {
        if (this.favoriteDialogShown) {
          this.favoriteDialogShown = false;
        }
        this.favoriteDraftDirty = false;
        this.favoriteFormShown = false;
      }
    })
    .onClick((): void => {
      if (this.collectionRepository !== undefined && this.session !== undefined) {
        this.favoriteDialogShown = true;
      } else {
        this.navigate({ name: AppDestinationName.LOGIN });
      }
    })

    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.message'))
          .fontSize('20vp')
          .fontColor([$r('app.color.secondary_text')])
        if (!this.compactDetailActions()) {
          Text(`${this.content?.value.commentCount ?? 0}`)
            .fontSize($r('app.float.secondary_font_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.secondary_text'))
        }
      }
      .padding({ left: 6, right: 6, top: 8, bottom: 8 })
    }
    .id(`content_${this.kind}_detail_comment_bar`)
    .constraintSize({ minHeight: 36 })
    .accessibilityText(`评论 ${this.content?.value.commentCount ?? 0} 条`)
    .backgroundColor(Color.Transparent)
    .onClick((): void => {
      if (this.commentRepository !== undefined && this.session !== undefined) {
        this.openComments();
      } else {
        this.navigate({ name: AppDestinationName.LOGIN });
      }
    })

    Button({ type: ButtonType.Normal, stateEffect: false }) {
      SymbolGlyph($r('sys.symbol.ellipsis_circle'))
        .fontSize('20vp')
        .fontColor([$r('app.color.secondary_text')])
    }
    .id(`content_${this.kind}_detail_more`)
    .width(36)
    .height(36)
    .backgroundColor(Color.Transparent)
    .bindSheet(this.actionMenuShown, this.actionMenuSheet(), {
      preferType: isWideOverlayContainer(this.answerViewportWidthVp) ? SheetType.POPUP : SheetType.BOTTOM,
      width: isWideOverlayContainer(this.answerViewportWidthVp)
        ? adaptiveOverlayWidth(this.answerViewportWidthVp, ADAPTIVE_OVERLAY_MENU_WIDTH_VP) : '100%',
      height: SheetSize.FIT_CONTENT,
      dragBar: !isWideOverlayContainer(this.answerViewportWidthVp),
      showClose: false,
      maskColor: '#99000000',
      backgroundColor: $r('app.color.surface_background'),
      onDisappear: (): void => {
        this.actionMenuShown = false;
        // 等更多菜单完全退场后再挂载导出面板，避免两个半模态遮罩重叠。
        if (this.activeExportSource !== undefined) {
          this.exportSheetShown = true;
        }
      }
    })
    .onClick((): void => {
      this.actionMenuShown = true;
    })
  }

  @Builder
  private questionRightActions() {
    // 对齐回答详情页右下角动作组：评论 + 更多（问题暂无投票/收藏端点，见 ContentDetailPages 注释）。
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.message'))
          .fontSize('20vp')
          .fontColor([$r('app.color.secondary_text')])
        if (!this.compactDetailActions()) {
          Text(`${this.content?.value.commentCount ?? 0}`)
            .fontSize($r('app.float.secondary_font_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.secondary_text'))
        }
      }
      .padding({ left: 6, right: 6, top: 8, bottom: 8 })
    }
    .id('question_detail_comment_bar')
    .constraintSize({ minHeight: 36 })
    .backgroundColor(Color.Transparent)
    .accessibilityText(`问题评论 ${this.content?.value.commentCount ?? 0} 条`)
    .onClick((): void => {
      if (this.commentRepository !== undefined && this.session !== undefined) {
        this.openComments();
      } else {
        this.navigate({ name: AppDestinationName.LOGIN });
      }
    })

    Button({ type: ButtonType.Normal, stateEffect: false }) {
      SymbolGlyph($r('sys.symbol.ellipsis_circle'))
        .fontSize('20vp')
        .fontColor([$r('app.color.secondary_text')])
    }
    .id('question_detail_more')
    .width(36)
    .height(36)
    .backgroundColor(Color.Transparent)
    .accessibilityText('更多问题操作')
    .bindSheet(this.actionMenuShown, this.actionMenuSheet(), {
      preferType: isWideOverlayContainer(this.answerViewportWidthVp) ? SheetType.POPUP : SheetType.BOTTOM,
      width: isWideOverlayContainer(this.answerViewportWidthVp)
        ? adaptiveOverlayWidth(this.answerViewportWidthVp, ADAPTIVE_OVERLAY_MENU_WIDTH_VP) : '100%',
      height: SheetSize.FIT_CONTENT,
      dragBar: !isWideOverlayContainer(this.answerViewportWidthVp),
      showClose: false,
      maskColor: '#99000000',
      backgroundColor: $r('app.color.surface_background'),
      onDisappear: (): void => {
        if (this.actionMenuShown) {
          this.actionMenuShown = false;
        }
      }
    })
    .onClick((): void => {
      this.actionMenuShown = true;
    })
  }

  /** 问题页统计项：小图标 + 辅助文字（对齐上游 StatItem）。 */
  @Builder
  private questionStatItem(icon: Resource, text: string) {
    Row({ space: 4 }) {
      SymbolGlyph(icon)
        .fontSize(14)
        .fontColor([$r('app.color.secondary_text')])
      Text(text)
        .fontSize($r('app.float.secondary_font_size'))
        .fontColor($r('app.color.secondary_text'))
    }
    .alignItems(VerticalAlign.Center)
    .margin({ right: $r('app.float.spacing_medium'), bottom: 4 })
  }

  /**
   * 问题页回答信息流 footer：挂载在正文文档列表末尾，随同一滚动贯通（对齐上游单列表）。
   * 注意：@BuilderParam 传入的箭头闭包体内只允许直接调用本 builder（不得再包 if 等非 UI
   * 语句，否则编译器不转换 builder 调用，运行时静默不渲染）；kind 守卫放在 builder 内部。
   */
  @Builder
  private questionAnswersFooter() {
    if (this.kind === ContentDetailKind.QUESTION) {
      Column({ space: 12 }) {
        if (!this.authenticated) {
          AppPageStatusPanel({ kind: AppPageStatusKind.EMPTY, message: '登录后即可查看全部回答',
            testId: 'question_answers_login', actionLabel: '去登录', actionId: 'question_answers_login_button',
            onAction: (): void => this.navigate({ name: AppDestinationName.LOGIN }) })
        } else if (this.answersState.phase === QuestionAnswersPhase.INITIAL_LOADING) {
          AppPageStatusPanel({ message: '正在加载回答…', testId: 'question_answers_loading' })
        } else if (this.answersState.errorMessage.length > 0) {
          AppPageStatusPanel({ kind: AppPageStatusKind.ERROR, message: this.answersState.errorMessage,
            testId: 'question_answers_error', actionLabel: this.answersState.requiresLogin ? '去登录' : '重试',
            actionId: 'question_answers_retry', onAction: (): void => {
              if (this.answersState.requiresLogin) { this.navigate({ name: AppDestinationName.LOGIN }); }
              else if (this.answersState.phase === QuestionAnswersPhase.ERROR) { this.answersController?.refresh(); }
              else { this.answersController?.loadMore(); }
            } })
        } else if (this.answersState.phase === QuestionAnswersPhase.EMPTY) {
          AppPageStatusPanel({ kind: AppPageStatusKind.EMPTY, message: '暂无可显示的回答', testId: 'question_answers_empty' })
        } else if (this.answersState.loadingMore) {
          LoadingProgress().id('question_answers_loading_more').width(40).height(40)
            .color(this.resolvedThemeColor)
        } else if (this.answersState.canLoadMore) {
          Button('加载更多回答').id('question_answers_more')
            .backgroundColor(this.resolvedThemeColor)
            .fontColor(onThemeColor(this.resolvedThemeColor))
            .onClick((): void => { this.answersController?.loadMore(); })
        } else {
          Text('已显示全部回答').fontColor($r('app.color.secondary_text'))
        }
      }.width('100%').padding({ top: 12, bottom: 12 })
        // 回答分页状态/操作随长文口径限宽居中，与回答卡片网格保持同一阅读轴。
        .constraintSize({ maxWidth: READER_TEXT_MAX_WIDTH_VP })
    }
  }

  /** 连续朗读续载：问题页回答列表按本页当前排序再加载一页，返回全部回答条目。 */
  private async loadMoreAnswersForReading(): Promise<Array<ReadingQueueItem>> {
    const controller = this.answersController;
    if (controller !== undefined) {
      await loadNextPageForReading((): boolean => controller.snapshot().loadingMore,
        (): Promise<void> => controller.loadMore());
    }
    const questionId = this.activeContentId;
    const items: Array<ReadingQueueItem> = [];
    (controller?.snapshot().items ?? []).forEach((entry: ChannelContentItem): void => {
      const item = feedReadingItem(entry.feedItem, questionId);
      if (item !== undefined) {
        items.push(item);
      }
    });
    return items;
  }

  private usesAnswerCardSurface(): boolean {
    return this.feedCardStyle === FeedCardStyle.CARD;
  }

  @Builder
  private answerFeedCard(item: ChannelContentItem) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      FeedContentSummary({ target: item.feedItem.target, showTitle: false })
    }.id('question_answers_card_' + item.feedItem.target.id)
      .width('100%')
      .padding({
        left: this.usesAnswerCardSurface() ? $r('app.float.card_padding') : FEED_DIVIDER_ITEM_HORIZONTAL_PADDING_VP,
        right: this.usesAnswerCardSurface() ? $r('app.float.card_padding') : FEED_DIVIDER_ITEM_HORIZONTAL_PADDING_VP,
        top: $r('app.float.card_padding'),
        bottom: $r('app.float.card_padding')
      })
      .borderRadius(this.usesAnswerCardSurface() ? $r('app.float.card_radius') : 0)
      .backgroundColor(this.usesAnswerCardSurface() ? $r('app.color.surface_background') : Color.Transparent)
      .border({
        width: { bottom: !this.usesAnswerCardSurface() ? 1 : 0 },
        color: $r('app.color.divider_color'),
        radius: this.usesAnswerCardSurface() ? $r('app.float.card_radius') : 0
      })
      .accessibilityText('打开回答').onClick((): void => {
        // 连续朗读来源：问题页点开的回答按本页回答顺序续读。
        recordReadingSourceOpen(`question:${this.activeContentId}`,
          (this.answersController?.snapshot().items ?? []).map((entry: ChannelContentItem) =>
            feedReadingItem(entry.feedItem, this.activeContentId)), feedReadingItem(item.feedItem, this.activeContentId),
          (): Promise<Array<ReadingQueueItem>> => this.loadMoreAnswersForReading());
        // 偏好为连续阅读时直接进连续流（计划 §2.2：继承问题 ID、排序与所点回答）。
        if (AppStorage.get<string>('answerReadingMode') === 'continuous') {
          this.navigate({ name: AppDestinationName.CONTINUOUS_ANSWER,
            questionId: this.activeContentId, answerId: item.feedItem.target.id,
            sort: this.answersController?.snapshot().sortOrder });
          return;
        }
        const repository = this.questionAnswerFeedFactory();
        const seed = this.answersController?.snapshot();
        if (repository !== undefined && seed !== undefined) {
          stageQuestionAnswerNavigator(new QuestionAnswerNavigator(this.activeContentId,
            item.feedItem.target.id, seed, repository));
        }
        this.navigate({ name: AppDestinationName.ANSWER, id: item.feedItem.target.id });
      })
  }

  // SegmentButton 的 options 是 @ObjectLink，须放观察状态（内联对象在真机上会丢点击回调）。
  // 默认配色走 ohos_id_color_button_normal（浅色固定值，深色模式下不切换导致文字不可读），
  // 显式指定与评论页排序芯片一致的自适应色。
  // 字段初始化器不能用 this 状态：首帧从 AppStorage 直读，运行时主题切换由 onResolvedThemeColorChanged 重建。
  @State private answersSortOptions: SegmentButtonOptions = buildAnswersSortOptions(
    AppStorage.get<string>('resolvedThemeColor') ?? DEFAULT_THEME_COLOR);

  private onResolvedThemeColorChanged(): void {
    this.answersSortOptions = buildAnswersSortOptions(this.resolvedThemeColor);
  }

  private questionAnswerCount(): number {
    const content = this.content;
    if (content === undefined || content.kind !== ContentDetailKind.QUESTION) {
      return 0;
    }
    return content.value.answerCount;
  }

  private selectAnswerSort(index: number): void {
    this.invalidateAnswerSwitch();
    if (index !== 0 && index !== 1) {
      return;
    }
    if (this.answersSortIndexes[0] !== index) {
      this.answersSortIndexes = [index];
    }
    const order = index === 0 ? QuestionAnswerSortOrder.DEFAULT : QuestionAnswerSortOrder.UPDATED;
    this.answersController?.setSortOrder(order);
  }

  private navigatorHasPrevious(): boolean {
    return this.navigatorRevision >= 0 && (this.answerNavigator?.hasPrevious() ?? false);
  }
  private navigatorHasNext(): boolean {
    return this.navigatorRevision >= 0 && (this.answerNavigator?.hasNext() ?? false);
  }

  private openComments(): void {
    const contentType = this.kind === ContentDetailKind.ARTICLE ? 'article'
      : this.kind === ContentDetailKind.QUESTION ? 'question' : 'answer';
    this.navigate({
      name: AppDestinationName.COMMENT,
      contentType: contentType,
      contentId: this.activeContentId
    });
  }

  /** 打开划线句专属评论页（seg_id 维度，对齐上游 SegmentCommentHolder）。 */
  private openSegmentComments(): void {
    const meta = this.currentSegmentMeta();
    if (meta === undefined || meta.segIds.length === 0 ||
      (this.kind !== ContentDetailKind.ANSWER && this.kind !== ContentDetailKind.ARTICLE)) {
      this.openComments();
      return;
    }
    const mark = this.segmentInfos.find((p: SegmentInfoParagraph): boolean => p.pid === this.segmentSheetPid)
      ?.marks[this.segmentSheetMarkIndex];
    this.navigate({
      name: AppDestinationName.COMMENT,
      contentType: this.kind === ContentDetailKind.ARTICLE ? 'article' : 'answer',
      contentId: this.activeContentId,
      segmentId: meta.segIds.join(','),
      segmentContent: this.currentSegmentQuote(),
      segmentParagraphId: this.segmentSheetPid,
      segmentStartOffset: mark === undefined ? 0 : mark.startIndex,
      segmentEndOffset: mark === undefined ? 0 : mark.endIndex
    });
  }

  /** 双击正文动作分发（对齐上游 performAnswerDoubleTapAction）：回答、文章与问题详情共用；
   * 震感仅点赞与打开评论区有；Ask 弹询问面板，选择后记住。 */
  private onContentDoubleTap(): void {
    if (this.phase !== ContentDetailPhase.READY || this.navigatorBusy) {
      return;
    }
    const action = this.answerDoubleTapAction;
    if (action === AnswerDoubleTapAction.NONE) {
      return;
    }
    if (action === AnswerDoubleTapAction.OPEN_COMMENTS) {
      performConfirmHaptic();
      this.openComments();
      return;
    }
    if (action === AnswerDoubleTapAction.TOGGLE_IMMERSIVE) {
      this.immersiveReading = !this.immersiveReading;
      return;
    }
    if (action === AnswerDoubleTapAction.VOTE_UP) {
      performConfirmHaptic();
      this.voteUpFromBodyDoubleTap();
      return;
    }
    this.doubleTapAskSheetShown = true;
  }

  private voteUpFromBodyDoubleTap(): void {
    if (this.kind === ContentDetailKind.QUESTION) {
      this.showMenuToast('问题详情不支持点赞，可在设置中选择打开评论或切换沉浸式');
      return;
    }
    void this.voteController?.voteUpFromDoubleTap();
  }

  /** 读取双击动作偏好；失败保持默认 Ask，不影响双击可用性。 */
  private async restoreAnswerDoubleTapAction(): Promise<void> {
    const context = getAbilityContext();
    if (context === undefined) {
      return;
    }
    try {
      const action = await new AppPreferencesStore(context).loadAnswerDoubleTapAction();
      if (this.pageActive) {
        AppStorage.setOrCreate('answerDoubleTapAction', action);
      }
    } catch (_error) {
    }
  }

  /** 保存双击动作（询问面板与设置页共用）：先广播 AppStorage 再落盘，提示文案对齐上游。 */
  private saveAnswerDoubleTapAction(action: AnswerDoubleTapAction): void {
    AppStorage.setOrCreate('answerDoubleTapAction', action);
    const context = getAbilityContext();
    if (context !== undefined) {
      void new AppPreferencesStore(context).saveAnswerDoubleTapAction(action).catch((_error: Object): void => {
      });
    }
    this.getUIContext().getPromptAction()
      .showToast({ message: `已将双击正文动作设为：${answerDoubleTapActionLabel(action)}` });
  }

  private answerPageVisible(): boolean {
    return this.pageActive && this.readerVisibleOwner === readerPositionKey(this.kind, this.contentId);
  }

  private publishActiveAnswerDocument(): void {
    if (this.answerPageVisible() && this.content?.kind === ContentDetailKind.ANSWER) {
      AppStorage.setOrCreate('readerActiveAnswerDocument', this.answerDocumentKey(this.content));
    }
  }

  private onReaderOwnerChanged(): void {
    if (this.kind !== ContentDetailKind.ANSWER) { return; }
    if (this.answerPageVisible()) {
      if (this.controller !== undefined && (this.sessionReloadPending || this.phase === ContentDetailPhase.LOADING)) {
        this.sessionReloadPending = false;
        void this.controller.load(this.kind, this.activeContentId);
      } else {
        this.publishActiveAnswerDocument();
        this.syncAnswerTitle();
        this.prefetchNeighborAnswers();
        if (this.content !== undefined) { this.refreshHotComments(this.content); }
      }
    } else {
      this.resetHotComments();
      // 页面被遮挡（打开评论/图集）：作废在途事务但保留邻答缓存，返回后切答仍零等待。
      this.invalidateAnswerSwitch(true);
    }
  }

  private isDisplayedContent(content: LoadedContentDetail): boolean {
    return this.pageActive && (content.kind !== ContentDetailKind.ANSWER || this.answerPageVisible()) &&
      acceptsContentDocumentEvent(this.phase, this.content, content);
  }

  private answerDocumentKey(content: LoadedContentDetail): string {
    return `${this.answerPaneScope}:${content.value.id}:${content.loadGeneration ?? 0}`;
  }

  /** 整页面板集合的唯一发布口：同步准备/几何/视口键，并裁剪控制器里的邻答登记。 */
  private setAnswerPanes(panes: LoadedContentDetail[]): void {
    const keys = panes.map((pane: LoadedContentDetail): string => this.answerDocumentKey(pane));
    this.answerPanePreparation.retain(keys);
    this.answerTitleGeometry.retain(keys);
    for (const key of Array.from(this.answerPaneViewports.keys())) {
      if (!keys.includes(key)) { this.answerPaneViewports.delete(key); }
    }
    for (const key of keys) {
      if (!this.answerPaneViewports.has(key)) {
        this.answerPaneViewports.set(key, { offset: 0, atTop: true, atBottom: false, prepared: false });
      }
    }
    // 控制器只保留仍在用的邻答登记：已挂载正文（含暂时落选的三份集合之外的）都要覆盖，
    // 否则回到该答时会被迫换取新代次、换键重建正文。
    const retainedIds = panes.map((pane: LoadedContentDetail): string => pane.value.id);
    for (const neighbor of Array.from(this.answerNeighborPanes.values())) {
      if (!retainedIds.includes(neighbor.value.id)) { retainedIds.push(neighbor.value.id); }
    }
    this.controller?.retainAdmittedAnswers(retainedIds);
    this.answerPanes = panes;
    this.answerPaneRevision += 1;
  }

  /** 按"上一答 + 当前答 + 下一答"重新装配渲染集合（最多三份，方向由 layout 登记）。 */
  private publishAnswerPanes(current?: LoadedContentDetail): void {
    const displayed = current !== undefined ? current : this.content;
    const ready = displayed !== undefined && displayed.kind === ContentDetailKind.ANSWER &&
      this.phase === ContentDetailPhase.READY;
    this.setAnswerPanes(ready ? this.answerPaneLayout.arrange(this.answerNeighbor(-1), displayed,
      this.answerNeighbor(1)) : []);
  }

  /** 已挂载且仍可用的邻答：与当前正文同一回答、非当前回答时视为失效。 */
  private answerNeighbor(direction: number): LoadedContentDetail | undefined {
    const pane = this.answerNeighborPanes.get(direction);
    if (pane === undefined) { return undefined; }
    if (pane.kind !== ContentDetailKind.ANSWER || pane.value.id === this.activeContentId) { return undefined; }
    return pane;
  }

  /** 面板方向：当前正文为 0；未登记的正文返回 0，由可见性判断按"非邻答"隐藏。 */
  private answerPaneDirection(content: LoadedContentDetail): number {
    if (this.isDisplayedContent(content)) { return 0; }
    return this.answerPaneLayout.directionOf(content);
  }

  private answerPaneForDirection(direction: number): LoadedContentDetail | undefined {
    for (let index = 0; index < this.answerPanes.length; index++) {
      const pane = this.answerPanes[index];
      if (this.answerPaneDirection(pane) === direction) { return pane; }
    }
    return undefined;
  }

  /** 当前唯一的非当前答面板（供脚本与诊断使用；双向均已挂载时返回 undefined）。 */
  private candidatePane(): LoadedContentDetail | undefined {
    const candidates = this.answerPanes.filter((pane: LoadedContentDetail): boolean => !this.isDisplayedContent(pane));
    return candidates.length === 1 ? candidates[0] : undefined;
  }

  /**
   * 挂载某方向的邻答正文：替换同方向的旧邻答，另一方向保持不动。
   * 不发起请求、不推进索引、不写历史；正文由调用方先行接纳。
   */
  private mountAnswerCandidate(content: LoadedContentDetail, direction: number): void {
    if ((direction !== -1 && direction !== 1) || content.kind !== ContentDetailKind.ANSWER ||
      content.value.id === this.activeContentId) { return; }
    this.answerNeighborPanes.set(direction, content);
    this.publishAnswerPanes();
  }

  /** 卸载全部邻答（离页/会话变化），保留当前正文。 */
  private unmountAnswerCandidate(): void {
    this.answerNeighborPanes.clear();
    this.publishAnswerPanes();
  }

  /**
   * 提交交接：目标正文转正，离开的当前正文保留为反方向邻答（实例键与视口都不重建），
   * 另一方向是否保留由 pruneAnswerNeighbors 按新的相邻关系裁剪。
   */
  private commitAnswerPanes(target: LoadedContentDetail, direction: number): void {
    const departed = this.content;
    // 目标此前可能作为反方向邻答挂载（例如回退到上一答）：先摘除，避免同一正文占两个方向。
    for (const key of [-1, 1]) {
      const pane = this.answerNeighborPanes.get(key);
      if (pane !== undefined && pane.value.id === target.value.id) { this.answerNeighborPanes.delete(key); }
    }
    if (departed !== undefined && departed.kind === ContentDetailKind.ANSWER &&
      departed.value.id !== target.value.id) {
      this.answerNeighborPanes.set(direction > 0 ? -1 : 1, departed);
    }
    this.publishAnswerPanes(target);
  }

  /** 按导航器当前相邻关系裁剪邻答；未知相邻关系（列表未就位）时保留已挂载正文。 */
  private pruneAnswerNeighbors(): void {
    const navigator = this.answerNavigator;
    if (navigator === undefined || !this.pageActive) { return; }
    let changed = false;
    for (const direction of [-1, 1]) {
      const pane = this.answerNeighborPanes.get(direction);
      if (pane === undefined) { continue; }
      const expected = navigator.peekId(direction);
      if (expected !== undefined && expected !== pane.value.id) {
        this.answerNeighborPanes.delete(direction);
        changed = true;
      }
    }
    if (changed) { this.publishAnswerPanes(); }
  }

  private answerPaneVisible(content: LoadedContentDetail): boolean {
    if (this.isDisplayedContent(content)) { return true; }
    return this.answerPaneDirection(content) !== 0 && this.answerPaneRevision >= 0 &&
      this.answerPanePreparation.ready(this.answerDocumentKey(content));
  }

  private answerPaneTranslate(content: LoadedContentDetail): TranslateOptions {
    const delta = this.answerOverscrollOffset + this.answerPaneDirection(content) * this.answerSwitchExtentVp();
    return answerSwitchTranslateWithBoundary(answerSwitchStyleValue(this.answerSwitchStyle),
      this.answerSwitchMode === 'horizontal', delta,
      this.isDisplayedContent(content) ? this.answerBoundaryOffset : 0);
  }

  /** 拖动方向：负偏移切换下一答（+1），正偏移切换上一答（-1）。 */
  private answerDragDirection(): number {
    return this.answerOverscrollOffset < 0 ? 1 : -1;
  }

  private answerDragCandidateReady(): boolean {
    const candidate = this.answerPaneForDirection(this.answerDragDirection());
    return this.answerPaneRevision >= 0 && candidate !== undefined &&
      this.answerPanePreparation.ready(this.answerDocumentKey(candidate));
  }

  /** 等待提示贴近两页接缝：上一答贴上缘外的下侧、下一答贴下缘外的上侧。 */
  private answerSwitchHintAlignment(): Alignment {
    return this.answerDragDirection() < 0 ? Alignment.Bottom : Alignment.Top;
  }

  private answerSwitchHintOffset(): number {
    return this.answerOverscrollOffset + this.answerDragDirection() * this.answerSwitchExtentVp();
  }

  private answerSwitchWaitText(): string {
    if (this.answerSwitchWaitDirection < 0) { return '正在准备上一答…'; }
    if (this.answerSwitchWaitDirection > 0) { return '正在准备下一答…'; }
    return '正在准备回答…';
  }

  private onAnswerDocumentPrepared(content: LoadedContentDetail): void {
    if (this.pageActive && this.answerPanePreparation.documentPrepared(this.answerDocumentKey(content))) {
      this.answerPaneRevision += 1;
    }
  }

  private onAnswerViewportPrepared(content: LoadedContentDetail, ready: boolean): void {
    const key = this.answerDocumentKey(content);
    const viewport = this.answerPaneViewports.get(key);
    if (!this.pageActive || viewport === undefined) { return; }
    viewport.prepared = ready;
    if (this.answerPanePreparation.viewportPrepared(key,
      ready && this.answerTitleGeometry.measured(key, this.answerIdentityLayout()))) {
      this.answerPaneRevision += 1;
      if (ready && this.isDisplayedContent(content)) { this.syncAnswerTitle(); }
    }
  }

  private trackAnswerPaneViewport(content: LoadedContentDetail, offset: number): void {
    const state = this.answerPaneViewports.get(this.answerDocumentKey(content));
    if (this.pageActive && state !== undefined) { state.offset = offset; }
  }

  private trackAnswerPaneEdges(content: LoadedContentDetail, top: boolean, value: boolean): void {
    const state = this.answerPaneViewports.get(this.answerDocumentKey(content));
    if (!this.pageActive || state === undefined) { return; }
    if (top) { state.atTop = value; } else { state.atBottom = value; }
  }

  private beginAnswerSwitchWait(epoch: number): void {
    this.dismissAnswerSwitchWait();
    this.answerSwitchWaitTimer = setTimeout((): void => {
      this.answerSwitchWaitTimer = -1;
      if (this.pageActive && epoch === this.answerSwitchEpoch && this.navigatorBusy) { this.answerSwitchWaiting = true; }
    }, 180);
  }

  private dismissAnswerSwitchWait(): void {
    if (this.answerSwitchWaitTimer >= 0) { clearTimeout(this.answerSwitchWaitTimer); }
    this.answerSwitchWaitTimer = -1;
    this.answerSwitchWaiting = false;
  }

  /** 取得本次拖动方向的候选正文：已挂载且可提交的直接复用，避免换键重建。 */
  private async prepareSwitchAnswer(id: string, direction: number, epoch: number): Promise<LoadedContentDetail | undefined> {
    const existing = this.answerNeighborPanes.get(direction);
    if (existing?.value.id === id) {
      // 保留的邻答（含离开的上一答）优先原样登记并复用：预览与落地必须是同一份正文。
      const admitted = this.controller?.admitMountedAnswer(existing);
      if (admitted !== undefined) { return admitted; }
    }
    const prefetcher = this.answerPrefetcher;
    const answer = prefetcher === undefined ? undefined : await prefetcher.request(id, true);
    if (!this.pageActive || epoch !== this.answerSwitchEpoch) { return undefined; }
    const prepared = prefetcher === undefined ? await this.controller?.prepareAnswer(id) :
      answer !== undefined && answer.id === id && answer.questionId === this.answerQuestionId ?
        this.controller?.admitAnswer(answer) : undefined;
    if (!this.pageActive || epoch !== this.answerSwitchEpoch || prepared === undefined) { return undefined; }
    this.mountAnswerCandidate(prepared, direction);
    return prepared;
  }

  private ensureAnswerDragCandidate(): void {
    if (!this.answerPageVisible() || this.navigatorBusy || this.answerOverscrollOffset === 0) { return; }
    const direction = this.answerDragDirection();
    const id = this.answerNavigator?.peekId(direction);
    if (id === undefined) { return; }
    if (this.answerNeighborPanes.get(direction)?.value.id === id) { return; }
    const epoch = this.answerSwitchEpoch;
    const prefetcher = this.answerPrefetcher;
    if (prefetcher === undefined) { return; }
    void prefetcher.request(id, true).then((answer: Answer | undefined): void => {
      if (!this.pageActive || epoch !== this.answerSwitchEpoch || this.navigatorBusy ||
        this.answerOverscrollOffset === 0 || this.answerDragDirection() !== direction ||
        this.answerNavigator?.peekId(direction) !== id ||
        this.answerNeighborPanes.get(direction)?.value.id === id ||
        answer === undefined || answer.id !== id || answer.questionId !== this.answerQuestionId) { return; }
      const prepared = this.controller?.admitAnswer(answer);
      if (prepared !== undefined) { this.mountAnswerCandidate(prepared, direction); }
    });
  }

  private async moveAnswer(direction: number): Promise<void> {
    await this.applyAnswerMove(direction);
  }

  /** 所有切答入口共用此事务；准备和动画期间保留正式正文、索引与互动身份。 */
  private async applyAnswerMove(direction: number): Promise<boolean> {
    const navigator = this.answerNavigator;
    const controller = this.controller;
    if (!this.answerPageVisible() || this.navigatorBusy || this.interactionPending ||
      this.phase !== ContentDetailPhase.READY || navigator === undefined || controller === undefined ||
      (direction !== -1 && direction !== 1)) { return false; }
    this.navigatorBusy = true;
    const epoch = ++this.answerSwitchEpoch;
    this.answerSwitchWaitDirection = direction;
    this.beginAnswerSwitchWait(epoch);
    let committed = false;
    try {
      const id = await navigator.prepareMove(direction);
      if (!this.pageActive || epoch !== this.answerSwitchEpoch) { return false; }
      if (id === undefined) { this.showAnswerSwitchFailure(navigator.errorMessage()); return false; }
      this.ensureAnswerPrefetcher();
      const prepared = await this.prepareSwitchAnswer(id, direction, epoch);
      if (!this.pageActive || epoch !== this.answerSwitchEpoch) { return false; }
      if (prepared === undefined) { this.showAnswerSwitchFailure(controller.preparedAnswerError()); return false; }
      const viewport = await this.waitForAnswerViewport();
      if (!this.pageActive || epoch !== this.answerSwitchEpoch) { return false; }
      const key = this.answerDocumentKey(prepared);
      const ready = viewport && await this.answerPanePreparation.wait(key);
      if (!this.pageActive || epoch !== this.answerSwitchEpoch) { return false; }
      if (!ready) { this.showAnswerSwitchFailure('回答正文准备超时，请重试'); return false; }
      this.dismissAnswerSwitchWait();
      this.overscrollRawDrag = 0;
      await this.animateOverscrollTo((direction > 0 ? -1 : 1) * this.answerSwitchExtentVp());
      if (!this.pageActive || epoch !== this.answerSwitchEpoch || this.interactionPending ||
        this.answerViewportWidthVp <= 0 || this.answerViewportHeightVp <= 0 || !this.answerPanePreparation.ready(key) ||
        !navigator.canCommitMove(id) || !controller.canCommitPreparedAnswer(prepared)) { return false; }
      if (!navigator.commitMove(id)) { return false; }
      const position = this.answerPaneViewports.get(key);
      this.voteController?.deactivate();
      this.voteController = undefined;
      this.activeContentId = id;
      this.contentAtBottom = position?.atBottom ?? false;
      this.contentAtTop = position?.atTop ?? true;
      // 标题在 controller 同步发布正式内容时读取候选自己的几何与位置。
      this.chromeHiddenByScroll = false;
      this.lastContentScrollOffset = position?.offset ?? 0;
      this.favoriteDialogShown = false;
      this.bodyTextSelectionActive = false;
      this.interactionErrorMessage = '';
      this.interactionRequiresLogin = false;
      this.contentFavorited = false;
      this.favoriteStateContentId = '';
      AppStorage.setOrCreate('detailTitleHiddenByScroll', false);
      // 同一个候选仍留在原 ForEach 树中；身份、位移和内容在同一次同步提交交接。
      // 离开的当前正文不卸载，转为反方向邻答：回退时实例键、解析结果与视口都还在，
      // 预览与落地使用同一份正文，不会再从顶部重建。
      this.commitAnswerPanes(prepared, direction);
      this.applyOverscrollOffset(0);
      committed = controller.commitPreparedAnswer(prepared);
      if (committed) { performConfirmHaptic(); }
      this.publishActiveAnswerDocument();
      this.navigatorRevision += 1;
      this.answerPrefetcher?.forget(id);
      this.pruneAnswerNeighbors();
      return committed;
    } catch (_error) {
      if (this.pageActive && epoch === this.answerSwitchEpoch) { this.showAnswerSwitchFailure('暂时无法切换回答，请重试'); }
      return false;
    } finally {
      if (epoch === this.answerSwitchEpoch) {
        try {
          if (!committed) { await this.animateOverscrollTo(0); }
        } catch (_error) {
          // 回弹失败也要解除候选等待和切答锁。
        } finally {
          if (epoch === this.answerSwitchEpoch) {
            if (!committed) {
              // 只作废事务目标，保留已就绪的前后邻答：下次拖动可直接复用，不再重新解析。
              navigator.cancelPreparedMove();
              this.pruneAnswerNeighbors();
            }
            this.answerPanePreparation.cancelWait();
            this.finishAnswerViewportWait(false);
            this.dismissAnswerSwitchWait();
            this.answerSwitchWaitDirection = 0;
            this.applyOverscrollOffset(0);
            this.navigatorBusy = false;
            this.prefetchNeighborAnswers();
          }
        }
      }
    }
  }

  private async commitAnswerSwitch(previous: boolean): Promise<void> {
    await this.applyAnswerMove(previous ? -1 : 1);
  }

  private showAnswerSwitchFailure(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message.length > 0 ? message : '暂时无法切换回答，请重试' });
    } catch (_error) {
      // 提示失败不影响旧正文与事务收尾。
    }
  }

  private finishAnswerViewportWait(ready: boolean): void {
    if (this.answerViewportTimer >= 0) { clearTimeout(this.answerViewportTimer); }
    this.answerViewportTimer = -1;
    const waiter = this.answerViewportWaiter;
    this.answerViewportWaiter = undefined;
    waiter?.(ready);
  }

  private waitForAnswerViewport(): Promise<boolean> {
    if (this.answerViewportWidthVp > 0 && this.answerViewportHeightVp > 0) { return Promise.resolve(true); }
    return new Promise<boolean>((resolve: (ready: boolean) => void): void => {
      this.answerViewportWaiter = resolve;
      this.answerViewportTimer = setTimeout((): void => this.finishAnswerViewportWait(false), 8000);
    });
  }

  /**
   * 作废在途切答事务。
   * `keepCache=true` 用于页面被短暂遮挡（打开评论/图集）：只取消在途请求与待提交事务，
   * **保留已挂载的候选面板与预取缓存**，返回后上下切答仍零等待；默认会一并卸下候选与缓存。
   */
  private invalidateAnswerSwitch(keepCache: boolean = false): void {
    this.answerSwitchEpoch += 1;
    this.answerSwitchWaitDirection = 0;
    this.finishAnswerViewportWait(false);
    this.answerPanePreparation.cancelWait();
    this.dismissAnswerSwitchWait();
    if (!keepCache) {
      this.unmountAnswerCandidate();
    }
    this.answerNavigator?.cancelPreparedMove();
    this.controller?.cancelPreparedAnswer();
    if (keepCache) {
      this.answerPrefetcher?.cancelInFlight();
    } else {
      this.answerPrefetcher?.reset();
    }
    this.navigatorBusy = false;
    this.resetAnswerOverscroll(false);
  }

  /** 整页切换的视口跨度：横向取宽度、纵向取高度；未测得时兜底，避免过渡退化为原地换页。 */
  private answerSwitchExtentVp(): number {
    if (this.answerSwitchMode === 'horizontal') {
      return this.answerViewportWidthVp > 0 ? this.answerViewportWidthVp : 360;
    }
    return this.answerViewportHeightVp > 0 ? this.answerViewportHeightVp : 800;
  }

  /** 整页预览/冻结页沿切换轴的位移（横向 X、纵向 Y）；位移比例随样式变化，见 ReadingTweaks。 */
  private answerSwitchPageTranslate(delta: number): TranslateOptions {
    const horizontal: boolean = this.answerSwitchMode === 'horizontal';
    return answerSwitchTranslateWithBoundary(answerSwitchStyleValue(this.answerSwitchStyle), horizontal, delta, 0);
  }

  /** 切答过渡的跟手比例（0~1）：已过滑距离 / 一页跨度。 */
  private answerSwitchProgress(): number {
    return answerSwitchProgressRatio(this.answerOverscrollOffset, this.answerSwitchExtentVp());
  }

  /** 候选页缩放：只有「新页盖上」样式会变（盖卡片），其余保持 1。 */
  private answerPaneScale(item: LoadedContentDetail): number {
    return answerSwitchPaneScale(answerSwitchStyleValue(this.answerSwitchStyle), this.isDisplayedContent(item),
      this.answerSwitchProgress());
  }

  /** 候选页透明度：只有「淡入淡出」样式会交接透明度；未进入可见态时恒为 0。 */
  private answerPaneOpacity(item: LoadedContentDetail): number {
    return answerSwitchPaneOpacity(answerSwitchStyleValue(this.answerSwitchStyle), this.answerPaneVisible(item),
      this.isDisplayedContent(item), this.answerSwitchProgress());
  }

  /** 预览页问题标题占位高度（vp）：纵向切换不画标题，用正式页实测高度占位；
   * 未测得时按两行（56vp）兜底，避免落地瞬间信息头高度跳变。 */


  /** 过滑偏移动画。UIContext.animateTo 无完成回调，按动画时长兜底结算，
   * 页面销毁/动画被打断时也不会挂住切换流程。 */
  private animateOverscrollTo(target: number): Promise<void> {
    return new Promise<void>((resolve: () => void): void => {
      const duration: number = answerSwitchDurationMs(answerSwitchStyleValue(this.answerSwitchStyle));
      this.getUIContext().animateTo({
        duration: duration,
        curve: Curve.FastOutSlowIn
      }, (): void => {
        this.applyOverscrollOffset(target);
      });
      setTimeout((): void => {
        resolve();
      }, duration + 20);
    });
  }

  private ensureAnswerPrefetcher(): void {
    if (this.kind !== ContentDetailKind.ANSWER || this.answerPrefetcher !== undefined || !this.pageActive) { return; }
    const repository = this.answerPrefetchRepositoryFactory();
    if (repository !== undefined) { this.answerPrefetcher = new AnswerDetailPrefetcher(repository); }
  }

  /**
   * 只预取已知的相邻 ID，不触发分页、不写历史，与前台仓库独立。
   * 前后两答对称准备：已挂载的跳过，仍在准备/未挂载的补拉并预挂载，供拖动时直接跟手露出。
   */
  private prefetchNeighborAnswer(previous: boolean): void {
    if (!this.answerPageVisible() || this.kind !== ContentDetailKind.ANSWER ||
      this.phase !== ContentDetailPhase.READY || this.interactionPending || this.navigatorBusy) { return; }
    this.ensureAnswerPrefetcher();
    const direction = previous ? -1 : 1;
    const id = this.answerNavigator?.peekId(direction);
    if (id === undefined || id === this.activeContentId) { return; }
    if (this.answerNeighborPanes.get(direction)?.value.id === id) { return; }
    const epoch = this.answerSwitchEpoch;
    void this.answerPrefetcher?.request(id, false).then((answer: Answer | undefined): void => {
      if (answer === undefined || answer.id !== id || answer.questionId !== this.answerQuestionId ||
        !this.pageActive || epoch !== this.answerSwitchEpoch || this.navigatorBusy || this.interactionPending ||
        this.answerSwitchMode === 'off' || this.answerOverscrollOffset !== 0 ||
        this.answerNeighborPanes.get(direction)?.value.id === id ||
        this.answerNavigator?.peekId(direction) !== id) { return; }
      const prepared = this.controller?.admitAnswer(answer);
      if (prepared !== undefined) { this.mountAnswerCandidate(prepared, direction); }
    });
  }

  /** 空闲时对称准备前后两答：当前答优先，随后串行拉取两个方向的邻答正文。 */
  private prefetchNeighborAnswers(): void {
    this.prefetchNeighborAnswer(false);
    this.prefetchNeighborAnswer(true);
  }

  /** 按 tanh 阻尼转为过滑偏移：横向模式不依赖正文纵向边界，纵向模式仍要求贴顶/贴底。 */
  private onAnswerOverscrollPanUpdate(event: GestureEvent): void {
    if (this.kind !== ContentDetailKind.ANSWER || this.navigatorBusy || this.answerFabDragging || this.answerSwitchMode === 'off') { return; }
    if (this.bodyTextSelectionActive) {
      // 拖选让位：过滑 pan 与正文拖选并行识别（选词 Text 吞手势只影响互斥仲裁路径），
      // 页顶拖选的位移会在这里被误判为"贴顶继续过滑"直接切走回答。选区通常在长按
      // 建词时已置位（手指未动 pan 不会 start），此处只是兜底；若拖动中途才建立选区，
      // 已累计的偏移立即回位。
      if (this.answerOverscrollOffset !== 0) { this.cancelAnswerOverscrollPan(); }
      this.resetAnswerBoundaryDrag(false);
      return;
    }
    const primaryOffset = this.answerSwitchMode === 'horizontal' ? event.offsetX : event.offsetY;
    const delta = primaryOffset - this.overscrollPanPrevY;
    this.overscrollPanPrevY = primaryOffset;
    if (delta === 0 || this.navigatorBusy) { return; }
    // 正常切答过滑已有位移时沿原路径处理，边界反馈只在无切答偏移时独立激活。
    if (this.answerOverscrollOffset === 0 && this.overscrollRawDrag === 0) {
      if (this.boundaryDirection === 0) {
        this.boundaryDirection = this.answerBoundaryDirection(delta);
      }
      if (this.boundaryDirection !== 0) {
        this.updateAnswerBoundaryDrag(delta);
        return;
      }
    }
    const nextRawDrag = accumulateAnswerSwitchDrag(this.answerSwitchMode, this.overscrollRawDrag,
      this.answerOverscrollOffset, delta, this.contentAtTop, this.contentAtBottom,
      this.navigatorHasPrevious(), this.navigatorHasNext());
    if (nextRawDrag === this.overscrollRawDrag) { return; }
    // 拖动方向确定后补预取对应相邻回答（纵向模式下也只有真正过滑才触发）。
    if (this.overscrollRawDrag === 0 && nextRawDrag !== 0) {
      this.prefetchNeighborAnswer(delta > 0);
    }
    this.overscrollRawDrag = nextRawDrag;
    this.applyOverscrollOffset(dampedOverscrollOffset(this.overscrollRawDrag,
      this.answerSwitchMode === 'horizontal' ? ANSWER_HORIZONTAL_OVERSCROLL_MAX_OFFSET : ANSWER_OVERSCROLL_MAX_OFFSET,
      ANSWER_OVERSCROLL_DAMPING_FACTOR));
    this.ensureAnswerDragCandidate();
  }

  /** 仅在导航器确认首末答后反馈边界，列表尚未就绪时保持静默。 */
  private answerBoundaryDirection(delta: number): number {
    if (delta < 0 && (this.answerSwitchMode === 'horizontal' || this.contentAtBottom)) {
      return this.answerNavigator?.isLastAnswer() ? -1 : 0;
    }
    if (delta > 0 && (this.answerSwitchMode === 'horizontal' || this.contentAtTop)) {
      return this.answerNavigator?.isFirstAnswer() ? 1 : 0;
    }
    return 0;
  }

  /** 边界阻力拖动：只更新独立偏移，不预取、不创建候选、不进入切答提交。 */
  private updateAnswerBoundaryDrag(delta: number): void {
    if (this.boundaryDirection === 0) { return; }
    const next = accumulateAnswerBoundaryDrag(this.boundaryDirection, this.boundaryRawDrag, delta);
    this.boundaryRawDrag = next;
    if (next === 0) {
      this.boundaryDirection = 0;
      this.answerBoundaryOffset = 0;
      return;
    }
    this.answerBoundaryOffset = dampedOverscrollOffset(next, ANSWER_BOUNDARY_OVERSCROLL_MAX_OFFSET,
      ANSWER_BOUNDARY_OVERSCROLL_DAMPING_FACTOR);
  }

  private resetAnswerBoundaryDrag(animated: boolean): void {
    this.boundaryRawDrag = 0;
    this.boundaryDirection = 0;
    if (this.answerBoundaryOffset === 0) { return; }
    if (animated) {
      this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.78) }, (): void => {
        this.answerBoundaryOffset = 0;
      });
    } else {
      this.answerBoundaryOffset = 0;
    }
  }

  private showAnswerBoundaryHint(direction: number): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: direction < 0 ? '已经是最后一个回答' : '已经是第一个回答'
      });
    } catch (_error) {
      // 提示失败不影响正文与手势状态。
    }
  }

  /** 统一写入 overscroll 偏移：纵向广播标题栏淡出，横向广播同轴位移。 */
  private applyOverscrollOffset(value: number): void {
    this.answerOverscrollOffset = value;
    AppStorage.setOrCreate('answerOverscrollActive', value !== 0);
    AppStorage.setOrCreate('answerOverscrollOffset', this.answerSwitchMode === 'horizontal' ? value : 0);
  }

  /** 松手：达到阈值切换回答（顶部过滑切上一答、底部过滑切下一答，无回弹）；否则弹簧回位。 */
  private onAnswerOverscrollPanEnd(): void {
    if (this.boundaryDirection !== 0 || this.boundaryRawDrag !== 0 || this.answerBoundaryOffset !== 0) {
      const direction = this.boundaryDirection !== 0
        ? this.boundaryDirection : (this.answerBoundaryOffset < 0 ? -1 : 1);
      const showHint = Math.abs(this.boundaryRawDrag) >= ANSWER_BOUNDARY_HINT_THRESHOLD &&
        this.answerBoundaryDirection(direction) === direction;
      this.resetAnswerBoundaryDrag(true);
      if (showHint) { this.showAnswerBoundaryHint(direction); }
      return;
    }
    if (this.kind !== ContentDetailKind.ANSWER || this.answerOverscrollOffset === 0) {
      this.overscrollRawDrag = 0;
      return;
    }
    const previous = this.answerOverscrollOffset > 0;
    const triggered = this.answerOverscrollTriggered() && !this.navigatorBusy &&
      (previous ? this.navigatorHasPrevious() : this.navigatorHasNext());
    this.overscrollRawDrag = 0;
    if (triggered) {
      // 保留拖动量，目标接纳并取得视口后再落位提交。
      void this.commitAnswerSwitch(previous);
      return;
    }
    void this.cancelAnswerDrag();
  }

  /** 过滑手势被系统中断：不判定阈值、不触发切换，直接弹簧回位并清零原始拖动量。
   * 系统取消同时作废候选与旧事务，避免晚到的动画继续提交。 */
  private cancelAnswerOverscrollPan(): void {
    this.resetAnswerBoundaryDrag(false);
    if (this.navigatorBusy) { this.invalidateAnswerSwitch(); return; }
    if (this.answerOverscrollOffset === 0) { return; }
    void this.cancelAnswerDrag();
  }

  /** 未达阈值回位：邻答正文保持挂载与就绪，下次拖动不必重新解析或恢复位置。 */
  private async cancelAnswerDrag(): Promise<void> {
    const epoch = ++this.answerSwitchEpoch;
    this.navigatorBusy = true;
    try { await this.animateOverscrollTo(0); } catch (_error) {
    } finally {
      if (epoch === this.answerSwitchEpoch) {
        this.applyOverscrollOffset(0);
        this.overscrollRawDrag = 0;
        this.navigatorBusy = false;
        this.pruneAnswerNeighbors();
        this.prefetchNeighborAnswers();
      }
    }
  }

  /** 切换回答/页面离开时归零 overscroll（animated=false 跳过回弹动画）。 */
  private resetAnswerOverscroll(animated: boolean): void {
    this.resetAnswerBoundaryDrag(animated);
    if (this.answerOverscrollOffset === 0 && this.overscrollRawDrag === 0) {
      this.applyOverscrollOffset(0);
      return;
    }
    this.overscrollRawDrag = 0;
    if (animated) {
      this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.78) }, (): void => {
        this.applyOverscrollOffset(0);
      });
    } else {
      this.applyOverscrollOffset(0);
    }
  }

  private answerOverscrollTriggered(): boolean {
    return Math.abs(this.answerOverscrollOffset) >= this.answerOverscrollTriggerThreshold() /
      Math.min(3, Math.max(0.5, this.answerSwitchSensitivity));
  }

  private answerOverscrollTriggerThreshold(): number {
    return this.answerSwitchMode === 'horizontal'
      ? ANSWER_HORIZONTAL_TRIGGER_THRESHOLD : ANSWER_OVERSCROLL_TRIGGER_THRESHOLD;
  }

  /** 过滑方向对应的预览数据：previous=true 取上一答，否则取下一答。
   * 提交过渡期间返回释放瞬间的快照（导航索引已前进，实时数据会指向另一条回答）。 */














  private canEditExistingAnswer(): boolean {
    const content = this.content;
    const session = this.session;
    const profile = session?.getState().profile;
    return content !== undefined && content.kind === ContentDetailKind.ANSWER &&
      session?.getState().status === SessionStatus.AUTHENTICATED && profile !== undefined &&
      content.value.author?.id === profile.id;
  }

  /** 只从当前已加载、且作者与登录身份精确一致的回答建立一次性编辑种子。 */
  private openExistingAnswerEditor(): void {
    const content = this.content;
    if (!this.canEditExistingAnswer() || content === undefined || content.kind !== ContentDetailKind.ANSWER) {
      return;
    }
    if (!stageAnswerEditSeed(content.value.id, content.value.contentHtml)) {
      return;
    }
    this.navigate({
      name: AppDestinationName.WRITE_ANSWER,
      questionId: content.value.questionId,
      answerId: content.value.id
    });
  }

  @Builder
  private actionMenuSheet() {
    // 阅读设置、分享、复制链接与屏蔽操作集中在详情页半模态菜单。
    Column({ space: $r('app.float.spacing_small') }) {
      Row({ space: $r('app.float.spacing_small') }) {
        Text('更多操作')
          .fontSize($r('app.float.heading_font_size'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(18)
            .fontColor([$r('app.color.primary_text')])
        }
          .id('detail_menu_close')
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .accessibilityText('关闭更多操作')
          .onClick((): void => {
            this.actionMenuShown = false;
          })
      }
      .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        if (this.kind === ContentDetailKind.ANSWER || this.kind === ContentDetailKind.ARTICLE) {
          this.menuQuickAction(this.isCurrentContentSpeaking() ? '停止朗读' : '连续朗读',
            $r('sys.symbol.headphones'), 'detail_menu_speech', this.isCurrentContentSpeaking(), (): void => {
              this.actionMenuShown = false;
              void this.toggleSpeechPlayback();
            })
        }
        this.menuQuickAction('分享', $r('sys.symbol.share'), 'detail_menu_share', false, (): void => {
          this.actionMenuShown = false;
          if (this.shareActionMode === 'copy') {
            this.copyContentLink();
          } else {
            this.shareContentLink();
          }
        })
        this.menuQuickAction('复制链接', $r('sys.symbol.link'), 'detail_menu_copy_link', false, (): void => {
          this.actionMenuShown = false;
          this.copyContentLink();
        })
        if (this.kind === ContentDetailKind.ANSWER || this.kind === ContentDetailKind.ARTICLE) {
          this.menuQuickAction('沉浸阅读', $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
            `content_${this.kind}_detail_immersive`, this.immersiveReading, (): void => {
              this.actionMenuShown = false;
              this.immersiveReading = !this.immersiveReading;
              this.showMenuToast(this.immersiveReading ? '已进入沉浸式，按返回键即可退出' : '已退出沉浸式');
            })
        }
      }
      .width('100%')
      .padding({ top: 8, bottom: 8 })

      if (this.kind === ContentDetailKind.ANSWER || this.kind === ContentDetailKind.ARTICLE) {
        this.menuSettingRow('导出文章 (Markdown、图片、HTML、PDF)', $r('sys.symbol.download'),
          'detail_menu_export', true, this.currentExportSource() !== undefined, (): void => {
            const source = this.currentExportSource();
            if (source === undefined) {
              this.showMenuToast('内容未加载完成');
              return;
            }
            this.activeExportSource = source;
            this.actionMenuShown = false;
          })

        this.menuSettingRow('分享 Markdown 正文', $r('sys.symbol.share'),
          'detail_menu_share_markdown', true, this.currentExportSource() !== undefined, (): void => {
            this.actionMenuShown = false;
            void this.shareCurrentMarkdownBody();
          })
      }

      if (this.kind === ContentDetailKind.ANSWER) {
        this.menuSettingRow('切换到连续阅读', $r('sys.symbol.list_bullet'), 'detail_menu_continuous_reading',
          true, true, (): void => {
            const content = this.content;
            if (content === undefined || content.kind !== ContentDetailKind.ANSWER) {
              return;
            }
            this.actionMenuShown = false;
            const context = getAbilityContext();
            if (context !== undefined) {
              void new AppPreferencesStore(context).saveAnswerReadingMode('continuous')
                .catch((_error: Error): void => {});
            }
            AppStorage.setOrCreate('answerReadingMode', 'continuous');
            this.navigate({ name: AppDestinationName.CONTINUOUS_ANSWER,
              questionId: content.value.questionId, answerId: content.value.id });
          })
      }

      this.menuSettingRow('外观与阅读体验', $r('sys.symbol.eye'), 'detail_menu_appearance_settings',
        true, true, (): void => {
          this.actionMenuShown = false;
          this.navigate({ name: AppDestinationName.APPEARANCE_SETTINGS });
        })

      Column() {
        if (this.content !== undefined && contentAuthorName(this.content).length > 0) {
          this.menuSettingRow('屏蔽作者', $r('sys.symbol.person'), `${this.kind}_block_author`,
            false, !this.blockingBusy && this.blockingAction !== undefined, (): void => {
              const author = this.content?.value.author;
              if (author !== undefined) {
                this.actionMenuShown = false;
                this.pendingUserBlock = { userId: author.id, userName: author.name };
              }
            })
        }
        this.menuSettingRow('屏蔽关键词', $r('sys.symbol.eye_slash'), `${this.kind}_block_keyword`,
          false, !this.blockingBusy && this.blockingAction !== undefined, (): void => {
            this.actionMenuShown = false;
            this.keywordBlockInput = '';
            this.keywordBlockVisible = true;
          })
      }
      .width('100%')
      .margin({ top: 8 })
      .backgroundColor($r('app.color.control_background'))
      .borderRadius($r('app.float.card_radius'))
    }
    .id('detail_menu_sheet')
    .width('100%')
    .padding($r('app.float.spacing_medium'))
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      this.actionMenuWidth = Number(newArea.width);
    })
  }

  private menuQuickActionWidth(): string {
    const fontScale = getAbilityContext()?.config.fontSizeScale ?? 1;
    // 菜单字号只跟随系统字体；正文字号不影响菜单布局。
    return fontScale > 1.2 || this.actionMenuWidth < 360 ? '50%' : '25%';
  }

  @Builder
  private menuQuickAction(label: string, icon: Resource, testId: string, active: boolean, action: () => void) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Column({ space: 8 }) {
        Stack() {
          SymbolGlyph(icon)
            .fontSize(24)
            .fontColor([active ? onThemeColor(this.resolvedThemeColor) : this.resolvedThemeColor])
        }
        .width(48)
        .height(48)
        .borderRadius(24)
        .backgroundColor(active ? this.resolvedThemeColor : $r('app.color.control_background'))
        Text(label)
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor($r('app.color.primary_text'))
          .textAlign(TextAlign.Center)
          .width('100%')
      }
      .width('100%')
    }
    .id(testId)
    .width(this.menuQuickActionWidth())
    .padding({ top: 8, bottom: 8, left: 4, right: 4 })
    .backgroundColor(Color.Transparent)
    .borderRadius($r('app.float.card_radius'))
    .accessibilityText(label)
    .onClick(action)
  }

  @Builder
  private menuSettingRow(label: string, icon: Resource, testId: string, accent: boolean,
    enabled: boolean, action: () => void) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 12 }) {
        SymbolGlyph(icon)
          .fontSize(22)
          .fontColor([accent ? this.resolvedThemeColor : $r('app.color.secondary_text')])
        Text(label)
          .fontSize($r('app.float.body_font_size'))
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
        if (accent) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([$r('app.color.secondary_text')])
        }
      }
      .width('100%')
    }
    .id(testId)
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ top: 14, bottom: 14, left: 16, right: 16 })
    .backgroundColor($r('app.color.control_background'))
    .borderRadius($r('app.float.card_radius'))
    .enabled(enabled)
    .accessibilityText(label)
    .onClick(action)
  }

  /** 双击动作询问面板（对齐上游 showDoubleTapActionDialog）：每项保存偏好并立即执行该动作。 */
  @Builder
  private doubleTapAskSheet() {
    Column({ space: $r('app.float.spacing_small') }) {
      Text('设置双击正文动作')
        .fontSize($r('app.float.heading_font_size'))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.primary_text'))
        .width('100%')
      Text('选择以后双击正文时默认执行的动作。选择后会立即保存到设置，你也可以稍后在设置中修改。')
        .fontSize($r('app.float.secondary_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .width('100%')
      Button('设为无操作', { type: ButtonType.Normal, stateEffect: true })
        .id('answer_double_tap_none')
        .width('100%')
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.primary_text'))
        .backgroundColor($r('app.color.control_background'))
        .borderRadius($r('app.float.card_radius'))
        .onClick((): void => {
          this.doubleTapAskSheetShown = false;
          this.saveAnswerDoubleTapAction(AnswerDoubleTapAction.NONE);
        })
      Button('设为点赞', { type: ButtonType.Normal, stateEffect: true })
        .id('answer_double_tap_vote_up')
        .enabled(this.kind !== ContentDetailKind.QUESTION)
        .width('100%')
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.primary_text'))
        .backgroundColor($r('app.color.control_background'))
        .borderRadius($r('app.float.card_radius'))
        .onClick((): void => {
          this.doubleTapAskSheetShown = false;
          this.saveAnswerDoubleTapAction(AnswerDoubleTapAction.VOTE_UP);
          performConfirmHaptic();
          this.voteUpFromBodyDoubleTap();
        })
      Button('设为打开评论区', { type: ButtonType.Normal, stateEffect: true })
        .id('answer_double_tap_open_comments')
        .width('100%')
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.primary_text'))
        .backgroundColor($r('app.color.control_background'))
        .borderRadius($r('app.float.card_radius'))
        .onClick((): void => {
          this.doubleTapAskSheetShown = false;
          this.saveAnswerDoubleTapAction(AnswerDoubleTapAction.OPEN_COMMENTS);
          performConfirmHaptic();
          this.openComments();
        })
      Button('设为开关沉浸式', { type: ButtonType.Normal, stateEffect: true })
        .id('answer_double_tap_toggle_immersive')
        .width('100%')
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.primary_text'))
        .backgroundColor($r('app.color.control_background'))
        .borderRadius($r('app.float.card_radius'))
        .onClick((): void => {
          this.doubleTapAskSheetShown = false;
          this.saveAnswerDoubleTapAction(AnswerDoubleTapAction.TOGGLE_IMMERSIVE);
          this.immersiveReading = !this.immersiveReading;
        })
    }
    .id('answer_double_tap_sheet')
    .width('100%')
    .padding($r('app.float.spacing_medium'))
  }

  private showMenuToast(message: string): void {
    if (message.length > 0) {
      this.getUIContext().getPromptAction().showToast({ message: message });
    }
  }

  private currentExportSource(): ArticleExportSource | undefined {
    const content = this.content;
    if (content === undefined) {
      return undefined;
    }
    if (content.kind === ContentDetailKind.ANSWER) {
      return exportSourceFromAnswer(content.value, contentContextTitle(content));
    }
    if (content.kind === ContentDetailKind.ARTICLE) {
      return exportSourceFromArticle(content.value);
    }
    return undefined;
  }

  private async shareCurrentMarkdownBody(): Promise<void> {
    const source = this.currentExportSource();
    if (source === undefined) {
      this.showMenuToast('内容未加载完成');
      return;
    }
    const context = getAbilityContext();
    if (context === undefined) {
      this.showMenuToast('当前没有可用于分享的活动窗口，请返回应用后重试');
      return;
    }
    try {
      const outcome = await this.articleExportService.shareMarkdown(context, source);
      if (outcome === ExportDeliveryOutcome.SAVED) {
        this.showMenuToast('已打开系统分享面板');
      }
    } catch (_error) {
      this.showMenuToast('分享 Markdown 正文失败，请重试');
    }
  }

  @Builder
  private articleExportSheetBuilder() {
    if (this.activeExportSource !== undefined) {
      ArticleExportSheet({
        source: this.activeExportSource,
        commentRepositoryFactory: this.hotCommentRepositoryFactory,
        onExportingChanged: (exporting: boolean): void => {
          this.exportSheetBusy = exporting;
        },
        onDismiss: (): void => {
          this.exportSheetShown = false;
        }
      })
    }
  }

  private copyContentLink(): void {
    const content = this.content;
    if (content === undefined) {
      return;
    }
    const url = content.value.url;
    if (url.trim().length === 0) {
      return;
    }
    try {
      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
      pasteboard.getSystemPasteboard().setData(pasteData).then((): void => {
        this.showMenuToast('已复制链接');
      }).catch((_error: Error): void => {
        this.showMenuToast('复制失败，请重试');
      });
    } catch (_error) {
      this.showMenuToast('复制失败，请重试');
    }
  }

  /**
   * 朗读胶囊对齐：外缘与收藏/评论/更多胶囊对齐——胶囊在右侧时右缘对齐，智感握姿换到左侧时左缘对齐。
   * 两侧缩进取自操作胶囊相对本行的位置（GlassCapsule 上报的就是玻璃外缘）。
   */
  private updateReadingCapsuleInsets(): void {
    const row = this.readingCapsuleRowArea;
    const target = this.gripFollowActions && this.gripIsLeftHand() ? this.bottomActionLeftArea :
      this.bottomActionRightArea;
    if (row === undefined || target === undefined) {
      return;
    }
    const rowX = Number(row.globalPosition.x ?? 0);
    const rowWidth = Number(row.width);
    const targetX = Number(target.globalPosition.x ?? 0);
    const targetWidth = Number(target.width);
    if (!(rowWidth > 0) || !(targetWidth > 0)) {
      return;
    }
    const start = Math.max(0, targetX - rowX);
    const end = Math.max(0, rowX + rowWidth - (targetX + targetWidth));
    if (Math.abs(start - this.readingCapsuleInsetStartVp) > 0.5) {
      this.readingCapsuleInsetStartVp = start;
    }
    if (Math.abs(end - this.readingCapsuleInsetEndVp) > 0.5) {
      this.readingCapsuleInsetEndVp = end;
    }
  }

  private readingSessionActive(): boolean {
    const _tick = this.readingPlayerTick;
    return hasReadingSession();
  }

  private isCurrentContentSpeaking(): boolean {
    const _tick = this.readingPlayerTick;
    const kind = this.kind === ContentDetailKind.ANSWER ? ReadingContentKind.ANSWER :
      (this.kind === ContentDetailKind.ARTICLE ? ReadingContentKind.ARTICLE : ReadingContentKind.QUESTION);
    return isReadingItem(kind, this.activeContentId);
  }

  /** 正在朗读本篇则停止；否则从本篇开始连续朗读（按点开时的来源列表或问题回答顺序续读）。 */
  private async toggleSpeechPlayback(): Promise<void> {
    const content = this.content;
    if (content === undefined) {
      return;
    }
    if (this.isCurrentContentSpeaking()) {
      stopReading();
      this.showMenuToast('已停止朗读');
      return;
    }
    try {
      const failure = await startReadingFrom(contentReadingItem(this.activeContentId, content));
      // 成功后由播放胶囊显示状态。
      if (failure.length > 0) {
        this.showMenuToast(failure);
      }
    } catch (_error) {
      this.showMenuToast('朗读启动失败，请稍后重试');
    }
  }

  /** 详情分享只交给 HarmonyOS 系统面板，且仅传通过平台白名单校验的内容 URL。 */
  private shareContentLink(): void {
    const content = this.content;
    const context = getAbilityContext();
    if (content === undefined || context === undefined || content.value.url.trim().length === 0) {
      this.showMenuToast('暂时无法打开分享面板');
      return;
    }
    const contextTitle = contentContextTitle(content);
    const payload: ShareTextPayload = {
      kind: SharePayloadKind.TEXT,
      title: contextTitle.length > 0 ? contextTitle : contentDetailPageTitle(content.kind),
      summary: contentShareSummary(content),
      contentUrl: content.value.url,
      thumbnailUrl: contentShareThumbnailUrl(content)
    };
    createSystemShareService(context).share(payload).then((outcome: ShareOutcome): void => {
      this.showMenuToast(outcome === ShareOutcome.CANCELLED ? '' : '已打开系统分享面板');
    }).catch((): void => {
      this.showMenuToast('暂时无法打开分享面板');
    });
  }

  /** 文章话题胶囊流（对齐上游 "# 名称" FilterChip；点击经搜索页进入话题，与问题页话题一致）。 */
  @Builder
  private articleTopicsFlow(topics: Array<QuestionTopicSummary>) {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(topics, (topic: QuestionTopicSummary): void => {
        Button(`# ${topic.name}`, { type: ButtonType.Normal, stateEffect: true })
          .id(`article_topic_${topic.id}`)
          .height(30)
          .fontSize($r('app.float.caption_font_size'))
          .fontColor($r('app.color.secondary_text'))
          .backgroundColor($r('app.color.surface_background'))
          .borderRadius(15)
          .border({ width: 1, color: $r('app.color.secondary_text'), radius: 15 })
          .margin({ right: 8, bottom: 8 })
          .onClick((): void => this.navigate({ name: AppDestinationName.SEARCH, query: topic.name }))
      }, (topic: QuestionTopicSummary): string => topic.id)
    }
    .id('article_detail_topics')
    .width('100%')
  }

  @Builder
  private endorsementFlow(endorsements: Array<AnswerEndorsementDisplay>) {
    // P3-9-D1：认可徽章流（对齐上游 FlowRow 胶囊）；用 Flex 换行近似流式布局。
    Flex({ wrap: FlexWrap.Wrap, direction: FlexDirection.Row }) {
      ForEach(endorsements, (endorsement: AnswerEndorsementDisplay) => {
        Row({ space: 4 }) {
          // 前导 # 图标（上游 zhicon_icon_24_chat_bubble_hash_fill → Tag 图标）。
          if ((endorsement.leadingIconKey ?? '').indexOf('hash') >= 0) {
            Text('#')
              .fontSize($r('app.float.caption_font_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor(endorsementTextColor(endorsement))
          }
          Text(endorsement.text)
            .fontSize($r('app.float.caption_font_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(endorsementTextColor(endorsement))
            .maxLines(1)
          // 尾随箭头（上游 arrow_right / arrow_down 图片键）。
          if ((endorsement.trailingIconKey ?? '').indexOf('arrow_down') >= 0) {
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(14)
              .fontColor([endorsementTextColor(endorsement)])
          } else if ((endorsement.trailingIconKey ?? '').indexOf('arrow_right') >= 0) {
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(14)
              .fontColor([endorsementTextColor(endorsement)])
          }
        }
        .alignItems(VerticalAlign.Center)
        .padding({
          left: 10,
          right: 10,
          top: 5,
          bottom: 5
        })
        .borderRadius(16)
        .backgroundColor(endorsementBackgroundColor(endorsement))
        .margin({ right: $r('app.float.spacing_small'), bottom: $r('app.float.spacing_small') })
      }, (endorsement: AnswerEndorsementDisplay): string => endorsement.text)
    }
    .id(`content_${this.kind}_detail_endorsements`)
    .width('100%')
  }

  @Builder
  private voteUpAction() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {

      Row({ space: 4 }) {
        SymbolGlyph(this.voteState === ContentVoteState.UP
            ? $r('sys.symbol.arrowtriangle_left_fill')
            : $r('sys.symbol.arrowtriangle_left'))
          .fontSize('20vp')
          .fontColor([this.resolvedThemeColor])
          .rotate({ x: 0, y: 0, z: 1, angle: 90 })
        if (!this.compactDetailActions()) {
          Text(`${this.voteupCount}`)
            .fontSize($r('app.float.secondary_font_size'))
            .fontWeight(this.voteState === ContentVoteState.UP ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.resolvedThemeColor)
        }
      }
      .padding({ left: 8, right: 8, top: 8, bottom: 8 })
    }
    .id(`${this.kind}_vote_up`)
    .accessibilityText(`赞同 ${this.voteupCount}，${this.voteState === ContentVoteState.UP ? '已赞同' : '未赞同'}`)
    .backgroundColor(Color.Transparent)
    .lightUpEffect(1)
    .enabled(!this.interactionPending)
    .onClick((): void => {
      this.voteController?.toggleVote(true);
    })
  }

  @Builder
  private voteDownAction() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {

      Row({ space: 4 }) {
        // 左三角旋转 -90°（逆时针）得到向下方向；选中实心、未选中描边。
        SymbolGlyph(this.voteState === ContentVoteState.DOWN
            ? $r('sys.symbol.arrowtriangle_left_fill')
            : $r('sys.symbol.arrowtriangle_left'))
          .fontSize('20vp')
          .fontColor([this.resolvedThemeColor])
          .rotate({ x: 0, y: 0, z: 1, angle: -90 })
      }
      .padding({ left: 8, right: 8, top: 8, bottom: 8 })
    }
    .id(`${this.kind}_vote_down`)
    .accessibilityText(this.voteState === ContentVoteState.DOWN ? '已反对' : '反对')
    .backgroundColor(Color.Transparent)
    .lightUpEffect(1)
    .enabled(!this.interactionPending)
    .onClick((): void => {
      this.voteController?.toggleVote(false);
    })
  }

  @Builder
  private followQuestionAction() {
    // 对齐回答详情页底部动作语言：透明背景 + 符号 + 次要色文字，玻璃胶囊由外层承载。
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 4 }) {
        SymbolGlyph(this.following ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
          .fontSize('20vp')
          .fontColor([this.following ? this.resolvedThemeColor : $r('app.color.secondary_text')])
        Text(this.compactDetailActions() ? (this.following ? '已关注' : '关注')
          : (this.following ? `已关注 ${this.followerCount}` : `关注问题 ${this.followerCount}`))
          .fontSize($r('app.float.secondary_font_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.following ? this.resolvedThemeColor : $r('app.color.secondary_text'))
      }
      .padding({ left: 6, right: 6, top: 8, bottom: 8 })
    }
      .id('question_follow')
      .constraintSize({ minHeight: 36 })
      .accessibilityText(`${this.following ? '已关注' : '关注问题'}，${this.followerCount} 人关注`)
      .backgroundColor(Color.Transparent)
      .enabled(!this.interactionPending)
      .onClick((): void => {
        this.followController?.toggleFollow();
      })
  }

  @Builder
  private interactionStatusRow() {
    Row({ space: $r('app.float.spacing_small') }) {
      Text(this.interactionErrorMessage)
        .id(`${this.kind}_interaction_status`)
        .fontSize($r('app.float.secondary_font_size'))
        .fontColor($r('app.color.error_text'))
        .layoutWeight(1)
      if (this.interactionRequiresLogin) {
        Button('去登录')
          .backgroundColor(this.resolvedThemeColor)
          .fontColor(onThemeColor(this.resolvedThemeColor))
          .id(`${this.kind}_interaction_login`)
          .fontSize($r('app.float.secondary_font_size'))
          .onClick((): void => {
            this.navigate({ name: AppDestinationName.LOGIN });
          })
      }
    }
    .width('100%')
  }

  private applyState(state: ContentDetailViewState): void {
    if (state.content?.kind === ContentDetailKind.ANSWER && this.answerQuestionId !== state.content.value.questionId) {
      this.answerPrefetcher?.reset();
      if (this.answerQuestionId.length > 0) {
        this.invalidateAnswerSwitch();
        this.answerNavigator?.dispose();
        this.answerNavigator = undefined;
      }
      this.answerQuestionId = state.content.value.questionId;
    }
    if (state.phase !== ContentDetailPhase.READY) { this.resetHotComments(); }
    this.phase = state.phase;
    this.content = state.content;
    this.segmentInfos = this.extractSegmentInfos(state.content);
    if (state.phase === ContentDetailPhase.READY && state.content?.kind === ContentDetailKind.ANSWER) {
      const key = this.answerDocumentKey(state.content);
      if (!this.answerPanes.some((pane: LoadedContentDetail): boolean => this.answerDocumentKey(pane) === key)) {
        // 不是本页已挂载的当前正文（首次加载/重载/外部换答）：邻答随之作废，从单页重建。
        this.answerNeighborPanes.clear();
        this.publishAnswerPanes(state.content);
      }
      this.publishActiveAnswerDocument();
    } else if (this.kind === ContentDetailKind.ANSWER) {
      this.answerNeighborPanes.clear();
      this.setAnswerPanes([]);
    }
    this.errorMessage = state.errorMessage ?? '';
    this.requiresLogin = state.requiresLogin;
    this.openedRecordPhase = state.openedRecordPhase;
    if (state.phase === ContentDetailPhase.READY && state.content !== undefined) {
      this.refreshContentFavoriteState();
      this.refreshHotComments(state.content);
      // 导航器先就位再预取：信息流直达时首次 READY 还没有导航器（列表是异步拉的），
      // 先创建它，peekId(-1)/peekId(1) 才有取值来源；列表到货后 onStateChange 里还会补一次。
      if (state.content.kind === ContentDetailKind.ANSWER && this.answerNavigator === undefined) {
        this.ensureAnswerNavigator(state.content.value.questionId);
      }
      // 回答正文就绪：下一个回答 → 当前回答评论（首屏即热评）→ 下一个回答评论；
      // 不预取上一个回答与问题，并把「当前答 ±1」设为钉住窗口。
      if (state.content.kind === ContentDetailKind.ANSWER) {
        preloadService().prefetchOnAnswerOpened(this.answerNavigator?.peekId(-1), this.activeContentId,
          this.answerNavigator?.peekId(1));
      }
      this.activateInteraction(state.content);
      if (state.content.kind === ContentDetailKind.QUESTION) {
        publishQuestionTitle({ id: this.activeContentId, title: state.content.value.title, scrolled: this.questionScrolled });
      }
      if (state.content.kind === ContentDetailKind.ANSWER) {
        this.syncAnswerTitle();
      }
      if (state.content.kind === ContentDetailKind.ARTICLE) {
        publishArticleTitle({
          id: this.contentId,
          title: contentContextTitle(state.content),
          authorName: contentAuthorName(state.content),
          authorAvatarUrl: contentAuthorAvatarUrl(state.content),
          authorBadgeIconUrl: contentAuthorBadge(state.content)?.iconUrl ?? '',
          scrolled: this.articleTitleScrolled
        });
      }
      // 正文就绪后对称预取前后两答：用户停留期间后台拉完，第一次拖动即可直接跟手露出。
      if (state.content.kind === ContentDetailKind.ANSWER) {
        this.prefetchNeighborAnswers();
      }
    }
  }

  /** 信息流直达的回答页没有暂存导航器：按回答归属问题自建（对齐上游 ArticleViewModel）。 */
  private ensureAnswerNavigator(questionId: string): void {
    const repository = this.questionAnswerFeedFactory();
    if (repository === undefined) { return; }
    this.answerNavigator = new QuestionAnswerNavigator(questionId, this.activeContentId, undefined, repository,
      (): void => {
        this.navigatorRevision += 1;
        // 回答列表到货/分页后才拿得到相邻回答 id，此时补一次前后邻答预取与逐级预取。
        this.prefetchNeighborAnswers();
        const navigator = this.answerNavigator;
        if (navigator !== undefined) {
          preloadService().prefetchOnAnswerOpened(navigator.peekId(-1), this.activeContentId, navigator.peekId(1));
        }
      });
  }

  private activateInteraction(content: LoadedContentDetail): void {
    if (content.kind === ContentDetailKind.QUESTION) {
      if (this.followController !== undefined || this.followRepository === undefined || this.session === undefined) {
        return;
      }
      const repository = this.followRepository;
      const session = this.session;
      const contentId = this.activeContentId;
      this.followController = new FollowController(
        repository,
        session,
        (follow: boolean): Promise<FollowMutationResult> => repository.followQuestion(contentId, follow),
        (state: FollowViewState): void => this.applyFollowState(state)
      );
      this.followController.activate();
      this.followController.applyInitial(content.value.isFollowing ?? false, content.value.followerCount);
    } else {
      if (this.voteController !== undefined || this.voteRepository === undefined || this.session === undefined) {
        return;
      }
      this.voteController = new ContentVoteController(
        this.voteRepository,
        this.session,
        this.kind,
        this.activeContentId,
        (state: ContentVoteViewState): void => this.applyVoteState(state)
      );
      this.voteController.activate();
      this.voteController.applyInitial(content);
    }
  }

  private applyVoteState(state: ContentVoteViewState): void {
    // 互动开始和结束均作废快照，防止切回本答时旧赞同/感谢状态回流。
    if (state.pending !== this.interactionPending) { this.invalidateAnswerSwitch(); }
    this.voteState = state.voteState;
    this.voteupCount = state.voteupCount;
    this.thanked = state.thanked;
    this.thanksCount = state.thanksCount;
    this.interactionPending = state.pending;
    this.interactionErrorMessage = state.errorMessage ?? '';
    this.interactionRequiresLogin = state.requiresLogin;
    if (!state.pending) { this.prefetchNeighborAnswers(); }
  }

  private applyFollowState(state: FollowViewState): void {
    this.following = state.following;
    this.followerCount = state.followerCount;
    this.interactionPending = state.pending;
    this.interactionErrorMessage = state.errorMessage ?? '';
    this.interactionRequiresLogin = state.requiresLogin;
  }

  /** 互动状态机激活后，信息头与底栏使用同一份实时计数；初次加载前保留接口原始值。 */
  private displayedContentStatistics(content: LoadedContentDetail): string {
    if (!this.isDisplayedContent(content)) { return contentStatistics(content); }
    return contentStatistics(content,
      this.voteController === undefined ? undefined : this.voteupCount,
      this.followController === undefined ? undefined : this.followerCount);
  }
}

@Component
export struct QuestionDetailPage {
  questionAnswerFeedFactory: () => QuestionAnswerFeedRepository | undefined = () => undefined;
  contentId: string = '';
  repository: ContentRepository | undefined = undefined;
  /** 推荐阅读卡片站内元数据仓库：赞同/评论计数与资源类型（正文 link-card 展示）。 */
  linkCardMetaRepository: LinkCardMetaRepository | undefined = undefined;
  openedContentStore: OpenedContentStore | undefined = undefined;
  /** 阅读历史上云仓库（对齐上游 addReadHistory；未配置或游客态时不上报）。 */
  historyUploader: ReadHistoryUploadRepository | undefined = undefined;
  rules: BlockingRuleGateway | undefined = undefined;
  history: BlockedFeedHistoryGateway | undefined = undefined;
  voteRepository: VoteRepository | undefined = undefined;
  /** 他人划线点赞/取消点赞仓库（对接知乎 segment_reaction 接口）。 */
  segmentReactionRepository: SegmentReactionRepository | undefined = undefined;
  followRepository: FollowRepository | undefined = undefined;
  collectionRepository: CollectionRepository | undefined = undefined;
  commentRepository: CommentRepository | undefined = undefined;
  session: LoginSessionGateway | undefined = undefined;
  navigate: (destination: AppDestination) => void = (_destination: AppDestination): void => {
  };
  onBack: () => void = (): void => {
  };

  build() {
    ContentDetailPage({
      kind: ContentDetailKind.QUESTION,
      questionAnswerFeedFactory: this.questionAnswerFeedFactory,
      contentId: this.contentId,
      repository: this.repository,
      linkCardMetaRepository: this.linkCardMetaRepository,
      openedContentStore: this.openedContentStore,
      historyUploader: this.historyUploader,
      rules: this.rules,
      history: this.history,
      voteRepository: this.voteRepository,
      followRepository: this.followRepository,
      collectionRepository: this.collectionRepository,
      commentRepository: this.commentRepository,
      session: this.session,
      navigate: this.navigate,
      onBack: this.onBack,
      segmentReactionRepository: this.segmentReactionRepository
    })
  }
}

@Component
export struct AnswerDetailPage {
  hotCommentRepositoryFactory: () => CommentRepository | undefined = () => undefined;
  answerPrefetchRepositoryFactory: () => ContentRepository | undefined = () => undefined;
  questionAnswerFeedFactory: () => QuestionAnswerFeedRepository | undefined = () => undefined;
  contentId: string = '';
  repository: ContentRepository | undefined = undefined;
  /** 推荐阅读卡片站内元数据仓库：赞同/评论计数与资源类型（正文 link-card 展示）。 */
  linkCardMetaRepository: LinkCardMetaRepository | undefined = undefined;
  openedContentStore: OpenedContentStore | undefined = undefined;
  /** 阅读历史上云仓库（对齐上游 addReadHistory；未配置或游客态时不上报）。 */
  historyUploader: ReadHistoryUploadRepository | undefined = undefined;
  rules: BlockingRuleGateway | undefined = undefined;
  history: BlockedFeedHistoryGateway | undefined = undefined;
  voteRepository: VoteRepository | undefined = undefined;
  /** 他人划线点赞/取消点赞仓库（对接知乎 segment_reaction 接口）。 */
  segmentReactionRepository: SegmentReactionRepository | undefined = undefined;
  followRepository: FollowRepository | undefined = undefined;
  collectionRepository: CollectionRepository | undefined = undefined;
  commentRepository: CommentRepository | undefined = undefined;
  session: LoginSessionGateway | undefined = undefined;
  navigate: (destination: AppDestination) => void = (_destination: AppDestination): void => {
  };
  onBack: () => void = (): void => {
  };

  build() {
    ContentDetailPage({
      kind: ContentDetailKind.ANSWER,
      questionAnswerFeedFactory: this.questionAnswerFeedFactory,
      contentId: this.contentId,
      repository: this.repository,
      answerPrefetchRepositoryFactory: this.answerPrefetchRepositoryFactory,
      hotCommentRepositoryFactory: this.hotCommentRepositoryFactory,
      linkCardMetaRepository: this.linkCardMetaRepository,
      openedContentStore: this.openedContentStore,
      historyUploader: this.historyUploader,
      rules: this.rules,
      history: this.history,
      voteRepository: this.voteRepository,
      followRepository: this.followRepository,
      collectionRepository: this.collectionRepository,
      commentRepository: this.commentRepository,
      session: this.session,
      navigate: this.navigate,
      onBack: this.onBack,
      segmentReactionRepository: this.segmentReactionRepository
    })
  }
}

@Component
export struct ArticleDetailPage {
  hotCommentRepositoryFactory: () => CommentRepository | undefined = () => undefined;
  contentId: string = '';
  repository: ContentRepository | undefined = undefined;
  /** 推荐阅读卡片站内元数据仓库：赞同/评论计数与资源类型（正文 link-card 展示）。 */
  linkCardMetaRepository: LinkCardMetaRepository | undefined = undefined;
  openedContentStore: OpenedContentStore | undefined = undefined;
  /** 阅读历史上云仓库（对齐上游 addReadHistory；未配置或游客态时不上报）。 */
  historyUploader: ReadHistoryUploadRepository | undefined = undefined;
  rules: BlockingRuleGateway | undefined = undefined;
  history: BlockedFeedHistoryGateway | undefined = undefined;
  voteRepository: VoteRepository | undefined = undefined;
  /** 他人划线点赞/取消点赞仓库（对接知乎 segment_reaction 接口）。 */
  segmentReactionRepository: SegmentReactionRepository | undefined = undefined;
  followRepository: FollowRepository | undefined = undefined;
  collectionRepository: CollectionRepository | undefined = undefined;
  commentRepository: CommentRepository | undefined = undefined;
  session: LoginSessionGateway | undefined = undefined;
  navigate: (destination: AppDestination) => void = (_destination: AppDestination): void => {
  };
  onBack: () => void = (): void => {
  };

  build() {
    ContentDetailPage({
      kind: ContentDetailKind.ARTICLE,
      contentId: this.contentId,
      repository: this.repository,
      hotCommentRepositoryFactory: this.hotCommentRepositoryFactory,
      linkCardMetaRepository: this.linkCardMetaRepository,
      openedContentStore: this.openedContentStore,
      historyUploader: this.historyUploader,
      rules: this.rules,
      history: this.history,
      voteRepository: this.voteRepository,
      followRepository: this.followRepository,
      collectionRepository: this.collectionRepository,
      commentRepository: this.commentRepository,
      session: this.session,
      navigate: this.navigate,
      onBack: this.onBack,
      segmentReactionRepository: this.segmentReactionRepository
    })
  }
}


export function contentTitle(content: LoadedContentDetail): string {
  switch (content.kind) {
    case ContentDetailKind.QUESTION:
      return content.value.title;
    case ContentDetailKind.ANSWER:
      return '回答';
    case ContentDetailKind.ARTICLE:
      return content.value.title;
  }
}

export function contentDetailPageTitle(kind: ContentDetailKind): string {
  switch (kind) {
    case ContentDetailKind.QUESTION:
      return '问题';
    case ContentDetailKind.ANSWER:
      return '回答';
    case ContentDetailKind.ARTICLE:
      return '文章';
  }
}

/** 详情正文信息头的主标题：回答使用所属问题，问题/文章使用自身标题。 */
export function contentContextTitle(content: LoadedContentDetail): string {
  if (content.kind === ContentDetailKind.ANSWER) {
    return content.value.questionTitle?.trim() ?? '';
  }
  return contentTitle(content).trim();
}

/** 分享面板摘要：回答/文章用正文摘录，问题与缺失时用固定文案。 */
export function contentShareSummary(content: LoadedContentDetail): string {
  if (content.kind === ContentDetailKind.ANSWER || content.kind === ContentDetailKind.ARTICLE) {
    const excerpt = content.value.excerpt.trim();
    if (excerpt.length > 0) {
      return excerpt;
    }
  }
  return '来自知乎Plus的受信内容链接';
}

/** 分享卡片缩略图：仅接受受信 zhimg 头像 URL，其余返回 undefined（卡片退回默认图标）。 */
export function contentShareThumbnailUrl(content: LoadedContentDetail): string | undefined {
  const url = contentAuthorAvatarUrl(content);
  return /^https:\/\/(?:pic|pica|picx|pic[0-9]+)\.zhimg\.com\//.test(url) ? url : undefined;
}

export function contentHtml(content: LoadedContentDetail): string {
  switch (content.kind) {
    case ContentDetailKind.QUESTION:
      return content.value.detailHtml;
    case ContentDetailKind.ANSWER:
    case ContentDetailKind.ARTICLE:
      return content.value.contentHtml;
  }
}

/** 详情页内容转朗读队列条目。 */
export function contentReadingItem(id: string, content: LoadedContentDetail): ReadingQueueItem {
  if (content.kind === ContentDetailKind.ANSWER) {
    return { kind: ReadingContentKind.ANSWER, id: id, title: contentContextTitle(content),
      author: contentAuthorName(content).trim(), questionId: content.value.questionId };
  }
  return { kind: content.kind === ContentDetailKind.ARTICLE ? ReadingContentKind.ARTICLE : ReadingContentKind.QUESTION,
    id: id, title: contentContextTitle(content), author: contentAuthorName(content).trim(), questionId: '' };
}

export function contentEmptyMessage(content: LoadedContentDetail): string {
  if (content.kind === ContentDetailKind.QUESTION) {
    return '问题暂时没有补充说明';
  }
  const excerpt = content.value.excerpt.trim();
  return excerpt.length > 0 ? excerpt : '正文为空';
}

export function contentAuthorName(content: LoadedContentDetail): string {
  return content.value.author?.name ?? '';
}

export function contentAuthorHeadline(content: LoadedContentDetail): string {
  return content.value.author?.headline?.trim() ?? '';
}

/** 答主头像 URL：http 归一化为 https，缺失或不受信返回空串（走首字占位）。 */
export function contentAuthorAvatarUrl(content: LoadedContentDetail): string {
  const raw = content.value.author?.avatarUrl?.trim() ?? '';
  const url = raw.startsWith('http://') ? `https://${raw.substring(7)}` : raw;
  if (!/^https:\/\/[A-Za-z0-9.-]+/.test(url)) {
    return '';
  }
  return url;
}

/** 作者认证徽章：仅有可信图标 URL 时返回，否则不渲染（对齐上游 AuthorBadge 空图标跳过）。 */
export function contentAuthorBadge(content: LoadedContentDetail): AuthorBadge | undefined {
  const badge = content.value.author?.badge;
  if (badge === undefined || badge.iconUrl.trim().length === 0) {
    return undefined;
  }
  const url = badge.iconUrl.startsWith('http://') ? `https://${badge.iconUrl.substring(7)}` : badge.iconUrl;
  if (!/^https:\/\/[A-Za-z0-9.-]+/.test(url)) {
    return undefined;
  }
  return { title: badge.title, description: badge.description, iconUrl: url };
}

/** 详情时间戳（unix 秒）转本地 yyyy-MM-dd HH:mm；对齐上游 formatArticleDateTime，非法值返回空串。 */
export function formatContentDateTime(seconds: number): string {
  if (!Number.isFinite(seconds) || seconds <= 0) {
    return '';
  }
  const date = new Date(seconds * 1000);
  const pad = (value: number): string => value < 10 ? `0${value}` : `${value}`;
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ` +
    `${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

/** 回答/文章发布时间文案：发布于 yyyy-MM-dd HH:mm（对齐上游 DateTexts）。 */
export function contentCreatedAtText(content: LoadedContentDetail): string {
  if (content.kind !== ContentDetailKind.ANSWER && content.kind !== ContentDetailKind.ARTICLE) {
    return '';
  }
  const formatted = formatContentDateTime(content.value.createdAt);
  return formatted.length > 0 ? `发布于 ${formatted}` : '';
}

/** 回答/文章编辑时间文案：编辑于 yyyy-MM-dd HH:mm；与发布时间相同则不显示（对齐上游）。 */
export function contentUpdatedAtText(content: LoadedContentDetail): string {
  if (content.kind !== ContentDetailKind.ANSWER && content.kind !== ContentDetailKind.ARTICLE) {
    return '';
  }
  if (content.value.updatedAt <= 0 || content.value.updatedAt === content.value.createdAt) {
    return '';
  }
  const formatted = formatContentDateTime(content.value.updatedAt);
  return formatted.length > 0 ? `编辑于 ${formatted}` : '';
}

/** P3-9-D1：回答/文章的认可徽章流（仅 ANSWER/ARTICLE 有）。 */
export function contentEndorsements(content: LoadedContentDetail): Array<AnswerEndorsementDisplay> {
  if (content.kind === ContentDetailKind.QUESTION) {
    return [];
  }
  return content.value.endorsements ?? [];
}

/** P3-9-D2：IP 属地（仅 ANSWER/ARTICLE 有）。 */
export function contentIpInfo(content: LoadedContentDetail): string {
  if (content.kind === ContentDetailKind.QUESTION) {
    return '';
  }
  return (content.value.ipInfo ?? '').trim();
}

/** 回答的评论总数（热评区块“共 N 条”用）；非回答或异常值返回 0。 */
export function contentCommentCount(content: LoadedContentDetail): number {
  if (content.kind !== ContentDetailKind.ANSWER) {
    return 0;
  }
  const count = content.value.commentCount;
  return count > 0 ? count : 0;
}

/** 认可徽章背景色：按知乎 token 组映射，未知回退主题浅色。 */
function endorsementBackgroundColor(endorsement: AnswerEndorsementDisplay): ResourceColor {
  const group = endorsement.backgroundColorGroup ?? '';
  const alpha = endorsement.backgroundColorAlpha;
  if (group.startsWith('GBK') || group.startsWith('GBL') || group.startsWith('GRD') || group.startsWith('GYL')) {
    const base = endorsementGroupColor(group);
    return applyAlpha(base, alpha);
  }
  return $r('app.color.control_background');
}

/** 认可徽章文字色：按知乎 token 组映射，未知回退主题主色。 */
function endorsementTextColor(endorsement: AnswerEndorsementDisplay): ResourceColor {
  const group = endorsement.textColorGroup ?? '';
  if (group.startsWith('GBK') || group.startsWith('GBL') || group.startsWith('GRD') || group.startsWith('GYL')) {
    return endorsementGroupColor(group);
  }
  return AppStorage.get<string>('resolvedThemeColor') ?? DEFAULT_THEME_COLOR;
}

/** 回答排序段控配色（SegmentButtonOptions 颜色在构造时固化，主题切换须重建实例）。 */
function buildAnswersSortOptions(themeColor: string): SegmentButtonOptions {
  return SegmentButtonOptions.tab({
    buttons: [{ text: '默认' }, { text: '最新' }],
    backgroundColor: $r('app.color.control_background'),
    fontColor: $r('app.color.secondary_text'),
    selectedBackgroundColor: themeColorContainerColor(themeColor),
    selectedFontColor: themeColor
  });
}

/** 知乎认可徽章 token → 具体色值（精简自上游 ZhihuEndorsementColorTokens 的常见组）。 */
function endorsementGroupColor(group: string): string {
  switch (group) {
    case 'GBK02A':
      return '#191B1F';
    case 'GBK03A':
      return '#373A40';
    case 'GBK06A':
    case 'GBK06B':
    case 'GBK07A':
      return '#9196A1';
    case 'GBK10A':
    case 'GBK10B':
    case 'GBK12A':
      return '#F8F8FA';
    case 'GBL01A':
      return '#1772F6';
    case 'GRD01A':
    case 'GRD03A':
      return '#F05159';
    case 'GRD10A':
      return '#FF501A';
    case 'GYL01A':
      return '#F77A31';
    default:
      return '#0066FF';
  }
}

function applyAlpha(hex: string, alpha: number): string {
  const clamped = Math.min(1, Math.max(0, alpha));
  if (clamped >= 1) {
    return hex;
  }
  const byte = Math.round(clamped * 255).toString(16).padStart(2, '0');
  return `${hex}${byte}`;
}

export function contentBlockingTitle(content: LoadedContentDetail): string {
  if (content.kind === ContentDetailKind.QUESTION || content.kind === ContentDetailKind.ARTICLE) {
    return content.value.title;
  }
  const excerpt = content.value.excerpt.trim();
  return excerpt.length > 0 ? excerpt : '回答';
}

export function contentStatistics(content: LoadedContentDetail, voteupCount?: number, followerCount?: number): string {
  switch (content.kind) {
    case ContentDetailKind.QUESTION:
      return `${content.value.answerCount} 个回答 · ${followerCount ?? content.value.followerCount} 人关注 · ` +
        `${content.value.commentCount} 条评论`;
    case ContentDetailKind.ANSWER:
    case ContentDetailKind.ARTICLE:
      return `${voteupCount ?? content.value.voteupCount} 赞同 · ${content.value.commentCount} 条评论`;
  }
}

/** 回答下滑切换：overscroll 最大偏移（vp），对齐上游 MAX_OVERSCROLL_DP。 */
const ANSWER_OVERSCROLL_MAX_OFFSET: number = 200;
/** 对齐上游 AnswerHorizontalOverscroll：横向最大拖动 300dp、触发阈值 46dp。 */
const ANSWER_HORIZONTAL_OVERSCROLL_MAX_OFFSET: number = 300;
const ANSWER_HORIZONTAL_TRIGGER_THRESHOLD: number = 46;
/** 回答下滑切换：松手触发阈值（vp），对齐上游 TRIGGER_THRESHOLD_DP。 */
const ANSWER_OVERSCROLL_TRIGGER_THRESHOLD: number = 80;
/** 回答下滑切换：阻尼系数，对齐上游 DAMPING_FACTOR。 */
const ANSWER_OVERSCROLL_DAMPING_FACTOR: number = 1.2;
/** 无相邻回答时的边界阻力上限（vp）与阻尼系数：给出可感知回弹但不误认为在切页。 */
const ANSWER_BOUNDARY_OVERSCROLL_MAX_OFFSET: number = 32;
const ANSWER_BOUNDARY_OVERSCROLL_DAMPING_FACTOR: number = 1;
/** 达到该原始拖动量才提示“已经是最后一个/第一个回答”，过滤轻触抖动。 */
const ANSWER_BOUNDARY_HINT_THRESHOLD: number = 12;

/** tanh 阻尼（对齐上游 dampedOverscrollOffset）：位移趋近上限时增益渐减。 */
function dampedOverscrollOffset(rawDelta: number, maxOverscroll: number, dampingFactor: number): number {
  const sign = rawDelta >= 0 ? 1 : -1;
  return sign * maxOverscroll * Math.tanh(Math.abs(rawDelta) / (maxOverscroll * dampingFactor));
}
