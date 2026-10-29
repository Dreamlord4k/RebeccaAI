export type WindowRole = 'control' | 'mascot';

export interface Position {
  displayId: number;
  x: number;
  y: number;
}

export type ErrorCode =
  | 'INVALID_INPUT'
  | 'NOT_FOUND'
  | 'ACCESS_DENIED'
  | 'CANCELLED'
  | 'TIMEOUT'
  | 'UNAVAILABLE'
  | 'LIMIT'
  | 'CONFLICT'
  | 'INTERNAL';

export type Result<T> =
  | { ok: true; data: T }
  | { ok: false; error: { code: ErrorCode; message: string; detail?: string } };

export interface AssistantApi {
  getVersion(): Promise<string>;
  openControl(): Promise<void>;
  drag(action: 'start' | 'end' | 'cancel'): Promise<'click' | 'drag' | 'cancelled' | void>;
}
