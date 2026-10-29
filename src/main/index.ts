import { app } from 'electron';
import { bootstrap } from './bootstrap';
import type { Runtime } from './bootstrap';

let runtime: Runtime | null = null;
let disposalStarted = false;

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => runtime?.showControl());
  app.whenReady().then(async () => {
    runtime = await bootstrap();
  }).catch((error: unknown) => {
    console.error('Failed to start RebeccAI:', error);
    app.quit();
  });
  app.on('activate', () => runtime?.showControl());
  app.on('before-quit', (event) => {
    if (!runtime || disposalStarted) return;
    event.preventDefault();
    disposalStarted = true;
    void runtime.dispose().catch((error: unknown) => {
      console.error('Failed to save window position on quit:', error);
    }).finally(() => app.quit());
  });
}

app.on('window-all-closed', () => {
  // The tray will own quitting in T1.05.
});
