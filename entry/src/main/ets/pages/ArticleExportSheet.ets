import { common } from '@kit.AbilityKit';
import { SegmentButton, SegmentButtonOptions } from '@kit.ArkUI';
import {
  allArticleExportImageWidths,
  AppPreferencesStore,
  ArticleExportImageWidth,
  articleExportImageWidthLabel,
  ArticleExportKind,
  ArticleExportSource,
  CommentRepository,
  DEFAULT_THEME_COLOR,
  themeColorContainerColor
} from 'data';
import {
  ArticleExportService,
  ArticleWebRenderJob,
  ArticleWebRenderMode
} from '../platform/ArticleExportService';
import { ExportDeliveryOutcome } from '../platform/ExportFileDelivery';
import { ArticleExportWebRenderer } from './ArticleExportWebRenderer';

function buildExportWidthSegmentOptions(themeColor: string): SegmentButtonOptions {
  return SegmentButtonOptions.tab({
    buttons: [
      { text: articleExportImageWidthLabel(ArticleExportImageWidth.NARROW) },
      { text: articleExportImageWidthLabel(ArticleExportImageWidth.STANDARD) },
      { text: articleExportImageWidthLabel(ArticleExportImageWidth.WIDE) }
    ],
    backgroundColor: $r('app.color.control_background'),
    fontColor: $r('app.color.secondary_text'),
    selectedBackgroundColor: themeColorContainerColor(themeColor),
    selectedFontColor: themeColor
  });
}

function widthIndexFor(width: ArticleExportImageWidth): number {
  const widths = allArticleExportImageWidths();
  const idx = widths.indexOf(width);
  return idx >= 0 ? idx : 1;
}

/**
 * 回答/文章多格式导出弹层（对齐上游 ExportDialogComponent）：
 * 支持导出 PDF、离线 HTML、长图、带热门评论长图（0..10 条）、复制 Markdown，
 * 以及版心宽度切换（窄/标准/宽，持久化至 articleExportImageWidth）与底部知乎++项目说明开关。
 */
@Component
export struct ArticleExportSheet {
  @Prop source: ArticleExportSource = {
    kind: ArticleExportKind.ANSWER,
    id: '',
    title: '',
    authorName: '',
    authorBio: '',
    authorAvatarSrc: '',
    voteUpCount: 0,
    commentCount: 0,
    contentHtml: '',
    createdAt: 0,
    updatedAt: 0
  };
  commentRepositoryFactory: () => CommentRepository | undefined = (): CommentRepository | undefined => undefined;
  onDismiss: () => void = (): void => {};
  onExportingChanged: (exporting: boolean) => void = (): void => {};

  @StorageProp('resolvedThemeColor') @Watch('onResolvedThemeColorChanged')
  private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  @State private isExporting: boolean = false;
  @State private exportingStatus: string = '导出中...';
  @State private commentCount: number = 3;
  @State private includeAppAttribution: boolean = true;
  @State private imageWidth: ArticleExportImageWidth = ArticleExportImageWidth.STANDARD;
  @State private widthIndexes: Array<number> = [1];
  @State private widthSegmentOptions: SegmentButtonOptions = buildExportWidthSegmentOptions(
    AppStorage.get<string>('resolvedThemeColor') ?? DEFAULT_THEME_COLOR
  );
  @State private activeWebJob: ArticleWebRenderJob | undefined = undefined;

  private readonly exportService: ArticleExportService = new ArticleExportService();
  private preferencesStore: AppPreferencesStore | undefined = undefined;
  private nextWebJobId: number = 1;
  private activeWebJobIncludeComments: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (context !== undefined) {
      this.preferencesStore = new AppPreferencesStore(context);
      void this.preferencesStore.loadArticleExportImageWidth()
        .then((savedWidth: ArticleExportImageWidth): void => {
          if (this.disposed) {
            return;
          }
          this.imageWidth = savedWidth;
          this.widthIndexes = [widthIndexFor(savedWidth)];
        })
        .catch((): void => {});
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.activeWebJob = undefined;
    if (this.isExporting) {
      this.onExportingChanged(false);
    }
  }

  private onResolvedThemeColorChanged(): void {
    this.widthSegmentOptions = buildExportWidthSegmentOptions(this.resolvedThemeColor);
  }

  private setExporting(active: boolean, status: string = '导出中...'): void {
    this.isExporting = active;
    this.exportingStatus = status;
    this.onExportingChanged(active);
  }

  private showToast(message: string, duration: number = 2200): void {
    if (this.disposed) {
      return;
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: duration });
    } catch (_error) {
    }
  }

  private hostContext(): common.Context | undefined {
    return this.getUIContext().getHostContext();
  }

  private selectImageWidth(index: number): void {
    if (this.isExporting) {
      return;
    }
    const widths = allArticleExportImageWidths();
    const chosen = index >= 0 && index < widths.length ? widths[index] : ArticleExportImageWidth.STANDARD;
    this.imageWidth = chosen;
    this.widthIndexes = [widthIndexFor(chosen)];
    if (this.preferencesStore !== undefined) {
      void this.preferencesStore.saveArticleExportImageWidth(chosen).catch((): void => {});
    }
  }

  private async handleCopyMarkdown(): Promise<void> {
    if (this.isExporting) {
      return;
    }
    this.setExporting(true, '正在转换 Markdown...');
    try {
      await this.exportService.copyMarkdown(this.source);
      this.showToast('文章已复制到剪贴板');
      this.setExporting(false);
      this.onDismiss();
    } catch (_error) {
      this.showToast('未能写入剪贴板，请允许剪贴板权限后重试', 3000);
      this.setExporting(false);
    }
  }

  private async handleExportHtml(): Promise<void> {
    if (this.isExporting) {
      return;
    }
    const context = this.hostContext();
    if (context === undefined) {
      this.showToast('当前没有可用于保存的活动窗口，请返回应用后重试');
      return;
    }
    this.setExporting(true, '正在内联图片并导出 HTML...');
    try {
      const outcome = await this.exportService.exportOfflineHtml(
        context,
        this.source,
        this.includeAppAttribution
      );
      if (this.disposed) {
        return;
      }
      this.setExporting(false);
      if (outcome === ExportDeliveryOutcome.SAVED) {
        this.showToast('文件已导出到所选位置');
        this.onDismiss();
      }
    } catch (error) {
      if (this.disposed) {
        return;
      }
      const detail = error instanceof Error ? error.message : '未知错误';
      this.showToast(`HTML 导出失败: ${detail}`, 3000);
      this.setExporting(false);
    }
  }

  private async handleExportPdf(): Promise<void> {
    if (this.isExporting) {
      return;
    }
    if (this.hostContext() === undefined) {
      this.showToast('当前没有可用于保存的活动窗口，请返回应用后重试');
      return;
    }
    this.activeWebJobIncludeComments = false;
    this.setExporting(true, '正在准备 PDF 内容...');
    try {
      const renderHtml = await this.exportService.prepareOfflineHtmlForWebRender(
        this.source,
        this.includeAppAttribution,
        ArticleExportImageWidth.STANDARD
      );
      if (this.disposed) {
        return;
      }
      this.exportingStatus = '正在生成 PDF...';
      const jobId = this.nextWebJobId;
      this.nextWebJobId += 1;
      this.activeWebJob = {
        id: jobId,
        mode: ArticleWebRenderMode.PDF,
        html: renderHtml,
        width: ArticleExportImageWidth.STANDARD,
        timeoutMs: 30000
      };
    } catch (error) {
      if (this.disposed) {
        return;
      }
      const detail = error instanceof Error ? error.message : '未知错误';
      this.showToast(`PDF 导出失败：${detail}`, 3000);
      this.setExporting(false);
    }
  }

  private async handleExportImage(includeComments: boolean): Promise<void> {
    if (this.isExporting) {
      return;
    }
    if (this.hostContext() === undefined) {
      this.showToast('当前没有可用于保存的活动窗口，请返回应用后重试');
      return;
    }
    this.activeWebJobIncludeComments = includeComments;
    this.setExporting(true, includeComments ? '正在获取热门评论并准备图片...' : '正在准备图片内容...');
    const commentRepo = includeComments && this.commentCount > 0 ? this.commentRepositoryFactory() : undefined;
    try {
      const commentsHtml = includeComments && this.commentCount > 0
        ? await this.exportService.buildTopCommentsSectionHtml(this.source, this.commentCount, commentRepo)
        : '';
      if (this.disposed) {
        return;
      }
      const renderHtml = await this.exportService.prepareOfflineHtmlForWebRender(
        this.source,
        this.includeAppAttribution,
        this.imageWidth,
        commentsHtml
      );
      if (this.disposed) {
        return;
      }
      this.exportingStatus = '正在渲染长图...';
      const jobId = this.nextWebJobId;
      this.nextWebJobId += 1;
      this.activeWebJob = {
        id: jobId,
        mode: ArticleWebRenderMode.IMAGE,
        html: renderHtml,
        width: this.imageWidth,
        timeoutMs: 30000
      };
    } catch (error) {
      if (this.disposed) {
        return;
      }
      const detail = error instanceof Error ? error.message : '未知错误';
      this.showToast(
        includeComments ? `带评论图片导出失败: ${detail}` : `图片导出失败: ${detail}`,
        3000
      );
      this.setExporting(false);
    } finally {
      commentRepo?.cancel();
    }
  }

  private async handleWebPdfReady(jobId: number, pdfBytes: Uint8Array): Promise<void> {
    if (this.disposed || this.activeWebJob === undefined || this.activeWebJob.id !== jobId) {
      return;
    }
    this.activeWebJob = undefined;
    const context = this.hostContext();
    if (context === undefined) {
      this.showToast('当前没有可用于保存的活动窗口，请返回应用后重试');
      this.setExporting(false);
      return;
    }
    this.exportingStatus = '请选择 PDF 保存位置...';
    try {
      const outcome = await this.exportService.saveRenderedPdf(context, this.source, pdfBytes);
      if (this.disposed) {
        return;
      }
      this.setExporting(false);
      if (outcome === ExportDeliveryOutcome.SAVED) {
        this.showToast('文件已导出到所选位置');
        this.onDismiss();
      }
    } catch (error) {
      if (this.disposed) {
        return;
      }
      const detail = error instanceof Error ? error.message : '未知错误';
      this.showToast(`PDF 导出失败：${detail}`, 3000);
      this.setExporting(false);
    }
  }

  private async handleWebImageReady(jobId: number, jpegBuffer: ArrayBuffer): Promise<void> {
    if (this.disposed || this.activeWebJob === undefined || this.activeWebJob.id !== jobId) {
      return;
    }
    this.activeWebJob = undefined;
    const includeComments = this.activeWebJobIncludeComments;
    const context = this.hostContext();
    if (context === undefined) {
      this.showToast('当前没有可用于保存的活动窗口，请返回应用后重试');
      this.setExporting(false);
      return;
    }
    this.exportingStatus = '正在保存到相册...';
    try {
      const outcome = await this.exportService.saveRenderedImage(context, this.source, jpegBuffer);
      if (this.disposed) {
        return;
      }
      this.setExporting(false);
      if (outcome === ExportDeliveryOutcome.SAVED) {
        this.showToast(includeComments ? '带评论图片已保存到相册' : '图片已保存到相册');
        this.onDismiss();
      }
    } catch (error) {
      if (this.disposed) {
        return;
      }
      const detail = error instanceof Error ? error.message : '未知错误';
      this.showToast(
        includeComments ? `带评论图片导出失败: ${detail}` : `图片导出失败: ${detail}`,
        3000
      );
      this.setExporting(false);
    }
  }

  private handleWebRenderError(jobId: number, message: string): void {
    if (this.disposed || this.activeWebJob === undefined || this.activeWebJob.id !== jobId) {
      return;
    }
    const mode = this.activeWebJob.mode;
    const includeComments = this.activeWebJobIncludeComments;
    this.activeWebJob = undefined;
    this.setExporting(false);
    if (mode === ArticleWebRenderMode.PDF) {
      this.showToast(`PDF 导出失败：${message}`, 3000);
    } else if (includeComments) {
      this.showToast(`带评论图片导出失败: ${message}`, 3000);
    } else {
      this.showToast(`图片导出失败: ${message}`, 3000);
    }
  }

  @Builder
  private exportOptionCard(
    id: string,
    title: string,
    description: string,
    icon: Resource,
    emphasized: boolean,
    onAction: () => void
  ) {
    Row({ space: 14 }) {
      SymbolGlyph(icon)
        .fontSize(22)
        .fontColor([emphasized ? this.resolvedThemeColor : $r('app.color.primary_text')])
      Column({ space: 3 }) {
        Text(title)
          .fontSize($r('app.float.body_font_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(emphasized ? this.resolvedThemeColor : $r('app.color.primary_text'))
          .width('100%')
        if (description.length > 0) {
          Text(description)
            .fontSize($r('app.float.caption_font_size'))
            .fontColor($r('app.color.secondary_text'))
            .lineHeight(18)
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([$r('app.color.secondary_text')])
    }
    .id(id)
    .width('100%')
    .padding({ left: 16, right: 14, top: 13, bottom: 13 })
    .borderRadius(14)
    .backgroundColor(emphasized
      ? themeColorContainerColor(this.resolvedThemeColor)
      : $r('app.color.control_background'))
    .opacity(this.isExporting ? 0.5 : 1)
    .enabled(!this.isExporting)
    .onClick((): void => {
      onAction();
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.activeWebJob !== undefined) {
        ArticleExportWebRenderer({
          job: this.activeWebJob,
          onPdfReady: (jobId: number, pdfBytes: Uint8Array): void => {
            void this.handleWebPdfReady(jobId, pdfBytes);
          },
          onImageReady: (jobId: number, jpegBuffer: ArrayBuffer): void => {
            void this.handleWebImageReady(jobId, jpegBuffer);
          },
          onRenderError: (jobId: number, message: string): void => {
            this.handleWebRenderError(jobId, message);
          }
        })
      }

      Scroll() {
        Column({ space: 12 }) {
          Text('导出文章')
            .id('export_sheet_title')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.primary_text'))
            .width('100%')
            .padding({ bottom: 4 })

          Column({ space: 8 }) {
            this.exportOptionCard(
              'export_option_pdf',
              '导出为 PDF',
              '导出可选取文字的 PDF；分页和保存方式由平台决定。',
              $r('sys.symbol.doc_text'),
              false,
              (): void => {
                void this.handleExportPdf();
              }
            )
            this.exportOptionCard(
              'export_option_html',
              '导出为 HTML',
              '图片随文件保存，可离线查看',
              $r('sys.symbol.download'),
              false,
              (): void => {
                void this.handleExportHtml();
              }
            )
            this.exportOptionCard(
              'export_option_image',
              '导出为图片',
              '',
              $r('sys.symbol.picture'),
              false,
              (): void => {
                void this.handleExportImage(false);
              }
            )
            this.exportOptionCard(
              'export_option_markdown',
              '复制 Markdown',
              '',
              $r('sys.symbol.doc_filled_on_doc'),
              false,
              (): void => {
                void this.handleCopyMarkdown();
              }
            )
          }
          .width('100%')

          Divider().color($r('app.color.divider_color')).margin({ top: 4, bottom: 2 })

          Column({ space: 8 }) {
            Text('带评论导出')
              .fontSize($r('app.float.body_font_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.primary_text'))
              .width('100%')

            Row() {
              Text(`包含评论数量: ${this.commentCount} 条`)
                .id('export_comment_count_label')
                .fontSize($r('app.float.secondary_font_size'))
                .fontColor($r('app.color.secondary_text'))
            }
            .width('100%')

            Slider({
              value: this.commentCount,
              min: 0,
              max: 10,
              step: 1,
              style: SliderStyle.OutSet
            })
              .id('export_comment_count_slider')
              .width('100%')
              .selectedColor(this.resolvedThemeColor)
              .blockColor(this.resolvedThemeColor)
              .trackColor($r('app.color.control_background'))
              .showSteps(true)
              .enabled(!this.isExporting)
              .onChange((value: number): void => {
                this.commentCount = Math.max(0, Math.min(10, Math.round(value)));
              })

            this.exportOptionCard(
              'export_option_image_comments',
              '导出图片（含评论）',
              '',
              $r('sys.symbol.message'),
              true,
              (): void => {
                void this.handleExportImage(true);
              }
            )
          }
          .width('100%')

          Column({ space: 8 }) {
            Text('图片宽度')
              .fontSize($r('app.float.secondary_font_size'))
              .fontColor($r('app.color.secondary_text'))
              .width('100%')

            SegmentButton({
              options: this.widthSegmentOptions,
              selectedIndexes: $widthIndexes,
              onItemClicked: (index: number): void => {
                this.selectImageWidth(index);
              }
            })
              .id('export_image_width_segment')
              .width('100%')
              .height(38)
              .enabled(!this.isExporting)
          }
          .width('100%')
          .padding({ top: 4 })

          Row({ space: 10 }) {
            Checkbox({ name: 'export_attribution_checkbox' })
              .id('export_attribution_checkbox')
              .select(this.includeAppAttribution)
              .selectedColor(this.resolvedThemeColor)
              .shape(CheckBoxShape.ROUNDED_SQUARE)
              .enabled(!this.isExporting)
              .onChange((checked: boolean): void => {
                this.includeAppAttribution = checked;
              })

            Text('在导出底部加入知乎++开源项目说明')
              .fontSize($r('app.float.secondary_font_size'))
              .fontColor($r('app.color.secondary_text'))
              .layoutWeight(1)
          }
          .id('export_attribution_row')
          .width('100%')
          .padding({ top: 6, bottom: 2 })
          .alignItems(VerticalAlign.Center)
          .enabled(!this.isExporting)
          .onClick((): void => {
            if (!this.isExporting) {
              this.includeAppAttribution = !this.includeAppAttribution;
            }
          })

          if (this.isExporting) {
            Row({ space: 10 }) {
              LoadingProgress()
                .width(20)
                .height(20)
                .color(this.resolvedThemeColor)
              Text(this.exportingStatus)
                .id('export_busy_status')
                .fontSize($r('app.float.secondary_font_size'))
                .fontColor($r('app.color.secondary_text'))
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 4, bottom: 2 })
          }

          Button('取消')
            .id('export_sheet_cancel')
            .width('100%')
            .height(44)
            .borderRadius(12)
            .backgroundColor($r('app.color.control_background'))
            .fontColor($r('app.color.primary_text'))
            .enabled(!this.isExporting)
            .opacity(this.isExporting ? 0.5 : 1)
            .margin({ top: 4 })
            .onClick((): void => {
              if (!this.isExporting) {
                this.onDismiss();
              }
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 18, bottom: 24 })
      }
      .width('100%')
      .scrollBar(BarState.Off)
      .backgroundColor($r('app.color.surface_background'))
    }
    .width('100%')
    .clip(true)
  }
}
