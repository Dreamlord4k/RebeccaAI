import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { DragController } from '../src/main/windows/drag';

beforeEach(() => vi.useFakeTimers());
afterEach(() => vi.useRealTimers());

function fixture() {
  let cursor = { x: 100, y: 100 };
  let position = { x: 500, y: 400 };
  let finishes = 0;
  let moves = 0;
  const drag = new DragController({
    cursor: () => cursor,
    position: () => position,
    move: (x, y) => { position = { x, y }; moves += 1; },
    finish: () => { finishes += 1; },
  });
  return {
    drag,
    cursor: (x: number, y: number) => { cursor = { x, y }; },
    position: () => position,
    finishes: () => finishes,
    moves: () => moves,
  };
}

describe('mascot drag', () => {
  it('treats 5 DIP as a click', () => {
    const state = fixture();
    state.drag.start();
    state.cursor(105, 100);
    vi.advanceTimersByTime(32);
    expect(state.drag.end()).toBe('click');
    expect(state.position()).toEqual({ x: 500, y: 400 });
  });

  it('starts moving at exactly 6 DIP and finishes at the cursor', () => {
    const state = fixture();
    state.drag.start();
    state.cursor(106, 100);
    vi.advanceTimersByTime(16);
    expect(state.position()).toEqual({ x: 506, y: 400 });
    expect(state.drag.end()).toBe('drag');
    expect(state.finishes()).toBe(1);
  });

  it('cancels without opening a menu and stops polling', () => {
    const state = fixture();
    state.drag.start();
    state.cursor(150, 100);
    vi.advanceTimersByTime(16);
    state.drag.cancel();
    const moves = state.moves();
    state.cursor(200, 100);
    vi.advanceTimersByTime(160);
    expect(state.drag.end()).toBe('cancelled');
    expect(state.moves()).toBe(moves);
    expect(state.finishes()).toBe(1);
  });

  it('does not skip the final cursor position on release', () => {
    const state = fixture();
    state.drag.start();
    state.cursor(140, 120);
    expect(state.drag.end()).toBe('drag');
    expect(state.position()).toEqual({ x: 540, y: 420 });
  });
});
