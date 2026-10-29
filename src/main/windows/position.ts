import type { Position } from '../../shared/contracts';

export interface DisplayArea {
  id: number;
  workArea: { x: number; y: number; width: number; height: number };
}

export interface WindowSize {
  width: number;
  height: number;
}

export function defaultPosition(primary: DisplayArea, size: WindowSize): Position {
  const area = primary.workArea;
  return {
    displayId: primary.id,
    x: area.x + Math.max(0, area.width - size.width - 16),
    y: area.y + Math.max(0, area.height - size.height - 16),
  };
}

export function clampPosition(
  saved: Position | null,
  displays: DisplayArea[],
  primaryId: number,
  size: WindowSize,
): Position {
  if (!displays.length) throw new Error('No displays available');
  const primary = displays.find((display) => display.id === primaryId) ?? displays[0];
  if (!saved) return defaultPosition(primary, size);
  const centerX = saved.x + size.width / 2;
  const centerY = saved.y + size.height / 2;
  const distance = (display: DisplayArea): number => {
    const area = display.workArea;
    const dx = area.x + area.width / 2 - centerX;
    const dy = area.y + area.height / 2 - centerY;
    return dx * dx + dy * dy;
  };
  const target = displays.find((display) => display.id === saved.displayId)
    ?? [...displays].sort((a, b) => distance(a) - distance(b))[0]
    ?? primary;
  const area = target.workArea;
  return {
    displayId: target.id,
    x: Math.min(Math.max(saved.x, area.x), area.x + Math.max(0, area.width - size.width)),
    y: Math.min(Math.max(saved.y, area.y), area.y + Math.max(0, area.height - size.height)),
  };
}
