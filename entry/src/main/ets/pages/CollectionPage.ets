import { FEED_DIVIDER_ITEM_HORIZONTAL_PADDING_VP } from './AppPageChrome';
import { CenteredOverlayDialog } from './CenteredOverlayDialog';
import {
  buildFlowListSections,
  flowListCard,
  flowListChrome,
  FlowListItem,
  FlowListSource
} from './FlowListSource';
import {
  feedMinCardWidthVp,
  resolveWideColumnSpec,
  WideColumnSpec
} from './FeedWaterfallLayout';
import { AppDestination, AppDestinationName } from 'core';
import {
  onThemeColor,
  CollectionRepository,
  CollectionSummary,
  DEFAULT_THEME_COLOR,
  FeedCardStyle,
  LoginSessionGateway
} from 'data';
import {
  CollectionController,
  CollectionPhase,
  CollectionViewState
} from './CollectionState';

@Component
export struct CollectionPage {
  identifier: string = '';
  repository: CollectionRepository | undefined = undefined;
  session: LoginSessionGateway | undefined = undefined;
  navigate: (destination: AppDestination) => void = (_destination: AppDestination): void => {
  };
  onBack: () => void = (): void => {};
  @State private phase: CollectionPhase = CollectionPhase.IDLE;
  @State private items: Array<CollectionSummary> = [];
  @State private loadingMore: boolean = false;
  @State private canLoadMore: boolean = false;
  @State private requiresLogin: boolean = false;
  @State private busy: boolean = false;
  @State private errorMessage: string = '';
  @State private showCreateDialog: boolean = false;
  @State private createTitle: string = '';
  @State private createDescription: string = '';
  @State private createIsPublic: boolean = false;
  @State private actionTarget?: CollectionSummary = undefined;
  @State private showActionSheet: boolean = false;
  @State private pendingDelete?: CollectionSummary = undefined;
  @State @Watch('deleteDialogChanged') private showDeleteSheet: boolean = false;
  @StorageProp('bottomRectHeight') private bottomRectHeightVp: number = 0;
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  @StorageProp('systemFontSizeScale') @Watch('onLayoutDriverChanged') private systemFontSizeScale: number = 1;
  @StorageProp('feedCardStyle') @Watch('onLayoutDriverChanged') private feedCardStyle: string = FeedCardStyle.DIVIDER;
  @State @Watch('onLayoutDriverChanged') private pageWidthVp: number = 0;
  private readonly flowSource: FlowListSource = new FlowListSource();
  @State private flowSections: WaterFlowSections = new WaterFlowSections();
  private controller?: CollectionController;

  /** 宽屏多列规格：内容 1120vp 居中，收藏夹卡按信息流断点分列（最小卡宽随字号缩放）。 */
  private wideSpec(): WideColumnSpec {
    return resolveWideColumnSpec(this.pageWidthVp, feedMinCardWidthVp(this.systemFontSizeScale));
  }

  private onLayoutDriverChanged(): void {
    this.rebuildFlowLayout();
  }

  /** 瀑布流布局快照：收藏夹卡进内容列 section，加载尾通栏；页宽/字号/数据变化时重建。 */
  private rebuildFlowLayout(): void {
    const entries: FlowListItem[] = [];
    for (let index = 0; index < this.items.length; index += 1) {
      const collection: CollectionSummary = this.items[index];
      entries.push(flowListCard(`collections_${collection.id}`, index, collection));
    }
    if (this.loadingMore || this.canLoadMore) {
      entries.push(flowListChrome('collections_load_more', 'footer'));
    }
    this.flowSource.replace(entries);
    const gap = this.wideSpec().columns > 1 || this.usesCardSurface() ? 10 : 0;
    this.flowSections.splice(0, this.flowSections.length(),
      buildFlowListSections(entries, this.wideSpec().columns, gap));
  }

  private deleteDialog: CustomDialogController = new CustomDialogController({
    builder: CenteredOverlayDialog({ content: (): void => { this.deleteConfirmation(); } }),
    alignment: DialogAlignment.Center,
    autoCancel: true,
    maskColor: '#99000000',
    backgroundColor: $r('app.color.surface_background'),
    cancel: (): void => { this.showDeleteSheet = false; }
  });

  private deleteDialogChanged(): void {
    if (this.showDeleteSheet) {
      this.deleteDialog.open();
    } else {
      this.deleteDialog.close();
    }
  }

  aboutToAppear(): void {
    // P3-7：返回栈重显（页面实例与状态保留）时 aboutToAppear 可能再次触发；
    // 控制器仍存活时直接复用，避免 loadInitial 清空列表并重载导致滚动位置丢失。
    if (this.controller !== undefined) {
      this.controller.activate();
      return;
    }
    const repository = this.repository;
    const session = this.session;
    if (repository === undefined || session === undefined) {
      this.phase = CollectionPhase.ERROR;
      this.errorMessage = '收藏夹数据源未配置';
      return;
    }
    this.controller = new CollectionController(
      this.identifier,
      repository,
      session,
      (state: CollectionViewState): void => this.applyState(state)
    );
    this.controller.activate();
    this.controller.loadInitial();
  }

  aboutToDisappear(): void {
    this.controller?.deactivate();
    this.controller = undefined;
    this.actionTarget = undefined;
    this.showActionSheet = false;
    this.pendingDelete = undefined;
    this.showDeleteSheet = false;
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column({ space: $r('app.float.spacing_medium') }) {
        if (this.phase === CollectionPhase.IDLE || this.phase === CollectionPhase.LOADING) {
          this.statusPanel('正在加载收藏夹…', false, 'collections_loading')
        } else if (this.phase === CollectionPhase.ERROR) {
          this.statusPanel(this.errorMessage, true, 'collections_error')
        } else if (this.phase === CollectionPhase.EMPTY) {
          this.statusPanel('还没有收藏夹，点击右下角新建', true, 'collections_empty')
        } else {
          if (this.errorMessage.length > 0) {
            Row({ space: $r('app.float.spacing_small') }) {
              Text(this.errorMessage)
                .fontSize($r('app.float.secondary_font_size'))
                .fontColor($r('app.color.secondary_text'))
                .layoutWeight(1)
              if (this.requiresLogin) {
                Button('去登录')
                  .backgroundColor(this.resolvedThemeColor)
                  .fontColor(onThemeColor(this.resolvedThemeColor))
                  .id('collections_login')
                  .onClick((): void => this.navigate({ name: AppDestinationName.LOGIN }))
              } else {
                Button('重试')
                  .backgroundColor(this.resolvedThemeColor)
                  .fontColor(onThemeColor(this.resolvedThemeColor))
                  .id('collections_retry_more')
                  .onClick(() => this.controller?.retry())
              }
            }
            .width('100%')
            .padding($r('app.float.spacing_small'))
            .borderRadius($r('app.float.card_radius'))
            .backgroundColor($r('app.color.surface_background'))
          }

          WaterFlow({ sections: this.flowSections, layoutMode: WaterFlowLayoutMode.SLIDING_WINDOW }) {
            LazyForEach(this.flowSource, (entry: FlowListItem) => {
              FlowItem() {
                if (entry.label === 'footer') {
                  Button(this.loadingMore ? '正在加载更多…' : '加载更多')
                    .backgroundColor(this.resolvedThemeColor)
                    .fontColor(onThemeColor(this.resolvedThemeColor))
                    .id('collections_load_more')
                    .width('100%')
                    .fontSize($r('app.float.secondary_font_size'))
                    .enabled(!this.loadingMore && !this.busy)
                    .onClick(() => this.controller?.loadMore())
                } else {
                  this.collectionCard(entry.payload as CollectionSummary)
                }
              }
              .width('100%')
            }, (entry: FlowListItem): string => entry.key)
          }
          .id('collections_list')
          .width('100%')
          .scrollBar(BarState.Off)
          .layoutWeight(1)
          .cachedCount(Math.max(6, this.wideSpec().columns * 2))
          .edgeEffect(EdgeEffect.Spring)
          .onReachEnd(() => this.controller?.loadMore())
        }

      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .height('100%')
      .padding({
        left: this.wideSpec().paddingVp,
        right: this.wideSpec().paddingVp,
        top: 94,
        bottom: $r('app.float.page_padding')
      })
      .backgroundColor($r('app.color.page_background'))
      .onAreaChange((_oldArea: Area, area: Area): void => {
        const width: number = Number(area.width);
        if (width > 0 && Math.abs(width - this.pageWidthVp) > 0.5) {
          this.pageWidthVp = width;
        }
      })

      if (this.phase === CollectionPhase.READY || this.phase === CollectionPhase.EMPTY) {
        // FAB 悬浮在 AppShell 底部页签之上：页签 barHeight 64 + barBottomMargin（bottomRectHeight）
        // + 悬浮渐变遮罩余量 12，避免被页签遮挡（对齐上游 Scaffold FAB 位于内容之上的行为）。
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          if (this.busy) {
            LoadingProgress()
              .width(20)
              .height(20)
              .color(Color.White)
          } else {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(20)
              .fontColor([Color.White])
          }
        }
          .id('collections_create_button')
          .width(48)
          .height(48)
          .padding(0)
          .borderRadius(24)
          .backgroundColor(this.resolvedThemeColor)
          .margin({
            right: $r('app.float.page_padding'),
            bottom: Math.max(this.bottomRectHeightVp, 0) + 76
          })
          .accessibilityText('新建收藏夹')
          .enabled(!this.busy)
          .onClick((): void => {
            this.openCreateDialog();
          })
      }

      Column()
        .bindSheet(this.showCreateDialog, this.createDialog(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          maskColor: '#66000000',
          backgroundColor: $r('app.color.surface_background'),
          onDisappear: (): void => {
            if (this.showCreateDialog) {
              this.showCreateDialog = false;
            }
          }
        })
      Column()
        .bindSheet(this.showActionSheet, this.collectionActionSheet(), {
          height: SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: false,
          maskColor: '#66000000',
          backgroundColor: $r('app.color.surface_background'),
          onDisappear: (): void => {
            if (this.showActionSheet) {
              this.showActionSheet = false;
            }
            this.actionTarget = undefined;
          }
        })
    }
    .id('collections_page')
    .width('100%')
    .height('100%')
  }

  private usesCardSurface(): boolean {
    return this.feedCardStyle === FeedCardStyle.CARD;
  }

  @Builder
  private collectionCard(collection: CollectionSummary) {
    Column({ space: $r('app.float.spacing_small') }) {
      Row({ space: $r('app.float.spacing_small') }) {
        Text(collection.title)
          .fontSize($r('app.float.heading_font_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
        Text(collection.isPublic ? '公开' : '私密')
          .fontSize($r('app.float.caption_font_size'))
          .fontColor($r('app.color.secondary_text'))
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.ellipsis_circle'))
            .fontSize(20)
            .fontColor([$r('app.color.primary_text')])
        }
          .id(`collections_actions_${collection.id}`)
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .accessibilityText('收藏夹操作')
          .enabled(!this.busy)
          .onClick((): void => this.openActionSheet(collection))
      }
      .width('100%')

      if (collection.description.trim().length > 0) {
        Text(collection.description)
          .fontSize($r('app.float.body_font_size'))
          .fontColor($r('app.color.secondary_text'))
          .width('100%')
          .maxLines(3)
      }

      Text(`${collection.itemCount} 篇内容 · ${collection.followerCount} 人关注`)
        .fontSize($r('app.float.caption_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .width('100%')

    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({
      left: this.usesCardSurface() ? $r('app.float.card_padding') : FEED_DIVIDER_ITEM_HORIZONTAL_PADDING_VP,
      right: this.usesCardSurface() ? $r('app.float.card_padding') : FEED_DIVIDER_ITEM_HORIZONTAL_PADDING_VP,
      top: $r('app.float.card_padding'),
      bottom: $r('app.float.card_padding')
    })
    .borderRadius(this.usesCardSurface() ? $r('app.float.card_radius') : 0)
    .backgroundColor(this.usesCardSurface() ? $r('app.color.surface_background') : Color.Transparent)
    .border({
      width: { bottom: !this.usesCardSurface() ? 1 : 0 },
      color: $r('app.color.divider_color'),
      radius: this.usesCardSurface() ? $r('app.float.card_radius') : 0
    })
    .enabled(!this.busy)
    .onClick((): void => this.openCollection(collection))
  }

  @Builder
  private collectionActionSheet() {
    Column({ space: $r('app.float.spacing_medium') }) {
      Row({ space: $r('app.float.spacing_small') }) {
        Text(this.actionTarget?.title ?? '收藏夹操作')
          .fontSize($r('app.float.heading_font_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
          .maxLines(1)
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(20)
            .fontColor([$r('app.color.primary_text')])
        }
          .id('collections_actions_close')
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .accessibilityText('关闭收藏夹操作')
          .onClick((): void => this.closeActionSheet())
      }
      .width('100%')
      Button('打开')
        .backgroundColor(this.resolvedThemeColor)
        .fontColor(onThemeColor(this.resolvedThemeColor))
        .id(`collections_open_${this.actionTarget?.id ?? ''}`)
        .width('100%')
        .enabled(this.actionTarget !== undefined && !this.busy)
        .onClick((): void => {
          const target = this.actionTarget;
          this.closeActionSheet();
          if (target !== undefined) {
            this.openCollection(target);
          }
        })
      Button('删除收藏夹')
        .id(`collections_delete_${this.actionTarget?.id ?? ''}`)
        .width('100%')
        .fontColor($r('app.color.error_text'))
        .backgroundColor(Color.Transparent)
        .enabled(this.actionTarget !== undefined && !this.busy)
        .onClick((): void => {
          const target = this.actionTarget;
          this.closeActionSheet();
          if (target !== undefined) {
            this.pendingDelete = target;
            this.showDeleteSheet = true;
          }
        })
    }
    .width('100%')
    .padding($r('app.float.spacing_medium'))
    .backgroundColor($r('app.color.surface_background'))
  }

  @Builder
  private statusPanel(message: string, retry: boolean, testId: string) {
    Column({ space: $r('app.float.spacing_medium') }) {
      if (testId === 'collections_loading') {
        LoadingProgress()
          .id('collections_loading_progress')
          .width(40)
          .height(40)
          .color(this.resolvedThemeColor)
      }
      Text(message)
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .textAlign(TextAlign.Center)
        .width('100%')
      if (retry) {
        if (this.requiresLogin) {
          Button('去登录')
            .backgroundColor(this.resolvedThemeColor)
            .fontColor(onThemeColor(this.resolvedThemeColor))
            .id('collections_status_login')
            .fontSize($r('app.float.body_font_size'))
            .onClick((): void => this.navigate({ name: AppDestinationName.LOGIN }))
        } else {
          Button('重新加载')
            .backgroundColor(this.resolvedThemeColor)
            .fontColor(onThemeColor(this.resolvedThemeColor))
            .id(`${testId}_retry`)
            .fontSize($r('app.float.body_font_size'))
            .onClick(() => this.controller?.retry())
        }
      }
    }
    .id(testId)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private createDialog() {
    Column({ space: $r('app.float.spacing_medium') }) {
      Text('新建收藏夹')
        .fontSize($r('app.float.heading_font_size'))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.primary_text'))
        .width('100%')
      TextInput({ text: this.createTitle, placeholder: '收藏夹名称' })
        .id('collections_create_title_input')
        .width('100%')
        .maxLength(50)
        .onChange((value: string): void => {
          this.createTitle = value;
        })
      TextInput({ text: this.createDescription, placeholder: '描述（可选）' })
        .id('collections_create_description_input')
        .width('100%')
        .maxLength(200)
        .onChange((value: string): void => {
          this.createDescription = value;
        })
      Row({ space: $r('app.float.spacing_small') }) {
        Text('公开收藏夹')
          .fontSize($r('app.float.body_font_size'))
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.createIsPublic })
          .id('collections_create_public_toggle')
          .selectedColor(this.resolvedThemeColor)
          .onChange((value: boolean): void => {
            this.createIsPublic = value;
          })
      }
      .width('100%')
      if (this.errorMessage.length > 0 && this.phase !== CollectionPhase.ERROR) {
        Text(this.errorMessage)
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor($r('app.color.error_text'))
          .width('100%')
      }
      Row({ space: $r('app.float.spacing_small') }) {
        Button('取消')
          .backgroundColor($r('app.color.control_background'))
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
          .enabled(!this.busy)
          .onClick((): void => {
            this.closeCreateDialog();
          })
        Button(this.busy ? '创建中…' : '创建')
          .backgroundColor(this.resolvedThemeColor)
          .fontColor(onThemeColor(this.resolvedThemeColor))
          .id('collections_create_submit')
          .layoutWeight(1)
          .enabled(!this.busy && this.createTitle.trim().length > 0)
          .onClick((): void => {
            this.submitCreate();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding($r('app.float.spacing_medium'))
    .backgroundColor($r('app.color.surface_background'))
    .borderRadius($r('app.float.card_radius'))
  }

  @Builder
  private deleteConfirmation() {
    Column({ space: $r('app.float.spacing_small') }) {
      Text('删除收藏夹「' + (this.pendingDelete?.title ?? '') + '」？此操作无法撤销。')
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.primary_text'))
        .width('100%')
      Row({ space: $r('app.float.spacing_small') }) {
        Button('取消')
          .backgroundColor($r('app.color.control_background'))
          .fontColor($r('app.color.primary_text'))
          .layoutWeight(1)
          .enabled(!this.busy)
          .onClick((): void => {
            this.showDeleteSheet = false;
            this.pendingDelete = undefined;
          })
        Button('确认删除')
          .backgroundColor(this.resolvedThemeColor)
          .fontColor(onThemeColor(this.resolvedThemeColor))
          .id('collections_delete_confirm')
          .layoutWeight(1)
          .enabled(!this.busy)
          .onClick((): void => {
            const target = this.pendingDelete;
            this.showDeleteSheet = false;
            this.pendingDelete = undefined;
            if (target !== undefined) {
              this.controller?.deleteCollection(target.id);
            }
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding($r('app.float.spacing_medium'))
    .backgroundColor($r('app.color.surface_background'))
    .borderRadius($r('app.float.card_radius'))
  }

  private openCreateDialog(): void {
    this.createTitle = '';
    this.createDescription = '';
    this.createIsPublic = false;
    this.showCreateDialog = true;
  }

  private closeCreateDialog(): void {
    this.showCreateDialog = false;
  }

  private openCollection(collection: CollectionSummary): void {
    this.navigate({ name: AppDestinationName.COLLECTION, id: collection.id });
  }

  private openActionSheet(collection: CollectionSummary): void {
    this.actionTarget = collection;
    this.showActionSheet = true;
  }

  private closeActionSheet(): void {
    this.showActionSheet = false;
    this.actionTarget = undefined;
  }

  private submitCreate(): void {
    if (this.busy) {
      return;
    }
    this.controller?.createCollection(this.createTitle, this.createDescription, this.createIsPublic).then(
      (created: boolean): void => {
        if (created) {
          this.closeCreateDialog();
        }
      }
    );
  }

  private applyState(state: CollectionViewState): void {
    this.phase = state.phase;
    this.items = state.items;
    this.loadingMore = state.loadingMore;
    this.canLoadMore = state.canLoadMore;
    this.requiresLogin = state.requiresLogin;
    this.busy = state.busy;
    this.errorMessage = state.errorMessage ?? '';
    this.rebuildFlowLayout();
  }
}
