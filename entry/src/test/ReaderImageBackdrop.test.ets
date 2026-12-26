import { describe, expect, it } from '@ohos/hypium';
import { readerImageBackdrop, readerImageInk, ReaderImageInk } from 'reader';

function sampleLine(gray: number): Uint8Array {
  const bytes = new Uint8Array(16 * 16 * 4);
  for (let x = 1; x < 15; x++) {
    const i = (8 * 16 + x) * 4;
    const alpha = x * 18;
    const channel = Math.round(gray * alpha / 255);
    bytes.set([channel, channel, channel, alpha], i);
  }
  return bytes;
}

export default function readerImageBackdropTest(): void {
  describe('readerImageBackdropTest', () => {
    it('recognizesTransparentBlackInkAndOnlyAddsLightBackingOnDark', 0, () => {
      const ink = readerImageInk(sampleLine(0), 16, 16, 1);
      expect(ink).assertEqual(ReaderImageInk.DARK);
      expect(readerImageBackdrop(ink, true)).assertEqual('#E5E5E5');
      expect(readerImageBackdrop(ink, false)).assertEqual('#00000000');
    });

    it('unpremultipliesAntialiasedWhiteInkAndOnlyAddsDarkBackingOnLight', 0, () => {
      const ink = readerImageInk(sampleLine(240), 16, 16, 1);
      expect(ink).assertEqual(ReaderImageInk.LIGHT);
      expect(readerImageBackdrop(ink, true)).assertEqual('#00000000');
      expect(readerImageBackdrop(ink, false)).assertEqual('#202020');
    });

    it('rejectsColorAndMultipleGraysEvenWithMostlyBlackInk', 0, () => {
      const bytes = sampleLine(0);
      const i = (8 * 16 + 10) * 4;
      bytes.set([160, 0, 0, 180], i);
      expect(readerImageInk(bytes, 16, 16, 1)).assertEqual(ReaderImageInk.NONE);
      bytes.set([160, 160, 160, 180], i);
      expect(readerImageInk(bytes, 16, 16, 1)).assertEqual(ReaderImageInk.NONE);
    });

    it('ignoresLetterboxingOfOpaqueLandscapeAndPortraitPreviews', 0, () => {
      const wide = new Uint8Array(16 * 16 * 4);
      const tall = new Uint8Array(16 * 16 * 4);
      for (let y = 4; y < 12; y++) {
        for (let x = 0; x < 16; x++) {
          wide[(y * 16 + x) * 4 + 3] = 255;
          tall[(x * 16 + y) * 4 + 3] = 255;
        }
      }
      expect(readerImageInk(wide, 16, 16, 2)).assertEqual(ReaderImageInk.NONE);
      expect(readerImageInk(tall, 16, 16, 0.5)).assertEqual(ReaderImageInk.NONE);
    });

    it('leavesOpaqueEmptyAndAmbiguousImagesAlone', 0, () => {
      const bytes = new Uint8Array(16 * 16 * 4);
      expect(readerImageInk(bytes, 16, 16, 1)).assertEqual(ReaderImageInk.NONE);
      bytes.fill(255);
      expect(readerImageInk(bytes, 16, 16, 1)).assertEqual(ReaderImageInk.NONE);
      bytes[100 * 4 + 3] = 0;
      expect(readerImageInk(bytes, 16, 16, 1)).assertEqual(ReaderImageInk.NONE);
      expect(readerImageInk(sampleLine(128), 16, 16, 1)).assertEqual(ReaderImageInk.NONE);
      expect(readerImageInk(sampleLine(0), 16, 16, 0)).assertEqual(ReaderImageInk.NONE);
      expect(readerImageBackdrop(ReaderImageInk.NONE, true)).assertEqual('#00000000');
      expect(readerImageBackdrop(ReaderImageInk.NONE, false)).assertEqual('#00000000');
    });
  });
}
