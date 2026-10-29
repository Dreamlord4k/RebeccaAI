import { describe, expect, it } from 'vitest';
import { clampPosition, defaultPosition } from '../src/main/windows/position';

describe('mascot position', () => {
  const primary = { id: 1, workArea: { x: 0, y: 25, width: 1440, height: 875 } };
  const size = { width: 160, height: 200 };

  it('starts near the lower right of the primary work area', () => {
    expect(defaultPosition(primary, size)).toEqual({ displayId: 1, x: 1264, y: 684 });
  });

  it('keeps negative coordinates on a secondary display', () => {
    const secondary = { id: 2, workArea: { x: -1280, y: 0, width: 1280, height: 800 } };
    expect(clampPosition({ displayId: 2, x: -200, y: 400 }, [primary, secondary], 1, size))
      .toEqual({ displayId: 2, x: -200, y: 400 });
  });

  it('clamps to the origin of a work area smaller than the mascot', () => {
    const tiny = { id: 3, workArea: { x: 50, y: -40, width: 100, height: 120 } };
    expect(clampPosition({ displayId: 3, x: 999, y: 999 }, [tiny], 3, size))
      .toEqual({ displayId: 3, x: 50, y: -40 });
  });

  it('chooses the nearest surviving display when the saved display disappears', () => {
    const secondary = { id: 2, workArea: { x: 1440, y: 0, width: 1200, height: 900 } };
    expect(clampPosition({ displayId: 9, x: 2000, y: 600 }, [primary, secondary], 1, size))
      .toEqual({ displayId: 2, x: 2000, y: 600 });
  });

  it('uses DIP coordinates without a scale factor conversion', () => {
    const retina = { ...primary, scaleFactor: 2 };
    expect(clampPosition({ displayId: 1, x: 1200, y: 600 }, [retina], 1, size))
      .toEqual({ displayId: 1, x: 1200, y: 600 });
  });
});
