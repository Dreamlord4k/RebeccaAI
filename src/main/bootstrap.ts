import { createControlWindow } from './windows/control';
import { createMascotWindow } from './windows/mascot';
import { registerIpc } from './ipc';
import { secureWindow } from './security';
import { session } from 'electron';

export function bootstrap(): void {
  session.defaultSession.setPermissionRequestHandler((_contents, _permission, callback) => {
    callback(false);
  });
  const control = createControlWindow();
  const mascot = createMascotWindow();
  secureWindow(control);
  secureWindow(mascot);
  registerIpc(control, mascot);
}
