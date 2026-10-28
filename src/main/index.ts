import { app } from 'electron';
import { bootstrap } from './bootstrap';
import type { Runtime } from './bootstrap';

let runtime: Runtime | null = null;

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => runtime?.showControl());
  app.whenReady().then(() => {
    runtime = bootstrap();
  }).catch((error: unknown) => {
    console.error('Failed to start RebeccAI:', error);
    app.quit();
  });
  app.on('activate', () => runtime?.showControl());
  app.on('before-quit', () => runtime?.dispose());
}

app.on('window-all-closed', () => {
  // The tray will own quitting in T1.05.
});
