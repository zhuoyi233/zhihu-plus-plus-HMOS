import {
  AppPreferencesStore,
  DEFAULT_THEME_COLOR,
  DEFAULT_READING_TRANSITION_TEXT,
  CommentSortOrder,
  defaultReadingPreferences,
  FeedCardStyle,
  normalizeReadingPreferences,
  ReadingPreferences,
  ReadingPublishedTimeMode,
  ReadingRelativeTimePrecision,
  ReadingTemplateField
} from 'data';
import { getAbilityContext } from '../entryability/AbilityContextHolder';
import { HarmonyOSCapabilities } from '../common/platform/HarmonyOSCapabilities';
import { currentReadingPosition, hasReadingSession, stopReading } from './ReadingPlayerRuntime';
import { buildReadingTemplatePreview, readingFieldHint, readingFieldLabel } from './ReadingSpeechTemplate';
import { AppNavigationRow, FLOATING_TITLE_BAR_OFFSET, floatingTitleBarOffset } from './AppPageChrome';
import { settingsGroupBackground, settingsGroupRadius } from './AccountSettingsLayout';
import { SettingsHighlightGroup } from '../components/SettingsSearchHighlight';
import { SettingsSearchLocationRunner } from './SettingsSearchLocationRunner';
import { readLocationRequest, SettingsPaneId, SettingsSearchLocationRequest } from './SettingsSearchTarget';

/** 连续朗读条数可选项（存储范围 1–100）。 */
const QUEUE_LIMIT_CHOICES: Array<number> = [1, 3, 5, 10, 20, 50, 100];
/** 朗读评论条数可选项（存储范围 0–50）。 */
const COMMENT_COUNT_CHOICES: Array<number> = [1, 3, 5, 10, 20, 50];
const PRECISION_CHOICES: Array<ReadingRelativeTimePrecision> = [ReadingRelativeTimePrecision.SECOND,
  ReadingRelativeTimePrecision.HOUR, ReadingRelativeTimePrecision.DAY];

function precisionText(precision: ReadingRelativeTimePrecision): string {
  return precision === ReadingRelativeTimePrecision.DAY ? '精确到天' :
    (precision === ReadingRelativeTimePrecision.HOUR ? '精确到小时' : '精确到秒');
}

function copyPreferences(value: ReadingPreferences): ReadingPreferences {
  return {
    queueLimit: value.queueLimit,
    transitionText: value.transitionText,
    fieldOrder: value.fieldOrder.slice(),
    enabledFields: value.enabledFields.slice(),
    publishedTimeMode: value.publishedTimeMode,
    relativeTimePrecision: value.relativeTimePrecision,
    commentCount: value.commentCount,
    commentOrder: value.commentOrder,
    readCommentAuthor: value.readCommentAuthor
  };
}

@Component
export struct ReadingSettingsPage {
  /** 嵌入设置双栏右栏时为 true：顶部让位交给宿主标题栏。 */
  @Prop embedded: boolean = false;
  @State private loaded: boolean = false;
  @State private statusMessage: string = '';
  @StorageProp('readingPlayerTick') private playbackTick: number = 0;
  @State private preferences: ReadingPreferences = defaultReadingPreferences();
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  @StorageProp('feedCardStyle') private feedCardStyle: string = FeedCardStyle.DIVIDER;
  private store: AppPreferencesStore | undefined = undefined;
  /** 搜索定位：本页滚动容器执行器与请求 tick 监听。 */
  private scroller: Scroller = new Scroller();
  private locator: SettingsSearchLocationRunner | undefined = undefined;
  @StorageProp('settingsSearchLocationTick') @Watch('onSearchLocationRequest')
  private searchLocationTick: number = 0;

  aboutToAppear(): void {
    const context = getAbilityContext();
    if (context === undefined) {
      this.statusMessage = '设置服务暂不可用';
      return;
    }
    this.store = new AppPreferencesStore(context);
    void this.restore();
    this.consumeSearchLocation();
  }

  aboutToDisappear(): void {
    this.locator?.cancel(false);
    this.locator = undefined;
  }

  private onSearchLocationRequest(): void {
    this.consumeSearchLocation();
  }

  /** 消费定位请求：等待 loaded 布局就绪后再滚动定位。 */
  private consumeSearchLocation(): void {
    const request = readLocationRequest();
    if (request === undefined || request.paneId !== SettingsPaneId.READING || !this.embedded) {
      return;
    }
    this.locator?.cancel(false);
    this.locator = new SettingsSearchLocationRunner({
      getUIContext: (): UIContext => this.getUIContext(),
      isEmbedded: (): boolean => this.embedded,
      isReady: (): boolean => this.loaded,
      getScroller: (): Scroller => this.scroller,
      scrollId: 'reading_settings_scroll',
      contentId: 'reading_settings_content',
      desiredTop: (): number => floatingTitleBarOffset() + 12,
      onFailed: (): void => this.getUIContext().getPromptAction().showToast({
        message: '暂时无法定位，请稍后重试', duration: 2000
      }),
      onFallback: (): void => this.getUIContext().getPromptAction().showToast({
        message: '该项当前被隐藏，已定位到前置开关', duration: 2000
      })
    });
    this.locator.consume(request);
  }

  build() {
    Scroll(this.scroller) {
      Column({ space: $r('app.float.spacing_large') }) {
        Text(HarmonyOSCapabilities.supportsTextReader() ?
          '使用 HarmonyOS 系统朗读控件离线朗读回答、文章和想法，读完一条自动续读来源列表中的下一条。语速、音色在朗读面板中调整。' :
          '当前设备不支持系统朗读，无法开始播放。仍可在此设置朗读内容和顺序。')
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor($r('app.color.secondary_text'))
          .width('100%')

        if (this.loaded) {
          this.sectionTitle('朗读内容')
          SettingsHighlightGroup({ groupId: 'reading_group_template' }) {
            Column() {
              ForEach(this.preferences.fieldOrder, (field: ReadingTemplateField, index: number): void => {
                if (index > 0) {
                  Divider().color($r('app.color.divider_color'))
                }
                this.fieldRow(field, index)
              }, (field: ReadingTemplateField, index: number): string => `${field}-${index}`)
            }
            .id('reading_anchor_template')
            .width('100%')
            .borderRadius(settingsGroupRadius(this.feedCardStyle))
            .backgroundColor(settingsGroupBackground(this.feedCardStyle))
          }

          if (this.isFieldEnabled(ReadingTemplateField.PUBLISHED_AT) || this.isFieldEnabled(ReadingTemplateField.COMMENTS)) {
            Column() {
              if (this.isFieldEnabled(ReadingTemplateField.PUBLISHED_AT)) {
                this.timeModeSetting()
                if (this.preferences.publishedTimeMode === ReadingPublishedTimeMode.RELATIVE) {
                  Divider().color($r('app.color.divider_color'))
                  this.precisionSetting()
                }
              }
              if (this.isFieldEnabled(ReadingTemplateField.COMMENTS)) {
                if (this.isFieldEnabled(ReadingTemplateField.PUBLISHED_AT)) {
                  Divider().color($r('app.color.divider_color'))
                }
                this.commentCountSetting()
                Divider().color($r('app.color.divider_color'))
                this.commentOrderSetting()
                Divider().color($r('app.color.divider_color'))
                this.commentAuthorSetting()
              }
            }
            .id('reading_anchor_comments')
            .width('100%')
            .borderRadius(settingsGroupRadius(this.feedCardStyle))
            .backgroundColor(settingsGroupBackground(this.feedCardStyle))
          }

          Column({ space: $r('app.float.spacing_xsmall') }) {
            Text('预览')
              .fontSize($r('app.float.secondary_font_size'))
              .fontColor($r('app.color.secondary_text'))
              .width('100%')
            Text(buildReadingTemplatePreview(this.preferences))
              .id('reading_template_preview')
              .fontSize($r('app.float.secondary_font_size'))
              .fontColor($r('app.color.primary_text'))
              .width('100%')
          }
          .width('100%')
          .padding($r('app.float.card_padding'))
          .borderRadius(settingsGroupRadius(this.feedCardStyle))
          .backgroundColor(settingsGroupBackground(this.feedCardStyle))

          this.sectionTitle('连续朗读')
          SettingsHighlightGroup({ groupId: 'reading_group_queue' }) {
            Column() {
              this.queueLimitSetting()
              Divider().color($r('app.color.divider_color'))
              this.transitionSetting()
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.feedCardStyle))
            .backgroundColor(settingsGroupBackground(this.feedCardStyle))
          }

          this.sectionTitle('播放')
          Column() {
            AppNavigationRow({
              title: this.playbackTitle(),
              description: this.playbackDescription(),
              testId: 'reading_stop',
              grouped: true,
              onRowClick: (): void => {
                stopReading();
              }
            })
          }
          .width('100%')
          .borderRadius(settingsGroupRadius(this.feedCardStyle))
          .backgroundColor(settingsGroupBackground(this.feedCardStyle))
        } else {
          LoadingProgress().width(40).height(40).color(this.resolvedThemeColor)
        }

        if (this.statusMessage.length > 0) {
          Text(this.statusMessage)
            .id('reading_settings_status')
            .fontSize($r('app.float.secondary_font_size'))
            .fontColor($r('app.color.secondary_text'))
            .width('100%')
        }
      }
      .width('100%')
      .id('reading_settings_content')
      .padding({ left: $r('app.float.page_padding'), right: $r('app.float.page_padding'),
        top: this.embedded ? 12 : FLOATING_TITLE_BAR_OFFSET, bottom: 40 })
    }
    .align(Alignment.TopStart)
    .contentStartOffset(this.embedded ? floatingTitleBarOffset() : 0)
    .id('reading_settings_scroll')
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .backgroundColor($r('app.color.page_background'))
    .onScrollStart((): void => {
      this.locator?.onScrollStarted();
    })
    .onScrollStop((): void => {
      this.locator?.onScrollStopped();
    })
  }

  @Builder
  private sectionTitle(title: string) {
    Text(title).fontSize($r('app.float.secondary_font_size'))
      .fontColor($r('app.color.secondary_text')).width('100%')
  }

  private async restore(): Promise<void> {
    try {
      this.preferences = await this.store?.loadReadingPreferences() ?? defaultReadingPreferences();
      this.loaded = true;
    } catch (_error) {
      this.loaded = true;
      this.statusMessage = '读取朗读设置失败，已使用默认值';
    }
  }

  private playbackTitle(): string {
    const _tick = this.playbackTick;
    return hasReadingSession() ? '停止当前朗读' : '当前没有朗读任务';
  }

  private playbackDescription(): string {
    // 读取 tick，确保 AppStorage 广播变化能触发该计算重新执行。
    const _tick = this.playbackTick;
    return currentReadingPosition() ?? '从回答、文章或想法的更多菜单开始连续朗读';
  }

  @Builder
  private queueLimitSetting() {
    Row({ space: $r('app.float.spacing_medium') }) {
      Column({ space: $r('app.float.spacing_xsmall') }) {
        Text('连续朗读条数')
          .fontSize($r('app.float.body_font_size'))
          .fontColor($r('app.color.primary_text'))
          .width('100%')
        Text('从当前内容起最多朗读的条数，自动跳过已读回答')
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor($r('app.color.secondary_text'))
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Select(this.queueLimitOptions())
        .id('reading_queue_limit_select')
        .selected(this.queueLimitIndex())
        .value(`${this.preferences.queueLimit} 条`)
        .fontColor($r('app.color.primary_text'))
        .onSelect((index: number): void => {
          const value = QUEUE_LIMIT_CHOICES[index];
          if (value !== undefined) {
            this.edit((draft: ReadingPreferences): void => {
              draft.queueLimit = value;
            });
          }
        })
    }
    .id('reading_anchor_queue_limit')
    .width('100%')
    .padding($r('app.float.card_padding'))
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private transitionSetting() {
    Column({ space: $r('app.float.spacing_small') }) {
      Text('切换过渡语')
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.primary_text'))
        .width('100%')
      Text('读完一条后、下一条之前朗读；可用 {index} {total} {contentType} {title} {author}，留空则不朗读')
        .fontSize($r('app.float.secondary_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .width('100%')
      TextArea({ text: this.preferences.transitionText, placeholder: DEFAULT_READING_TRANSITION_TEXT })
        .id('reading_transition_input')
        .maxLength(200)
        .fontSize($r('app.float.secondary_font_size'))
        .caretColor(this.resolvedThemeColor)
        .width('100%')
        .onChange((value: string): void => {
          this.edit((draft: ReadingPreferences): void => {
            draft.transitionText = value;
          });
        })
      if (this.preferences.transitionText !== DEFAULT_READING_TRANSITION_TEXT) {
        Text('恢复默认')
          .id('reading_transition_reset')
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor(this.resolvedThemeColor)
          .padding({ top: $r('app.float.spacing_xsmall'), bottom: $r('app.float.spacing_xsmall') })
          .onClick((): void => {
            this.edit((draft: ReadingPreferences): void => {
              draft.transitionText = DEFAULT_READING_TRANSITION_TEXT;
            });
          })
      }
    }
    .id('reading_anchor_transition')
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding($r('app.float.card_padding'))
  }

  private queueLimitOptions(): Array<SelectOption> {
    return QUEUE_LIMIT_CHOICES.map((value: number): SelectOption => {
      return { value: `${value} 条` };
    });
  }

  private queueLimitIndex(): number {
    const index = QUEUE_LIMIT_CHOICES.indexOf(this.preferences.queueLimit);
    return index >= 0 ? index : -1;
  }

  private isFieldEnabled(field: ReadingTemplateField): boolean {
    return this.preferences.enabledFields.includes(field);
  }

  /** 字段行：开关 + 名称说明 + 上移/下移。index 随 ForEach 键（字段-位置）变化而重建，不会过期。 */
  @Builder
  private fieldRow(field: ReadingTemplateField, index: number) {
    Row({ space: $r('app.float.spacing_small') }) {
      Toggle({ type: ToggleType.Switch, isOn: this.isFieldEnabled(field) })
        .id(`reading_field_toggle_${field}`)
        .selectedColor(this.resolvedThemeColor)
        .onChange((value: boolean): void => this.setFieldEnabled(field, value))
      Column({ space: $r('app.float.spacing_xsmall') }) {
        Text(readingFieldLabel(field))
          .fontSize($r('app.float.body_font_size'))
          .fontColor($r('app.color.primary_text'))
          .width('100%')
        Text(readingFieldHint(field))
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor($r('app.color.secondary_text'))
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      this.moveButton($r('sys.symbol.chevron_up'), `上移${readingFieldLabel(field)}`,
        `reading_field_up_${field}`, index > 0, (): void => this.moveField(index, -1))
      this.moveButton($r('sys.symbol.chevron_down'), `下移${readingFieldLabel(field)}`,
        `reading_field_down_${field}`, index < this.preferences.fieldOrder.length - 1,
        (): void => this.moveField(index, 1))
    }
    .width('100%')
    .padding($r('app.float.card_padding'))
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private moveButton(icon: Resource, label: string, testId: string, enabled: boolean, action: () => void) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(icon)
        .fontSize(18)
        .fontColor([$r('app.color.secondary_text')])
    }
    .id(testId)
    .width(36)
    .height(36)
    .backgroundColor(Color.Transparent)
    .enabled(enabled)
    .opacity(enabled ? 1 : 0.3)
    .accessibilityText(label)
    .onClick(action)
  }

  @Builder
  private optionRow(title: string, description: string, value: string, options: Array<SelectOption>, selected: number,
    testId: string, onSelect: (index: number) => void) {
    Row({ space: $r('app.float.spacing_medium') }) {
      Column({ space: $r('app.float.spacing_xsmall') }) {
        Text(title)
          .fontSize($r('app.float.body_font_size'))
          .fontColor($r('app.color.primary_text'))
          .width('100%')
        Text(description)
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor($r('app.color.secondary_text'))
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Select(options)
        .id(testId)
        .selected(selected)
        .value(value)
        .fontColor($r('app.color.primary_text'))
        .onSelect((index: number): void => onSelect(index))
    }
    .width('100%')
    .padding($r('app.float.card_padding'))
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private timeModeSetting() {
    this.optionRow('发布时间读法', '绝对时间读发布时刻，相对时间读距最后编辑多久',
      this.preferences.publishedTimeMode === ReadingPublishedTimeMode.RELATIVE ? '相对时间' : '绝对时间',
      [{ value: '绝对时间' }, { value: '相对时间' }],
      this.preferences.publishedTimeMode === ReadingPublishedTimeMode.RELATIVE ? 1 : 0, 'reading_time_mode_select',
      (index: number): void => this.edit((draft: ReadingPreferences): void => {
        draft.publishedTimeMode = index === 1 ? ReadingPublishedTimeMode.RELATIVE : ReadingPublishedTimeMode.ABSOLUTE;
      }))
  }

  @Builder
  private precisionSetting() {
    this.optionRow('相对时间精度', '例如“3天5小时前”或“3天前”', precisionText(this.preferences.relativeTimePrecision),
      PRECISION_CHOICES.map((precision: ReadingRelativeTimePrecision): SelectOption => {
        return { value: precisionText(precision) };
      }), PRECISION_CHOICES.indexOf(this.preferences.relativeTimePrecision), 'reading_time_precision_select',
      (index: number): void => this.edit((draft: ReadingPreferences): void => {
        draft.relativeTimePrecision = PRECISION_CHOICES[index] ?? ReadingRelativeTimePrecision.SECOND;
      }))
  }

  @Builder
  private commentCountSetting() {
    this.optionRow('朗读评论条数', '正文之后朗读的评论数量；只在启用评论区时请求评论',
      `${this.preferences.commentCount} 条`,
      COMMENT_COUNT_CHOICES.map((value: number): SelectOption => {
        return { value: `${value} 条` };
      }), COMMENT_COUNT_CHOICES.indexOf(this.preferences.commentCount), 'reading_comment_count_select',
      (index: number): void => this.edit((draft: ReadingPreferences): void => {
        draft.commentCount = COMMENT_COUNT_CHOICES[index] ?? draft.commentCount;
      }))
  }

  @Builder
  private commentOrderSetting() {
    this.optionRow('评论排序', '按热度或按时间取前几条',
      this.preferences.commentOrder === CommentSortOrder.TIME ? '按时间' : '按热度',
      [{ value: '按热度' }, { value: '按时间' }], this.preferences.commentOrder === CommentSortOrder.TIME ? 1 : 0,
      'reading_comment_order_select',
      (index: number): void => this.edit((draft: ReadingPreferences): void => {
        draft.commentOrder = index === 1 ? CommentSortOrder.TIME : CommentSortOrder.SCORE;
      }))
  }

  @Builder
  private commentAuthorSetting() {
    Row({ space: $r('app.float.spacing_medium') }) {
      Column({ space: $r('app.float.spacing_xsmall') }) {
        Text('朗读评论作者')
          .fontSize($r('app.float.body_font_size'))
          .fontColor($r('app.color.primary_text'))
          .width('100%')
        Text('每条评论前读出评论者名称')
          .fontSize($r('app.float.secondary_font_size'))
          .fontColor($r('app.color.secondary_text'))
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.preferences.readCommentAuthor })
        .id('reading_comment_author_toggle')
        .selectedColor(this.resolvedThemeColor)
        .onChange((value: boolean): void => this.edit((draft: ReadingPreferences): void => {
          draft.readCommentAuthor = value;
        }))
    }
    .width('100%')
    .padding($r('app.float.card_padding'))
    .alignItems(VerticalAlign.Center)
  }

  private setFieldEnabled(field: ReadingTemplateField, enabled: boolean): void {
    this.edit((draft: ReadingPreferences): void => {
      const others = draft.enabledFields.filter((value: ReadingTemplateField): boolean => value !== field);
      draft.enabledFields = enabled ? others.concat([field]) : others;
    });
  }

  private moveField(index: number, offset: number): void {
    const target = index + offset;
    if (target < 0 || target >= this.preferences.fieldOrder.length) {
      return;
    }
    this.edit((draft: ReadingPreferences): void => {
      const moved = draft.fieldOrder[index];
      draft.fieldOrder[index] = draft.fieldOrder[target];
      draft.fieldOrder[target] = moved;
    });
  }

  /** 基于当前偏好改一份副本，规范化后立即生效并保存。 */
  private edit(change: (draft: ReadingPreferences) => void): void {
    const draft = copyPreferences(this.preferences);
    change(draft);
    const normalized = normalizeReadingPreferences(draft);
    this.preferences = normalized;
    this.store?.saveReadingPreferences(normalized).then((): void => {
      this.statusMessage = '';
    }).catch((): void => {
      this.statusMessage = '保存朗读设置失败，请重试';
    });
  }
}
