import type { BrowserWindow, IpcMainInvokeEvent } from 'electron';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import type { WindowRole } from '../shared/contracts';

type Sender = Pick<IpcMainInvokeEvent, 'sender' | 'senderFrame'>;
type RegisteredWindow = Pick<BrowserWindow, 'webContents'>;

export function expectedPageUrl(role: WindowRole, devUrl: string | undefined): string {
  if (devUrl) return new URL(`${role}/index.html`, `${devUrl}/`).href;
  const outputDir = dirname(fileURLToPath(import.meta.url));
  return pathToFileURL(join(outputDir, `../renderer/${role}/index.html`)).href;
}

export function isTrustedSender(
  event: Sender,
  role: WindowRole,
  windows: Record<WindowRole, RegisteredWindow>,
  devUrl: string | undefined,
): boolean {
  const contents = windows[role].webContents;
  const frame = event.senderFrame;
  return event.sender.id === contents.id
    && frame === contents.mainFrame
    && frame.url === expectedPageUrl(role, devUrl);
}

export function secureWindow(window: BrowserWindow): void {
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  window.webContents.on('will-navigate', (event) => event.preventDefault());
}

export function contentSecurityPolicy(production: boolean): string {
  const script = production ? "'self'" : "'self' 'unsafe-inline'";
  const connect = production ? "'none'" : "'self' ws://127.0.0.1:5173";
  return [
    "default-src 'self'",
    `script-src ${script}`,
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data:",
    "font-src 'self'",
    `connect-src ${connect}`,
    "object-src 'none'",
    "frame-src 'none'",
    "base-uri 'none'",
    "form-action 'none'",
  ].join('; ');
}
