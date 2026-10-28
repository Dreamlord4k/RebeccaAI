import { app } from 'electron';
import { bootstrap } from './bootstrap';

app.whenReady().then(bootstrap).catch((error: unknown) => {
  console.error('Failed to start RebeccAI:', error);
  app.quit();
});

app.on('window-all-closed', () => {
  // The tray will own quitting in T1.05.
});
