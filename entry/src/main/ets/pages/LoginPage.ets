import { ApplicationStateChangeCallback, common, Want } from '@kit.AbilityKit';
import { KeyboardAvoidMode } from '@kit.ArkUI';
import { applyLoginKeyboardResize, restoreKeyboardAvoidMode } from './LoginKeyboardAvoidance';
import {
  onThemeColor,
  DEFAULT_THEME_COLOR,
  getAppSessionOwner,
  SessionCookie,
  ZhihuQrLoginClient
} from 'data';
import { completesUserAuthentication, LoginController, LoginPhase, LoginViewState } from './LoginController';
import { PhoneLoginPage } from './PhoneLoginPage';
import { RiskControlWebPage } from './RiskControlWebPage';
import { WebLoginPage } from './WebLoginPage';
import { FLOATING_TITLE_BAR_OFFSET } from './AppPageChrome';
import { getAbilityContext } from '../entryability/AbilityContextHolder';

/** 登录模式（对齐上游 LOGIN_MODE_PHONE=2 / LOGIN_MODE_QR=1 / LOGIN_MODE_WEB=0）。 */
const LOGIN_MODE_PHONE = 0;
const LOGIN_MODE_QR = 1;
const LOGIN_MODE_WEB = 2;

/** 登录前免责声明页（对齐上游 LoginScreen.loginNotices；次级按钮为空串时隐藏）。 */
interface LoginNotice {
  title: string;
  message: string;
  secondaryText: string;
  secondaryUrl: string;
}

const LOGIN_NOTICES: Array<LoginNotice> = [
  {
    title: '关于这款应用',
    message: '我清楚，本应用由开源社区开发和维护，不由知乎官方开发并运营，也不受到知乎官方的承认或支持，' +
      '使用本应用的一切后果由我本人承担。我可以在 https://www.zhihu.com/app/ 下载官方应用。',
    secondaryText: '下载官方 App',
    secondaryUrl: 'https://www.zhihu.com/app/'
  },
  {
    title: '使用协议',
    message: '在使用本应用的过程中，我承诺遵守知乎使用协议 https://www.zhihu.com/term/zhihu-terms 。' +
      '我保证在使用过程中不侵犯知乎及其他作者的著作权，使用本应用产生的一切输出仅用于个人浏览和备份，' +
      '不会进行传播等其他影响作者著作权的行为。',
    secondaryText: '查看协议',
    secondaryUrl: 'https://www.zhihu.com/term/zhihu-terms'
  },
  {
    title: '数据与隐私',
    // 上游第三页指向遥测设置；鸿蒙侧暂无遥测收集，文案据实调整。
    message: '我知晓，本应用目前不收集用于统计使用人数的遥测数据；如后续引入相关功能，我可以在设置中随时关闭。',
    secondaryText: '',
    secondaryUrl: ''
  }
];

class LoginApplicationStateCallback extends ApplicationStateChangeCallback {
  private readonly controller: LoginController;

  constructor(controller: LoginController) {
    super();
    this.controller = controller;
  }

  onApplicationForeground(): void {
    this.controller.setForeground(true);
  }

  onApplicationBackground(): void {
    this.controller.setForeground(false);
  }
}

@Component
export struct LoginPage {
  onBack: () => void = (): void => {
  };
  onAuthenticated: () => void = (): void => {
  };
  onScanDesktopLogin: () => void = (): void => {
  };
  @State private viewState: LoginViewState = {
    phase: LoginPhase.GUEST,
    message: '当前为游客模式',
    manualLoginEnabled: true,
    qrStartEnabled: true,
    qrCancelable: false,
    logoutEnabled: false,
    retainedSessionRetryEnabled: false
  };
  @State private selectedMode: number = LOGIN_MODE_PHONE;
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  @State private noticeStep: number = 0;
  private noticeScroller: Scroller = new Scroller();
  @State private riskCookies: Array<SessionCookie> = [];
  private controller?: LoginController;
  private abilityContext?: common.UIAbilityContext;
  private applicationContext?: common.ApplicationContext;
  private applicationStateCallback?: LoginApplicationStateCallback;
  /** 进入登录页前的键盘避让模式；离开时还原，避免带到其他页面。 */
  private previousKeyboardAvoidMode?: KeyboardAvoidMode;

  aboutToAppear(): void {
    this.previousKeyboardAvoidMode = applyLoginKeyboardResize(this.getUIContext());
    const context = this.getUIContext().getHostContext();
    if (context === undefined) {
      this.viewState = {
        phase: LoginPhase.ERROR,
        message: '无法获取应用上下文，请重新打开页面',
        manualLoginEnabled: false,
        qrStartEnabled: false,
        qrCancelable: false,
        logoutEnabled: false,
        retainedSessionRetryEnabled: false
      };
      return;
    }
    this.abilityContext = getAbilityContext();
    this.controller = new LoginController(
      getAppSessionOwner(context).getRepository(),
      new ZhihuQrLoginClient(),
      (state: LoginViewState): void => {
        const previousPhase = this.viewState.phase;
        this.viewState = state;
        if (completesUserAuthentication(previousPhase, state.phase)) {
          this.onAuthenticated();
        }
        // 退出登录完成：广播会话变更，账号概览等界面据此刷新（见 AppShell sessionStateTick）
        if (previousPhase === LoginPhase.LOGGING_OUT && state.phase === LoginPhase.GUEST) {
          const nextSessionTick = (AppStorage.get<number>('sessionStateTick') ?? 0) + 1;
          AppStorage.setOrCreate('sessionStateTick', nextSessionTick);
        }
      }
    );
    this.controller.activate();
    const applicationContext = context.getApplicationContext();
    const callback = new LoginApplicationStateCallback(this.controller);
    try {
      applicationContext.on('applicationStateChange', callback);
      this.applicationContext = applicationContext;
      this.applicationStateCallback = callback;
    } catch (_error) {
      this.applicationContext = undefined;
      this.applicationStateCallback = undefined;
      this.controller.setForeground(false);
    }
  }

  aboutToDisappear(): void {
    restoreKeyboardAvoidMode(this.getUIContext(), this.previousKeyboardAvoidMode);
    this.previousKeyboardAvoidMode = undefined;
    const applicationContext = this.applicationContext;
    const callback = this.applicationStateCallback;
    this.applicationContext = undefined;
    this.applicationStateCallback = undefined;
    if (applicationContext !== undefined && callback !== undefined) {
      try {
        applicationContext.off('applicationStateChange', callback);
      } catch (_error) {
      }
    }
    this.controller?.deactivate();
    this.controller = undefined;
    this.abilityContext = undefined;
    this.riskCookies = [];
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: $r('app.float.spacing_large') }) {
        Scroll() {
          Row({ space: $r('app.float.spacing_large') }) {
            this.modeTab(LOGIN_MODE_PHONE, '手机号')
            this.modeTab(LOGIN_MODE_QR, '扫码')
            this.modeTab(LOGIN_MODE_WEB, '网页')
          }
        }
        .width('100%')
        .align(Alignment.Start)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        // 不再展示当前登录账户块；仅在验证/错误等非空闲态保留流程反馈文本
        if (this.showStatusLine()) {
          Text(this.viewState.message)
            .id('login_status')
            .fontSize($r('app.float.body_font_size'))
            .fontColor(this.viewState.phase === LoginPhase.ERROR ||
              this.viewState.phase === LoginPhase.SESSION_EXPIRED
              ? $r('app.color.error_text')
              : $r('app.color.secondary_text'))
            .width('100%')
        }

        if (this.viewState.retainedSessionRetryEnabled) {
          Button('重试验证已保留会话')
            .backgroundColor(this.resolvedThemeColor)
            .fontColor(onThemeColor(this.resolvedThemeColor))
            .id('login_retry_retained_session')
            .width('100%')
            .onClick(() => this.controller?.retryRetainedSession())
        }

        if (this.selectedMode === LOGIN_MODE_WEB) {
          WebLoginPage({
            onCookiesCaptured: (cookies: Array<SessionCookie>): void => {
              this.controller?.loginWithCookies(cookies);
            },
            onExternalUrl: (url: string): void => {
              this.openExternalLogin(url);
            }
          })
            .layoutWeight(1)
            .width('100%')
        } else {
          Scroll() {
            Column({ space: $r('app.float.spacing_large') }) {
              if (this.selectedMode === LOGIN_MODE_PHONE) {
                PhoneLoginPage({
                  onCookiesCaptured: (cookies: Array<SessionCookie>): void => {
                    this.controller?.loginWithCookies(cookies);
                  }
                })
              }

              if (this.selectedMode === LOGIN_MODE_QR) {
                Column({ space: $r('app.float.spacing_medium') }) {
                  Text('用另一台设备登录本机')
                    .fontSize($r('app.float.heading_font_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.primary_text'))
                  Text('请用另一台已登录知乎的设备扫描本机生成的二维码。')
                    .fontSize($r('app.float.secondary_font_size'))
                    .fontColor($r('app.color.secondary_text'))
                    .textAlign(TextAlign.Center)

                  if (this.viewState.qrLink !== undefined) {
                    QRCode(this.viewState.qrLink)
                      .id('login_qr_code')
                      .width(220)
                      .height(220)
                      .color(Color.Black)
                      .backgroundColor(Color.White)
                      .accessibilityText('知乎登录二维码')
                  }

                  if (this.viewState.qrCancelable) {
                    Button('取消二维码登录')
                      .backgroundColor($r('app.color.control_background'))
                      .fontColor($r('app.color.primary_text'))
                      .id('login_qr_cancel')
                      .width('100%')
                      .onClick(() => this.controller?.cancelQrLogin())
                  } else {
                    Button(this.viewState.phase === LoginPhase.QR_EXPIRED ? '刷新二维码' : '获取登录二维码')
                      .backgroundColor(this.resolvedThemeColor)
                      .fontColor(onThemeColor(this.resolvedThemeColor))
                      .id('login_qr_start')
                      .width('100%')
                      .constraintSize({ minHeight: 48 })
                      .enabled(this.viewState.qrStartEnabled)
                      .onClick(() => this.controller?.startQrLogin())
                  }

                  Button('扫描电脑端登录二维码')
                    .backgroundColor(Color.Transparent)
                    .fontColor(this.resolvedThemeColor)
                    .id('login_desktop_scan_open')
                    .width('100%')
                    .constraintSize({ minHeight: 44 })
                    .onClick(() => this.onScanDesktopLogin())
                }
                .alignItems(HorizontalAlign.Center)
                .width('100%')
              }

              if (this.viewState.logoutEnabled) {
                Button('退出登录')
                  .backgroundColor($r('app.color.control_background'))
                  .fontColor($r('app.color.primary_text'))
                  .id('login_logout')
                  .width('100%')
                  .onClick(() => this.controller?.logout())
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding({ bottom: $r('app.float.page_padding') })
          }
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .layoutWeight(1)
          .width('100%')
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .height('100%')
      .padding({ left: $r('app.float.spacing_large'), right: $r('app.float.spacing_large'),
        top: FLOATING_TITLE_BAR_OFFSET })
      .backgroundColor($r('app.color.page_background'))

      if (this.viewState.phase === LoginPhase.RISK_CONTROL) {
        Column() {
          RiskControlWebPage({
            url: this.viewState.riskControlUrl ?? '',
            onCookiesChanged: (cookies: Array<SessionCookie>): void => {
              this.riskCookies = cookies;
            },
            onDismiss: (): void => {
              this.controller?.cancelQrLogin();
            }
          })
            .layoutWeight(1)
            .width('100%')

          Row({ space: $r('app.float.spacing_medium') }) {
            Button('完成验证后继续扫码')
              .backgroundColor(this.resolvedThemeColor)
              .fontColor(onThemeColor(this.resolvedThemeColor))
              .id('risk_continue')
              .layoutWeight(1)
              .onClick((): void => {
                this.controller?.continueQrAfterRiskControl(this.riskCookies);
              })
            Button('取消')
              .backgroundColor($r('app.color.control_background'))
              .fontColor($r('app.color.primary_text'))
              .id('risk_abort')
              .onClick((): void => {
                this.controller?.cancelQrLogin();
              })
          }
          .width('100%')
          .padding($r('app.float.card_padding'))
          .backgroundColor($r('app.color.surface_background'))
        }
        .width('100%')
        .height('100%')
      }

      // 登录前免责声明：整页不透明叠层盖住登录 UI（对齐上游 LoginScreen noticeStep 流程），
      // 三页逐页确认后才进入登录方式选择；每次进入登录页重新展示（上游 rememberSaveable 同口径）。
      if (this.noticeStep < LOGIN_NOTICES.length) {
        this.loginNoticePage()
      }
    }
    .id('login_top_start_container')
    .width('100%')
    .height('100%')
    .alignContent(Alignment.TopStart)
    .backgroundColor($r('app.color.page_background'))
  }

  /** 正文从顶部开始，窄屏或大字号时独立滚动，底部操作始终可见。 */
  @Builder
  loginNoticePage() {
    Column() {
      Scroll(this.noticeScroller) {
        Column({ space: $r('app.float.spacing_medium') }) {
          Text(`登录须知　${this.noticeStep + 1} / ${LOGIN_NOTICES.length}`)
            .id('login_notice_progress')
            .fontSize($r('app.float.secondary_font_size'))
            .fontColor($r('app.color.secondary_text'))
          Text(LOGIN_NOTICES[this.noticeStep].title)
            .id('login_notice_title')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.primary_text'))
          Text(LOGIN_NOTICES[this.noticeStep].message)
            .id('login_notice_message')
            .fontSize($r('app.float.body_font_size'))
            .lineHeight('26fp')
            .fontColor($r('app.color.primary_text'))
            .textAlign(TextAlign.Start)
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding({ top: $r('app.float.spacing_medium'), bottom: $r('app.float.spacing_large') })
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')

      Column({ space: $r('app.float.spacing_medium') }) {
        if (LOGIN_NOTICES[this.noticeStep].secondaryUrl !== '') {
          Button(LOGIN_NOTICES[this.noticeStep].secondaryText)
            .id('login_notice_secondary')
            .width('100%')
            .constraintSize({ minHeight: 46 })
            .fontSize($r('app.float.body_font_size'))
            .fontColor(this.resolvedThemeColor)
            .backgroundColor(Color.Transparent)
            .border({ width: 1, color: this.resolvedThemeColor, radius: 24 })
            .onClick((): void => {
              this.openExternalLogin(LOGIN_NOTICES[this.noticeStep].secondaryUrl);
            })
        }

        Button('确认')
          .backgroundColor(this.resolvedThemeColor)
          .fontColor(onThemeColor(this.resolvedThemeColor))
          .id('login_notice_confirm')
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .fontSize($r('app.float.body_font_size'))
          .onClick((): void => {
            this.noticeScroller.scrollEdge(Edge.Top);
            this.noticeStep += 1;
          })
      }
      .width('100%')
      .padding({ top: $r('app.float.spacing_medium'), bottom: $r('app.float.spacing_large') })
    }
    .id(`login_notice_step_${this.noticeStep + 1}`)
    .width('100%')
    .height('100%')
    .padding({ top: FLOATING_TITLE_BAR_OFFSET, left: $r('app.float.spacing_large'),
      right: $r('app.float.spacing_large') })
    .backgroundColor($r('app.color.page_background'))
  }

  @Builder
  modeTab(index: number, label: string) {
    Text(label)
      .fontSize($r('app.float.body_font_size'))
      .fontColor(this.selectedMode === index ? this.resolvedThemeColor : $r('app.color.secondary_text'))
      .fontWeight(this.selectedMode === index ? FontWeight.Medium : FontWeight.Regular)
      .textAlign(TextAlign.Center)
      .constraintSize({ minWidth: 44, minHeight: 44 })
      .border({ width: { bottom: 3 }, color: this.selectedMode === index ? this.resolvedThemeColor : Color.Transparent })
      .id(index === LOGIN_MODE_PHONE ? 'login_mode_phone' :
        index === LOGIN_MODE_QR ? 'login_mode_qr' : 'login_mode_web')
      .onClick((): void => {
        this.selectedMode = index;
      })
  }

  /** 游客/已登录为空闲态不显示状态文本，其余（验证中/错误/二维码流程等）保留反馈。 */
  private showStatusLine(): boolean {
    return this.viewState.phase !== LoginPhase.GUEST && this.viewState.phase !== LoginPhase.AUTHENTICATED;
  }

  private openExternalLogin(url: string): void {
    const context = this.abilityContext;
    if (context === undefined) {
      return;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      uri: url
    };
    context.startAbility(want).catch((_error: Error): void => {
    });
  }
}
