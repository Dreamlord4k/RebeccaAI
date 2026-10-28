import { createControlWindow } from './windows/control';
import { createMascotWindow } from './windows/mascot';
import { registerIpc } from './ipc';
import { secureWindow } from './security';
import { app, ipcMain, session } from 'electron';
import { createTray } from './tray';

export interface Runtime {
  showControl(): void;
  dispose(): void;
}

export function bootstrap(): Runtime {
  session.defaultSession.setPermissionRequestHandler((_contents, _permission, callback) => {
    callback(false);
  });
  const control = createControlWindow();
  const mascot = createMascotWindow();
  secureWindow(control);
  secureWindow(mascot);
  registerIpc(control, mascot);

  let quitting = false;
  const showControl = (): void => {
    if (control.isMinimized()) control.restore();
    control.show();
    control.focus();
  };
  control.on('close', (event) => {
    if (quitting) return;
    event.preventDefault();
    control.hide();
  });

  const tray = createTray({
    openControl: showControl,
    restoreMascot: () => {
      if (!mascot.isVisible()) mascot.showInactive();
      mascot.moveTop();
    },
    quit: () => {
      quitting = true;
      app.quit();
    },
  });

  return {
    showControl,
    dispose: () => {
      quitting = true;
      tray.destroy();
      ipcMain.removeHandler('app:version');
      ipcMain.removeHandler('control:open');
    },
  };
}
