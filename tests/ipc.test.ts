import { describe, expect, it } from 'vitest';
import { contentSecurityPolicy, expectedPageUrl, isTrustedSender } from '../src/main/security';
import { validNoArgumentCall } from '../src/main/ipc';

function trustedFixture() {
  const mainFrame = { url: 'http://127.0.0.1:5173/control/index.html' };
  const controlContents = { id: 2, mainFrame };
  const mascotFrame = { url: 'http://127.0.0.1:5173/mascot/index.html' };
  const mascotContents = { id: 3, mainFrame: mascotFrame };
  const windows = {
    control: { webContents: controlContents },
    mascot: { webContents: mascotContents },
  };
  return { mainFrame, controlContents, windows };
}

describe('IPC sender policy', () => {
  it('accepts the registered main frame at the exact page', () => {
    const { mainFrame, controlContents, windows } = trustedFixture();
    expect(isTrustedSender(
      { sender: controlContents, senderFrame: mainFrame } as never,
      'control', windows as never, 'http://127.0.0.1:5173',
    )).toBe(true);
  });

  it('rejects another webContents, a subframe and a changed URL', () => {
    const { mainFrame, controlContents, windows } = trustedFixture();
    expect(isTrustedSender(
      { sender: { id: 99 }, senderFrame: mainFrame } as never,
      'control', windows as never, 'http://127.0.0.1:5173',
    )).toBe(false);
    expect(isTrustedSender(
      { sender: controlContents, senderFrame: { url: mainFrame.url } } as never,
      'control', windows as never, 'http://127.0.0.1:5173',
    )).toBe(false);
    mainFrame.url = 'https://example.com/control/index.html';
    expect(isTrustedSender(
      { sender: controlContents, senderFrame: mainFrame } as never,
      'control', windows as never, 'http://127.0.0.1:5173',
    )).toBe(false);
  });

  it('uses the role-specific page and forbids production connections', () => {
    expect(expectedPageUrl('mascot', 'http://127.0.0.1:5173'))
      .toBe('http://127.0.0.1:5173/mascot/index.html');
    expect(contentSecurityPolicy(true)).toContain("connect-src 'none'");
    expect(contentSecurityPolicy(false)).toContain('ws://127.0.0.1:5173');
  });

  it('rejects unexpected and oversized arguments', () => {
    expect(validNoArgumentCall([])).toBe(true);
    expect(validNoArgumentCall(['extra'])).toBe(false);
    expect(validNoArgumentCall([{ text: 'x'.repeat(300_000) }])).toBe(false);
  });
});
