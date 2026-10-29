import { createControlWindow } from './windows/control';
import { createMascotWindow } from './windows/mascot';
import { registerIpc } from './ipc';
import { secureWindow } from './security';
import { app, ipcMain, screen, session } from 'electron';
import { createTray } from './tray';
import { WindowStateStore } from '../core/settings/window-state';
import { clampPosition } from './windows/position';
import { DragController } from './windows/drag';

export interface Runtime {
  showControl(): void;
  dispose(): Promise<void>;
}

export async function bootstrap(): Promise<Runtime> {
  session.defaultSession.setPermissionRequestHandler((_contents, _permission, callback) => {
    callback(false);
  });
  const control = createControlWindow();
  const positions = new WindowStateStore(app.getPath('userData'));
  const mascot = createMascotWindow(await positions.load());
  secureWindow(control);
  secureWindow(mascot);

  let lastPosition = {
    displayId: screen.getDisplayMatching(mascot.getBounds()).id,
    x: mascot.getBounds().x,
    y: mascot.getBounds().y,
  };
  positions.schedule(lastPosition);
  const savePosition = (): void => {
    if (drag.isActive()) return;
    const bounds = mascot.getBounds();
    lastPosition = {
      displayId: screen.getDisplayMatching(bounds).id,
      x: bounds.x,
      y: bounds.y,
    };
    positions.schedule(lastPosition);
  };
  const reposition = (): void => {
    const bounds = mascot.getBounds();
    const next = clampPosition(
      lastPosition,
      screen.getAllDisplays(),
      screen.getPrimaryDisplay().id,
      { width: bounds.width, height: bounds.height },
    );
    mascot.setPosition(next.x, next.y);
    lastPosition = next;
    positions.schedule(next);
  };
  const drag = new DragController({
    cursor: () => screen.getCursorScreenPoint(),
    position: () => {
      const bounds = mascot.getBounds();
      return { x: bounds.x, y: bounds.y };
    },
    move: (x, y) => mascot.setPosition(x, y),
    finish: () => {
      const bounds = mascot.getBounds();
      const next = clampPosition(
        {
          displayId: screen.getDisplayMatching(bounds).id,
          x: bounds.x,
          y: bounds.y,
        },
        screen.getAllDisplays(),
        screen.getPrimaryDisplay().id,
        { width: bounds.width, height: bounds.height },
      );
      mascot.setPosition(next.x, next.y);
      lastPosition = next;
      positions.schedule(next);
    },
  });
  registerIpc(control, mascot, drag);
  mascot.on('moved', savePosition);
  screen.on('display-added', reposition);
  screen.on('display-removed', reposition);
  screen.on('display-metrics-changed', reposition);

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
      const primary = screen.getPrimaryDisplay();
      const bounds = mascot.getBounds();
      const reset = clampPosition(null, [primary], primary.id, bounds);
      mascot.setPosition(reset.x, reset.y);
      lastPosition = reset;
      positions.schedule(reset);
      if (!mascot.isVisible()) mascot.showInactive();
      mascot.moveTop();
    },
    quit: () => {
      app.quit();
    },
  });

  return {
    showControl,
    dispose: async () => {
      quitting = true;
      drag.cancel();
      screen.removeListener('display-added', reposition);
      screen.removeListener('display-removed', reposition);
      screen.removeListener('display-metrics-changed', reposition);
      mascot.removeListener('moved', savePosition);
      await positions.flush();
      tray.destroy();
      ipcMain.removeHandler('app:version');
      ipcMain.removeHandler('control:open');
      ipcMain.removeHandler('mascot:drag');
    },
  };
}
