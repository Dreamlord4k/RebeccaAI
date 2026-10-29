import { BrowserWindow, screen } from 'electron';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { Position } from '../../shared/contracts';
import { clampPosition } from './position';

const outputDir = dirname(fileURLToPath(import.meta.url));

export function createMascotWindow(savedPosition: Position | null = null): BrowserWindow {
  const width = 160;
  const height = 200;
  const position = clampPosition(
    savedPosition,
    screen.getAllDisplays(),
    screen.getPrimaryDisplay().id,
    { width, height },
  );
  const window = new BrowserWindow({
    x: position.x,
    y: position.y,
    width,
    height,
    transparent: true,
    frame: false,
    resizable: false,
    hasShadow: false,
    backgroundColor: '#00000000',
    show: false,
    skipTaskbar: true,
    webPreferences: {
      preload: join(outputDir, '../preload/index.cjs'),
      nodeIntegration: false,
      contextIsolation: true,
      sandbox: true,
    },
  });

  window.setAlwaysOnTop(true, 'floating');
  const devUrl = process.env.ELECTRON_RENDERER_URL;
  if (devUrl) {
    void window.loadURL(`${devUrl}/mascot/index.html`);
  } else {
    void window.loadFile(join(outputDir, '../renderer/mascot/index.html'));
  }
  window.webContents.once('did-finish-load', () => {
    if (!window.isVisible()) window.showInactive();
  });
  return window;
}
