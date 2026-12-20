import { window } from '@kit.ArkUI';

export interface VideoFullscreenTarget {
  getPreferredOrientation(): window.Orientation;
  setPreferredOrientation(orientation: window.Orientation): Promise<void>;
  setSystemBarsVisible(visible: boolean): Promise<void>;
}

export class HarmonyVideoFullscreenTarget implements VideoFullscreenTarget {
  private readonly mainWindow: window.Window;

  constructor(mainWindow: window.Window) {
    this.mainWindow = mainWindow;
  }

  getPreferredOrientation(): window.Orientation {
    return this.mainWindow.getPreferredOrientation();
  }

  setPreferredOrientation(orientation: window.Orientation): Promise<void> {
    return this.mainWindow.setPreferredOrientation(orientation);
  }

  setSystemBarsVisible(visible: boolean): Promise<void> {
    return this.mainWindow.setWindowSystemBarEnable(visible ? ['status', 'navigation'] : []);
  }
}

interface VideoFullscreenSnapshot {
  target: VideoFullscreenTarget;
  orientation: window.Orientation;
}

/** 对同一个主窗口串行切换方向和系统栏，避免退出时仍有进入全屏的写操作。 */
export class VideoFullscreenController {
  private previous: VideoFullscreenSnapshot | undefined = undefined;
  private transition: Promise<void> = Promise.resolve();

  enter(target: VideoFullscreenTarget, landscape: window.Orientation): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      if (this.previous !== undefined) {
        return;
      }
      this.previous = { target: target, orientation: target.getPreferredOrientation() };
      await target.setPreferredOrientation(landscape);
      await target.setSystemBarsVisible(false);
    });
  }

  exit(): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const previous = this.previous;
      if (previous === undefined) {
        return;
      }
      this.previous = undefined;
      try {
        await previous.target.setPreferredOrientation(previous.orientation);
      } finally {
        await previous.target.setSystemBarsVisible(true);
      }
    });
  }

  private enqueue(update: () => Promise<void>): Promise<void> {
    const updateResult = this.transition.then(update);
    this.transition = updateResult.catch((_error: Object): void => {});
    return updateResult;
  }
}
