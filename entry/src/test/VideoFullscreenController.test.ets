import { describe, expect, it } from '@ohos/hypium';
import { window } from '@kit.ArkUI';
import { VideoFullscreenController, VideoFullscreenTarget } from '../main/ets/pages/VideoFullscreenController';

// Hypium 的宿主环境没有窗口服务。
const TEST_LANDSCAPE: window.Orientation = 2;
const TEST_AUTO_ROTATION_RESTRICTED: window.Orientation = 8;
const TEST_LOCKED: window.Orientation = 11;

class FakeVideoFullscreenTarget implements VideoFullscreenTarget {
  readonly changes: string[] = [];
  orientation: window.Orientation = TEST_AUTO_ROTATION_RESTRICTED;
  delayLandscape: boolean = false;
  private finishLandscape: (() => void) | undefined = undefined;

  getPreferredOrientation(): window.Orientation {
    return this.orientation;
  }

  setPreferredOrientation(orientation: window.Orientation): Promise<void> {
    this.changes.push(`orientation:${orientation}`);
    if (this.delayLandscape && orientation === TEST_LANDSCAPE) {
      return new Promise<void>((resolve: () => void): void => {
        this.finishLandscape = (): void => {
          this.orientation = orientation;
          resolve();
        };
      });
    }
    this.orientation = orientation;
    return Promise.resolve();
  }

  setSystemBarsVisible(visible: boolean): Promise<void> {
    this.changes.push(`bars:${visible}`);
    return Promise.resolve();
  }

  completeLandscape(): void {
    this.finishLandscape?.();
  }
}

export default function videoFullscreenControllerTest(): void {
  describe('videoFullscreenControllerTest', () => {
    it('restoresTheOrientationActiveBeforeEachFullscreenSession', 0, async (): Promise<void> => {
      const controller = new VideoFullscreenController();
      const target = new FakeVideoFullscreenTarget();
      await controller.exit();
      expect(target.changes.length).assertEqual(0);
      await controller.enter(target, TEST_LANDSCAPE);
      await controller.exit();
      expect(target.changes.join(',')).assertEqual('orientation:2,bars:false,orientation:8,bars:true');

      target.orientation = TEST_LOCKED;
      await controller.enter(target, TEST_LANDSCAPE);
      await controller.exit();
      expect(target.orientation).assertEqual(TEST_LOCKED);
    });

    it('restoresOrientationAndBarsWhenThePageClosesDuringFullscreenEntry', 0, async (): Promise<void> => {
      const controller = new VideoFullscreenController();
      const target = new FakeVideoFullscreenTarget();
      target.delayLandscape = true;
      const entering = controller.enter(target, TEST_LANDSCAPE);
      const exiting = controller.exit();
      await Promise.resolve();
      expect(target.changes.join(',')).assertEqual('orientation:2');
      target.completeLandscape();
      await entering;
      await exiting;
      expect(target.orientation).assertEqual(TEST_AUTO_ROTATION_RESTRICTED);
      expect(target.changes.join(',')).assertEqual('orientation:2,bars:false,orientation:8,bars:true');
    });
  });
}
