import { AppDestination, AppDestinationName } from 'core';
import {
  CommentItem,
  CommentRepository,
  CommentSortOrder,
  DEFAULT_THEME_COLOR,
  DefaultSegmentCommentRepository,
  emojiStore,
  LoginSessionGateway,
  onThemeColor,
  themeColorContainerColor
} from 'data';
import {
  CommentController,
  commentContentKind,
  CommentPhase,
  CommentViewState
} from './CommentState';
import { preloadService } from './PreloadCenter';
import { CommentLikeButton } from './CommentLikeButton';
import { CommentLikeState, CommentLikeStateStore } from './CommentLikeState';
import { CommentAvatar } from './components/CommentAvatar';
import { ContentImagePreview } from './NativeContentDocument';
import { EmojiText } from './EmojiText';
import { HarmonyOSCapabilities } from '../common/platform/HarmonyOSCapabilities';
import { FLOATING_TITLE_BAR_OFFSET } from './AppPageChrome';
import {
  commentTitleStateId,
  publishCommentTitle,
  removeCommentTitle
} from './CommentTitleState';
import { materialCanvas } from './components/MaterialCanvas';
import { commentAvatarUrl, commentImageUrls, stripCommentHtml } from './CommentText';

/** 评论输入胶囊与 PR #23 详情页底栏使用同一套 48vp 大胶囊规格。 */
const COMMENT_INPUT_CAPSULE_HEIGHT: number = 48;
const COMMENT_INPUT_CAPSULE_RADIUS: number = 24;
/** 半模态不在导航栈中，返回由当前面板单独处理，不广播给同内容的全屏页。 */
export class CommentSheetBack {
  consume?: () => boolean;
}

/** 全屏页和半模态共用评论列表、输入栏及逐级返回逻辑。 */
@Component
export struct CommentPage {
  sheetBack?: CommentSheetBack;
  contentType: string = 'answer';
  contentId: string = '';
  repository: CommentRepository | undefined = undefined;
  session: LoginSessionGateway | undefined = undefined;
  navigate: (destination: AppDestination) => void = (_destination: AppDestination): void => {
  };
  @State private previewUrl: string = '';
  @State private rootDraft: string = '';
  @State private replyDraft: string = '';
  onDismiss: () => void = (): void => {
  };
  @State private phase: CommentPhase = CommentPhase.IDLE;
  /** 根评论列表条目：整页生命周期内持续更新，根列表常驻挂载（子评论层仅隐藏），避免重建闪屏。 */
  @State private rootListItems: Array<CommentItem> = [];
  /** 子评论列表条目：仅在子评论层更新。 */
  @State private childListItems: Array<CommentItem> = [];
  @State private loadingMore: boolean = false;
  @State private canLoadMore: boolean = false;
  @State private requiresLogin: boolean = false;
  @State private errorMessage: string = '';
  @State private sortOrder: CommentSortOrder = CommentSortOrder.SCORE;
  @State private activeRoot?: CommentItem = undefined;
  @State private replyTarget?: CommentItem = undefined;
  @State private submitting: boolean = false;
  @State private deleting: boolean = false;
  @State private actionMessage: string = '';
  @State private actionRequiresLogin: boolean = false;
  @State private likeStates: Record<string, CommentLikeState> = {};
  @StorageProp('emojiCatalogVersion') @Watch('onEmojiCatalogChanged') emojiCatalogVersion: number = 0;
  @StorageProp('commentPageBackTick') @Watch('onCommentPageBack') commentPageBackTick: number = 0;
  @StorageProp('bottomRectHeight') private bottomRectHeightVp: number = 0;
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  @State private inputBarWidthVp: number = 0;
  @State private inputBarHeightVp: number = 0;
  @State private emojiTick: number = 0;
  @State private showEmojiPicker: boolean = false;
  @State private pickerColumns: number = 7;
  private caretPosition: number = -1;
  private inputController: TextInputController = new TextInputController();
  private controller?: CommentController;
  private readonly likeStateStore: CommentLikeStateStore = new CommentLikeStateStore();
  private rootScroller: Scroller = new Scroller();
  private childScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.ensureEmojiCatalog();
    if (this.sheetBack !== undefined) {
      this.sheetBack.consume = (): boolean => this.consumeNestedBack();
    } else {
      publishCommentTitle({ id: this.titleStateId(), replying: false });
    }
    const repository = this.repository;
    const session = this.session;
    if (repository === undefined || session === undefined) {
      this.phase = CommentPhase.ERROR;
      this.errorMessage = '评论数据源未配置';
      return;
    }
    const kind = commentContentKind(this.contentType);
    if (kind === undefined) {
      this.phase = CommentPhase.ERROR;
      this.errorMessage = '评论内容类型无效';
      return;
    }
    this.controller = new CommentController(
      kind,
      this.contentId,
      repository,
      session,
      (state: CommentViewState): void => this.applyState(state)
    );
    this.controller.activate();
    this.controller.loadInitial();
  }

  aboutToDisappear(): void {
    this.controller?.deactivate();
    this.controller = undefined;
    if (this.sheetBack !== undefined) {
      this.sheetBack.consume = undefined;
    } else {
      removeCommentTitle(this.titleStateId());
    }
  }

  /** 表情表懒加载，加载完成后经 emojiCatalogVersion 广播刷新选择面板与行内渲染。 */
  private ensureEmojiCatalog(): void {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    emojiStore.ensureLoaded(context);
  }

  onEmojiCatalogChanged(): void {
    this.emojiTick = this.emojiCatalogVersion;
  }

  onCommentPageBack(): void {
    const contentType = AppStorage.get<string>('commentPageBackContentType') ?? '';
    const contentId = AppStorage.get<string>('commentPageBackContentId') ?? '';
    if (this.sheetBack !== undefined || contentType !== this.contentType || contentId !== this.contentId) {
      return;
    }
    this.handleBack();
  }

  private handleBack(): void {
    if (!this.consumeNestedBack()) {
      this.onDismiss();
    }
  }

  private consumeNestedBack(): boolean {
    if (this.previewUrl.length > 0) {
      this.setPreviewUrl('');
      return true;
    }
    if (this.showEmojiPicker) {
      this.showEmojiPicker = false;
      return true;
    }
    if (this.activeRoot !== undefined) {
      this.controller?.closeChildComments();
      return true;
    }
    return false;
  }

  private setPreviewUrl(url: string): void {
    this.previewUrl = url;
    this.syncPageTitle();
  }

  private syncPageTitle(): void {
    if (this.sheetBack !== undefined) {
      return;
    }
    publishCommentTitle({
      id: this.titleStateId(),
      replying: this.activeRoot !== undefined,
      previewing: this.previewUrl.length > 0
    });
  }

  private titleStateId(): string {
    return commentTitleStateId(this.contentType, this.contentId);
  }

  private bottomChromeHeight(): number {
    if (this.inputBarHeightVp > 0) {
      return this.inputBarHeightVp;
    }
    return COMMENT_INPUT_CAPSULE_HEIGHT + Math.max(this.bottomRectHeightVp, 0) +
      (this.showEmojiPicker ? 248 : 0);
  }

  private inputBarWidth(): Length {
    return this.inputBarWidthVp > 0 ? this.inputBarWidthVp : '100%';
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        if (this.sheetBack !== undefined) {
          Row() {
            Text(this.activeRoot === undefined ? '评论' : '回复')
              .id('comments_sheet_title')
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.primary_text'))
              .layoutWeight(1)
            if (this.activeRoot !== undefined) {
              Button('返回')
                .id('comments_sheet_back')
                .fontColor(this.resolvedThemeColor)
                .backgroundColor(Color.Transparent)
                .onClick((): void => this.handleBack())
            } else if (this.phase === CommentPhase.READY) {
              Row({ space: 12 }) {
                this.sortControls()
              }
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .padding({ left: 20, right: this.activeRoot === undefined ? 16 : 4 })
        }
        this.sheetBody()
      }
      .width('100%')
      .height('100%')
      // HDS 标题栏采用覆盖式布局；列表视口延伸到屏幕顶端，首屏让位交给 contentStartOffset。
      if (this.phase === CommentPhase.READY || this.phase === CommentPhase.EMPTY) {
        Stack({ alignContent: Alignment.Bottom }) {
          this.inputBar()
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }
      if (this.previewUrl.length > 0) {
        ContentImagePreview({
          url: this.previewUrl,
          onClose: (): void => this.setPreviewUrl('')
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }

  @Builder
  private sortControls() {
    this.sortChip(CommentSortOrder.SCORE, '最热', 'comments_sort_score')
    this.sortChip(CommentSortOrder.TIME, '最新', 'comments_sort_time')
  }

  @Builder
  private sortChip(order: CommentSortOrder, label: string, testId: string) {
    Button(label, { type: ButtonType.ROUNDED_RECTANGLE })
      .id(testId)
      .fontSize($r('app.float.secondary_font_size'))
      .fontColor(this.sortOrder === order ? this.resolvedThemeColor : $r('app.color.secondary_text'))
      .fontWeight(this.sortOrder === order ? FontWeight.Medium : FontWeight.Normal)
      .height(32)
      .padding({ left: 16, right: 16 })
      .backgroundColor(this.sortOrder === order
        ? themeColorContainerColor(this.resolvedThemeColor) : $r('app.color.control_background'))
      .onClick((): void => {
        this.controller?.changeSortOrder(order);
      })
  }

  @Builder
  private sheetBody() {
    if (this.activeRoot === undefined && this.phase !== CommentPhase.READY) {
      // 根评论层未就绪（首次加载/错误/空态）：占满内容区，根列表此时不挂载。
      if (this.phase === CommentPhase.IDLE || this.phase === CommentPhase.LOADING) {
        this.statusPanel('正在加载评论…', false)
      } else if (this.phase === CommentPhase.ERROR) {
        this.statusPanel(this.errorMessage.length > 0 ? this.errorMessage : '评论加载失败', true)
      } else {
        this.statusPanel('暂无评论，来发表第一条吧', false)
      }
    } else {
      Column() {
        if (this.errorMessage.length > 0 && (this.phase === CommentPhase.READY ||
          (this.phase === CommentPhase.EMPTY && this.activeRoot !== undefined))) {
          Row({ space: $r('app.float.spacing_small') }) {
            Text(this.errorMessage)
              .fontSize($r('app.float.secondary_font_size'))
              .fontColor($r('app.color.error_text'))
              .layoutWeight(1)
            if (this.requiresLogin) {
              Button('去登录')
                .backgroundColor(this.resolvedThemeColor)
                .fontColor(onThemeColor(this.resolvedThemeColor))
                .id('comments_login')
                .fontSize($r('app.float.secondary_font_size'))
                .onClick((): void => this.navigate({ name: AppDestinationName.LOGIN }))
            } else {
              Button('重试')
                .backgroundColor(this.resolvedThemeColor)
                .fontColor(onThemeColor(this.resolvedThemeColor))
                .id('comments_retry_more')
                .fontSize($r('app.float.secondary_font_size'))
                .onClick(() => this.controller?.retry())
            }
          }
          .width('100%')
          .padding($r('app.float.spacing_small'))
          .borderRadius($r('app.float.card_radius'))
          .backgroundColor($r('app.color.surface_background'))
        }

        Stack({ alignContent: Alignment.TopStart }) {
          // 根列表常驻挂载：进入子评论层仅隐藏（对齐上游双弹层叠加），滚动位置与已加载的头像得以保留。
          this.rootCommentList()
          if (this.activeRoot !== undefined) {
            if (this.phase === CommentPhase.LOADING) {
              Column() {
                this.statusPanel('正在加载评论…', false)
              }
              .width('100%')
              .height('100%')
            } else if (this.phase === CommentPhase.ERROR) {
              Column() {
                this.statusPanel(this.errorMessage.length > 0 ? this.errorMessage : '评论加载失败', true)
              }
              .width('100%')
              .height('100%')
            } else {
              this.childCommentList()
            }
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .layoutWeight(1)
    }
  }

  private commentScrollOptions(): NestedScrollOptions {
    // 半模态先上拉展开；下拉时列表先回到顶部，剩余位移再交给面板。
    return {
      scrollForward: this.sheetBack ? NestedScrollMode.PARENT_FIRST : NestedScrollMode.SELF_ONLY,
      scrollBackward: this.sheetBack ? NestedScrollMode.SELF_FIRST : NestedScrollMode.SELF_ONLY
    };
  }

  @Builder
  private rootCommentList() {
    List({ space: 16, scroller: this.rootScroller }) {
      if (this.sheetBack === undefined) {
        ListItem() {
          Row({ space: 12 }) {
            this.sortControls()
          }
          .width('100%')
          .justifyContent(FlexAlign.End)
        }
      }
      ForEach(this.rootListItems, (comment: CommentItem) => {
        ListItem() {
          this.commentCard(comment, true)
        }
      }, (comment: CommentItem): string => `root_${comment.id}`)
      if (this.loadingMore) {
        ListItem() {
          // 上拉加载更多：与首页一致的圆形加载动画（onReachEnd 自动触发）
          LoadingProgress()
            .id('comments_root_load_more')
            .width(40)
            .height(40)
            .color(this.resolvedThemeColor)
        }
        .width('100%')
        .padding({ top: 12, bottom: 12 })
      }
    }
    .id('comments_root_list')
    .nestedScroll(this.commentScrollOptions())
    .padding({ left: 16, right: 16, top: 8 })
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .contentStartOffset(this.sheetBack === undefined ? FLOATING_TITLE_BAR_OFFSET : 0)
    .contentEndOffset(this.bottomChromeHeight() + 16)
    .onReachEnd(() => this.controller?.loadMore())
    .visibility(this.activeRoot !== undefined ? Visibility.None : Visibility.Visible)
  }

  @Builder
  private childCommentList() {
    List({ space: 16, scroller: this.childScroller }) {
      if (this.activeRoot !== undefined) {
        ListItem() {
          this.pinnedRootCard(this.activeRoot)
        }
      }
      if (this.childListItems.length === 0) {
        ListItem() {
          Text('暂无回复')
            .fontColor($r('app.color.secondary_text'))
            .width('100%')
            .textAlign(TextAlign.Center)
        }
      }
      ForEach(this.childListItems, (comment: CommentItem) => {
        ListItem() {
          this.commentCard(comment, false)
        }
      }, (comment: CommentItem): string => `child_${comment.id}`)
      if (this.loadingMore) {
        ListItem() {
          // 上拉加载更多：与首页一致的圆形加载动画（onReachEnd 自动触发）
          LoadingProgress()
            .id('comments_children_load_more')
            .width(40)
            .height(40)
            .color(this.resolvedThemeColor)
        }
        .width('100%')
        .padding({ top: 12, bottom: 12 })
      }
    }
    .id('comments_children_list')
    .nestedScroll(this.commentScrollOptions())
    .padding({ left: 16, right: 16, top: 8 })
    .width('100%')
    .height('100%')
    .edgeEffect(EdgeEffect.Spring)
    .contentStartOffset(this.sheetBack === undefined ? FLOATING_TITLE_BAR_OFFSET : 0)
    .contentEndOffset(this.bottomChromeHeight() + 16)
    .onReachEnd(() => this.controller?.loadMore())
  }

  @Builder
  private statusPanel(message: string, retry: boolean) {
    Column({ space: $r('app.float.spacing_medium') }) {
      if (this.phase === CommentPhase.LOADING || this.phase === CommentPhase.IDLE) {
        LoadingProgress()
          .id('comments_loading_progress')
          .width(40)
          .height(40)
          .color(this.resolvedThemeColor)
      }
      Text(message)
        .id('comments_status')
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .textAlign(TextAlign.Center)
        .width('100%')
      if (retry) {
        if (this.requiresLogin) {
          Button('去登录')
            .backgroundColor(this.resolvedThemeColor)
            .fontColor(onThemeColor(this.resolvedThemeColor))
            .id('comments_status_login')
            .fontSize($r('app.float.body_font_size'))
            .onClick((): void => this.navigate({ name: AppDestinationName.LOGIN }))
        } else {
          Button('重新加载')
            .backgroundColor(this.resolvedThemeColor)
            .fontColor(onThemeColor(this.resolvedThemeColor))
            .id('comments_status_retry')
            .fontSize($r('app.float.body_font_size'))
            .onClick(() => this.controller?.retry())
        }
      }
    }
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .width('100%')
    .layoutWeight(1)
    .padding({
      left: $r('app.float.page_padding'),
      right: $r('app.float.page_padding'),
      top: this.sheetBack === undefined ? FLOATING_TITLE_BAR_OFFSET : 0,
      bottom: this.bottomChromeHeight()
    })
  }

  @Builder
  private commentCard(comment: CommentItem, showChildSection: boolean) {
    Column({ space: 8 }) {
      this.commentRow(comment, true)
      if (showChildSection && comment.childCommentCount > 0) {
        this.childSection(comment)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  private pinnedRootCard(comment: CommentItem) {
    Column({ space: 16 }) {
      this.commentRow(comment, false)
      Divider().color($r('app.color.control_background'))
    }
    .width('100%')
  }

  @Builder
  private commentRow(comment: CommentItem, showDelete: boolean) {
    Row({ space: 8 }) {
      this.avatar(comment)
      Column({ space: 4 }) {
        this.authorRow(comment)
        EmojiText({
          text: stripCommentHtml(comment.contentHtml),
          fontSize: 16,
          lineHeight: 25.6,
          fontColor: $r('app.color.primary_text'),
          copyOption: CopyOptions.LocalDevice,
          componentId: `comments_content_${comment.id}`
        })
        ForEach(commentImageUrls(comment.contentHtml), (url: string, index: number): void => {
          Image(url)
            .id(`comments_image_${comment.id}_${index}`)
            .width(200)
            .height(100)
            .constraintSize({ maxWidth: '100%' })
            .objectFit(ImageFit.Contain)
            .borderRadius(12)
            .margin({ top: 4 })
            .focusable(true)
            .accessibilityText(`查看评论图片 ${index + 1}`)
            .onClick((): void => this.setPreviewUrl(url), 12)
        }, (url: string): string => url)
        this.commentFooter(comment, showDelete)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .alignItems(VerticalAlign.Top)
    .width('100%')
    .gesture(
      PanGesture({ direction: PanDirection.Left, distance: 60 })
        .onActionEnd((): void => this.controller?.setReplyTarget(comment))
    )
  }

  /**
   * 根评论、置顶根评论、内嵌预览回复、子评论四类入口共用：加载期只显示中性底座，
   * 详细约束见 components/CommentAvatar.ets。
   */
  @Builder
  private avatar(comment: CommentItem) {
    CommentAvatar({
      avatarUrl: commentAvatarUrl(comment.author.avatarUrl),
      authorName: comment.author.name,
      commentId: comment.id,
      onTap: (): void => this.openAuthor(comment)
    })
  }

  @Builder
  private authorRow(comment: CommentItem) {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      Text(comment.author.name)
        .id(`comments_author_${comment.id}`)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.primary_text'))
        .onClick((): void => this.openAuthor(comment))
      if (comment.authorTag !== undefined) {
        Text(comment.authorTag)
          .fontSize(12)
          .fontColor($r('app.color.secondary_text'))
          .padding({ left: 3, right: 3 })
          .margin({ left: 4 })
          .borderRadius(3)
          .border({ width: 0.5, color: $r('app.color.secondary_text') })
      }
      if (comment.replyToAuthor !== undefined) {
        Text('回复')
          .fontSize(14)
          .fontColor($r('app.color.secondary_text'))
          .margin({ left: 4, right: 4 })
        Text(comment.replyToAuthor.name)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.primary_text'))
          .onClick((): void => {
            const author = comment.replyToAuthor;
            if (author !== undefined) {
              this.navigate({ name: AppDestinationName.PEOPLE,
                id: author.urlToken.length > 0 ? author.urlToken : author.id });
            }
          })
      }
    }
    .width('100%')
  }

  @Builder
  private commentFooter(comment: CommentItem, showDelete: boolean) {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      Text(formatCommentTime(comment.createdAt))
        .fontSize(12)
        .fontColor($r('app.color.secondary_text'))
      if (this.ipLocation(comment).length > 0) {
        Text(this.ipLocation(comment))
          .fontSize(12)
          .fontColor($r('app.color.secondary_text'))
          .margin({ left: 8 })
      }
      Blank().layoutWeight(1)
      if (showDelete && comment.isAuthor) {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.more'))
            .fontSize(16)
            .fontColor([$r('app.color.secondary_text')])
        }
        .id(`comments_more_button_${comment.id}`)
        .width(28)
        .height(28)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .accessibilityText('更多操作')
        .bindMenu(this.commentMenu(comment))
      }
      Button({ type: ButtonType.Normal }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.message'))
            .fontSize(16)
            .fontColor([$r('app.color.secondary_text')])
          if (comment.childCommentCount > 0) {
            Text(`${comment.childCommentCount}`)
              .fontSize(12)
              .fontColor($r('app.color.secondary_text'))
          }
        }
      }
      .id(`comments_reply_button_${comment.id}`)
      .height(28)
      .padding({ left: 4, right: 4 })
      .backgroundColor(Color.Transparent)
      .accessibilityText('回复')
      .onClick((): void => this.openReplies(comment))
      CommentLikeButton({
        state: this.likeStates[comment.id],
        interactionEnabled: !this.submitting && !this.deleting,
        onToggle: (): void => { this.controller?.toggleLike(comment); }
      })
    }
    .width('100%')
  }

  @Builder
  private commentMenu(comment: CommentItem) {
    Menu() {
      MenuItem(this.deleteMenuLabel())
        .id(`comments_delete_button_${comment.id}`)
        .onClick((): void => {
          this.getUIContext().showAlertDialog({
            title: '删除评论',
            message: '删除后无法恢复，确认删除这条评论吗？',
            primaryButton: { value: '取消', action: (): void => {} },
            secondaryButton: { value: '删除', action: (): void => { this.controller?.deleteComment(comment.id); } }
          });
        })
    }
  }

  @Builder
  private deleteMenuLabel() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.trash'))
        .fontSize(16)
        .fontColor([$r('app.color.error_text')])
      Text('删除').fontColor($r('app.color.error_text'))
    }
    .padding(12)
  }

  @Builder
  private childSection(comment: CommentItem) {
    Column({ space: 8 }) {
      ForEach(comment.childComments, (child: CommentItem) => {
        this.commentRow(child, false)
      }, (child: CommentItem): string => `preview_${comment.id}_${child.id}`)
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.message'))
            .fontSize(16)
            .fontColor([$r('app.color.secondary_text')])
          Text(`查看 ${comment.childCommentCount} 条子评论`)
            .fontSize(12)
            .fontColor($r('app.color.primary_text'))
        }
      }
      .id(`comments_child_button_${comment.id}`)
      .height(28)
      .padding({ left: 16, right: 16 })
      .backgroundColor($r('app.color.control_background'))
      .enabled(!this.submitting && !this.deleting)
      .onClick((): void => { this.controller?.openChildComments(comment); })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 40 })
  }

  private openAuthor(comment: CommentItem): void {
    this.navigate({ name: AppDestinationName.PEOPLE,
      id: comment.author.urlToken.length > 0 ? comment.author.urlToken : comment.author.id });
  }

  private openReplies(comment: CommentItem): void {
    if (this.activeRoot !== undefined) {
      this.controller?.setReplyTarget(comment);
      return;
    }
    const root = this.rootListItems.find((item: CommentItem): boolean =>
      item.id === comment.id || item.childComments.some((child: CommentItem): boolean => child.id === comment.id));
    if (root !== undefined) {
      this.controller?.openChildComments(root);
    }
  }
  /** 对齐上游 GridCells.Adaptive(minSize = 48dp)：按面板实际宽度自适应列数，默认 7 列。 */
  private emojiColumnsTemplate(): string {
    const columns = this.pickerColumns > 0 ? this.pickerColumns : 7;
    return '1fr '.repeat(columns).trim();
  }

  /** 作为 TextInput 自定义键盘呈现：占据软键盘位置并与其互斥（对齐上游评论区表情面板）。 */
  @Builder
  private emojiPickerPanel() {
    Column() {
      if (emojiStore.placeholders().length === 0) {
        Text('暂无可用表情')
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor($r('app.color.secondary_text'))
          .textAlign(TextAlign.Center)
          .width('100%')
          .height('100%')
      } else {
        Grid() {
          ForEach(emojiStore.placeholders(), (placeholder: string, index: number) => {
            GridItem() {
              Image(emojiStore.path(placeholder))
                .width(36)
                .height(36)
                .objectFit(ImageFit.Contain)
                .accessibilityText(placeholder)
                .onClick((): void => this.insertEmoji(placeholder))
            }
            .height(48)
            .id(`comments_emoji_item_${index}`)
          }, (placeholder: string): string => `${this.emojiTick}_${placeholder}`)
        }
          .columnsTemplate(this.emojiColumnsTemplate())
          .height('100%')
          .width('100%')
          .padding(8)
          .scrollBar(BarState.Off)
          .onAreaChange((_oldValue: Area, newValue: Area): void => {
            const widthVp = typeof newValue.width === 'number'
              ? newValue.width : Number(newValue.width);
            const columns = Math.max(1, Math.floor((widthVp - 16) / 48));
            if (columns !== this.pickerColumns) {
              this.pickerColumns = columns;
            }
          })
      }
    }
    .id('comments_emoji_picker')
    .width('100%')
    .height(240)
    .backgroundColor($r('app.color.card_background'))
  }

  private insertEmoji(placeholder: string): void {
    const current = this.currentDraft();
    const index = this.caretPosition >= 0 && this.caretPosition <= current.length
      ? this.caretPosition : current.length;
    const next = current.slice(0, index) + placeholder + current.slice(index);
    if (this.activeRoot !== undefined) {
      this.replyDraft = next;
    } else {
      this.rootDraft = next;
    }
    const caret = index + placeholder.length;
    setTimeout((): void => this.inputController.caretPosition(caret), 0);
  }

  @Builder
  private inputBar() {
    Column({ space: 8 }) {
      if (this.replyTarget !== undefined) {
        Row({ space: $r('app.float.spacing_small') }) {
          Text(`回复 ${this.replyTarget.author.name}`)
            .fontSize($r('app.float.secondary_font_size'))
            .fontColor($r('app.color.secondary_text'))
            .layoutWeight(1)
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(16)
              .fontColor([$r('app.color.secondary_text')])
          }
            .id('comments_cancel_reply')
            .width(28)
            .height(28)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .accessibilityText('取消回复')
            .fontSize($r('app.float.caption_font_size'))
            .onClick((): void => {
              this.controller?.setReplyTarget(undefined);
            })
        }
        .id('comments_reply_banner')
        .width('100%')
        .padding($r('app.float.spacing_small'))
        .borderRadius(12)
        .backgroundColor($r('app.color.control_background'))
      }
      if (this.actionMessage.length > 0) {
        Row({ space: $r('app.float.spacing_small') }) {
          Text(this.actionMessage)
            .id('comments_action_status')
            .fontSize($r('app.float.secondary_font_size'))
            .fontColor($r('app.color.error_text'))
            .layoutWeight(1)
          if (this.actionRequiresLogin) {
            Button('去登录')
              .backgroundColor(this.resolvedThemeColor)
              .fontColor(onThemeColor(this.resolvedThemeColor))
              .id('comments_action_login')
              .fontSize($r('app.float.secondary_font_size'))
              .onClick((): void => this.navigate({ name: AppDestinationName.LOGIN }))
          }
        }
        .width('100%')
        .padding($r('app.float.spacing_small'))
        .borderRadius(12)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THIN)
      }
      this.glassInputBar()
      if (this.showEmojiPicker) {
        this.emojiPickerPanel()
      }
    }
    .width('100%')
    .padding({
      left: $r('app.float.page_padding'),
      right: $r('app.float.page_padding'),
      // 与 PR #23 详情页底栏同源：仅按系统手势条避让区抬高，0 时贴物理底边。
      bottom: Math.max(this.bottomRectHeightVp, 0)
    })
    .onAreaChange((_oldValue: Area, newValue: Area): void => {
      const height = Number(newValue.height);
      if (height > 0 && Math.abs(height - this.inputBarHeightVp) > 1) {
        this.inputBarHeightVp = height;
      }
    })
  }

  /** 沉浸光感输入胶囊：复用详情页材质画布，低能力设备降级为组件模糊。 */
  @Builder
  private glassInputBar() {
    Stack({ alignContent: Alignment.Center }) {
      if (HarmonyOSCapabilities.supportsImmersiveMaterial()) {
        if (this.inputBarWidthVp > 0) {
          materialCanvas(this.inputBarWidthVp + 48, COMMENT_INPUT_CAPSULE_HEIGHT)
        }
      } else {
        Row()
          .width('100%')
          .height(COMMENT_INPUT_CAPSULE_HEIGHT)
          .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THIN)
      }
      this.inputRow()
    }
    .width(this.inputBarWidth())
    .height(COMMENT_INPUT_CAPSULE_HEIGHT)
    .borderRadius(COMMENT_INPUT_CAPSULE_RADIUS)
    .clip(true)
  }

  @Builder
  private inputRow() {
    Row({ space: $r('app.float.spacing_small') }) {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph(this.showEmojiPicker
            ? $r('sys.symbol.keyboard') : $r('sys.symbol.face_smiling'))
            .fontSize(22)
            .fontColor([this.showEmojiPicker
              ? this.resolvedThemeColor : $r('app.color.secondary_text')])
        }
          .id('comments_emoji_button')
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .margin({ left: 12 })
          .focusable(false)
          .accessibilityText(this.showEmojiPicker ? '切换到键盘' : '选择表情')
          .onClick((): void => {
            if (this.showEmojiPicker) {
              this.showEmojiPicker = false;
              this.getUIContext().getFocusController().requestFocus('comments_input');
              return;
            }
            // 对齐上游：开面板时清焦点、收软键盘，面板与键盘互斥。
            this.getUIContext().getFocusController().clearFocus();
            this.inputController.stopEditing();
            this.showEmojiPicker = true;
          })
        TextInput({
          text: this.activeRoot !== undefined ? this.replyDraft : this.rootDraft,
          placeholder: this.replyTarget !== undefined
            ? `回复 ${this.replyTarget.author.name}...`
            : (this.activeRoot !== undefined ? '写下你的回复...' : '写下你的评论...'),
          controller: this.inputController
        })
          .id('comments_input')
          .layoutWeight(1)
          .maxLength(1000)
          .backgroundColor(Color.Transparent)
          .onTextSelectionChange((start: number, end: number): void => {
            this.caretPosition = end;
          })
          .onFocus((): void => {
            // 对齐上游 onFocusChanged：输入框聚焦即收起表情面板、让位软键盘。
            this.showEmojiPicker = false;
          })
          .onChange((value: string): void => {
            if (this.activeRoot !== undefined) {
              this.replyDraft = value;
            } else {
              this.rootDraft = value;
            }
          })
        Button({ type: ButtonType.Normal }) {
          if (this.submitting) {
            LoadingProgress().width(24).height(24)
          } else {
            SymbolGlyph($r('sys.symbol.paperplane'))
              .fontSize(24)
              .fontColor([this.currentDraft().trim().length > 0
                ? this.resolvedThemeColor : $r('app.color.secondary_text')])
          }
        }
          .id('comments_send_button')
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .margin({ right: 12 })
          .accessibilityText(this.submitting ? '发送中' : '发送')
          .fontSize($r('app.float.body_font_size'))
          .enabled(!this.submitting && this.currentDraft().trim().length > 0)
          .onClick((): void => {
            this.submitCurrentDraft();
          })
    }
    .width('100%')
    .height(COMMENT_INPUT_CAPSULE_HEIGHT)
    .onAreaChange((_oldValue: Area, newValue: Area): void => {
      const width = Number(newValue.width);
      if (width > 1 && Math.abs(width - this.inputBarWidthVp) > 1) {
        this.inputBarWidthVp = width;
      }
    })
  }

  private currentDraft(): string {
    return this.activeRoot !== undefined ? this.replyDraft : this.rootDraft;
  }

  private submitCurrentDraft(): void {
    if (this.submitting || this.deleting) {
      return;
    }
    this.controller?.submitComment(this.currentDraft()).then((submitted: boolean): void => {
      if (submitted) {
        if (this.activeRoot !== undefined) {
          this.replyDraft = '';
        } else {
          this.rootDraft = '';
        }
      }
    });
  }

  private ipLocation(comment: CommentItem): string {
    for (const tag of comment.commentTags) {
      if (tag.type === 'ip_info' && tag.text.trim().length > 0) {
        return tag.text;
      }
    }
    return '';
  }

  private applyState(state: CommentViewState): void {
    if (state.activeRoot !== undefined) {
      this.likeStateStore.sync([state.activeRoot]);
      this.likeStateStore.sync(state.items);
    }
    this.likeStateStore.sync(state.rootItems);
    this.likeStates = this.likeStateStore.snapshot();
    if (state.phase === CommentPhase.READY && this.phase !== CommentPhase.READY) {
      // 先排子评论（URGENT，插到队首），再排该内容的后续评论页（NORMAL，排在子评论之后）。
      preloadService().prefetchChildCommentsFor(state.rootItems);
      if (!(this.repository instanceof DefaultSegmentCommentRepository)) {
        preloadService().prefetchCommentPages(this.contentType, this.contentId);
      }
    }
    this.phase = state.phase;
    this.rootListItems = state.rootItems;
    this.childListItems = state.activeRoot !== undefined ? state.items : [];
    this.loadingMore = state.loadingMore;
    this.canLoadMore = state.canLoadMore;
    this.requiresLogin = state.requiresLogin;
    this.errorMessage = state.errorMessage ?? '';
    this.sortOrder = state.sortOrder;
    this.activeRoot = state.activeRoot;
    this.replyTarget = state.replyTarget;
    this.submitting = state.submitting;
    this.deleting = state.deleting;
    this.actionMessage = state.actionMessage ?? '';
    this.actionRequiresLogin = state.actionRequiresLogin;
    this.syncPageTitle();
  }
}

function twoDigits(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

function formatCommentTime(createdAtSeconds: number): string {
  if (!Number.isFinite(createdAtSeconds) || createdAtSeconds <= 0) {
    return '';
  }
  const date = new Date(createdAtSeconds * 1000);
  const now = new Date();
  const sameDay = date.getFullYear() === now.getFullYear() &&
    date.getMonth() === now.getMonth() && date.getDate() === now.getDate();
  if (sameDay) {
    return `${twoDigits(date.getHours())}:${twoDigits(date.getMinutes())}`;
  }
  const sameYear = date.getFullYear() === now.getFullYear();
  const datePart = sameYear
    ? `${twoDigits(date.getMonth() + 1)}-${twoDigits(date.getDate())}`
    : `${date.getFullYear()}-${twoDigits(date.getMonth() + 1)}-${twoDigits(date.getDate())}`;
  return `${datePart} ${twoDigits(date.getHours())}:${twoDigits(date.getMinutes())}`;
}
