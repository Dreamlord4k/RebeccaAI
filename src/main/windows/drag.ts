export interface Point {
  x: number;
  y: number;
}

export interface DragPort {
  cursor(): Point;
  position(): Point;
  move(x: number, y: number): void;
  finish(): void;
}

interface ActiveDrag {
  cursor: Point;
  position: Point;
  last: Point;
  dragged: boolean;
}

export class DragController {
  private active: ActiveDrag | null = null;
  private timer: ReturnType<typeof setInterval> | null = null;

  constructor(private readonly port: DragPort) {}

  isActive(): boolean {
    return this.active !== null;
  }

  start(): void {
    if (this.active) return;
    const position = this.port.position();
    this.active = {
      cursor: this.port.cursor(),
      position,
      last: position,
      dragged: false,
    };
    this.timer = setInterval(() => this.tick(), 16);
  }

  private tick(): void {
    const active = this.active;
    if (!active) return;
    const cursor = this.port.cursor();
    const dx = cursor.x - active.cursor.x;
    const dy = cursor.y - active.cursor.y;
    if (!active.dragged && Math.hypot(dx, dy) < 6) return;
    active.dragged = true;
    const next = {
      x: Math.round(active.position.x + dx),
      y: Math.round(active.position.y + dy),
    };
    if (next.x === active.last.x && next.y === active.last.y) return;
    this.port.move(next.x, next.y);
    active.last = next;
  }

  end(): 'click' | 'drag' | 'cancelled' {
    if (!this.active) return 'cancelled';
    this.tick();
    const dragged = this.active.dragged;
    this.stop();
    if (dragged) this.port.finish();
    return dragged ? 'drag' : 'click';
  }

  cancel(): void {
    if (!this.active) return;
    const dragged = this.active.dragged;
    this.stop();
    if (dragged) this.port.finish();
  }

  private stop(): void {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    this.active = null;
  }
}
