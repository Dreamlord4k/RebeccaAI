import { mkdir, readFile, rename, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { Position } from '../../shared/contracts';

export class WindowStateStore {
  private readonly file: string;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private pending: Position | null = null;
  private writes: Promise<void> = Promise.resolve();

  constructor(private readonly directory: string) {
    this.file = join(directory, 'window-state.json');
  }

  async load(): Promise<Position | null> {
    try {
      const value: unknown = JSON.parse(await readFile(this.file, 'utf8'));
      if (typeof value !== 'object' || value === null) return null;
      const position = value as Record<string, unknown>;
      if (![position.displayId, position.x, position.y].every(
        (item) => typeof item === 'number' && Number.isSafeInteger(item),
      )) return null;
      return position as unknown as Position;
    } catch {
      return null;
    }
  }

  schedule(position: Position): void {
    this.pending = position;
    if (this.timer) clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      this.timer = null;
      void this.flush().catch((error: unknown) => {
        console.error('Failed to save mascot position:', error);
      });
    }, 300);
  }

  async flush(): Promise<void> {
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
    const position = this.pending;
    this.pending = null;
    if (!position) return this.writes;
    this.writes = this.writes.catch(() => {}).then(async () => {
      await mkdir(this.directory, { recursive: true });
      const temporary = `${this.file}.${process.pid}.${Date.now()}.tmp`;
      await writeFile(temporary, JSON.stringify(position), {
        encoding: 'utf8',
        mode: 0o600,
      });
      await rename(temporary, this.file);
    });
    return this.writes;
  }
}
