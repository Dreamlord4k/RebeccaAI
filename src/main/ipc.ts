import { app, ipcMain } from 'electron';
import type { BrowserWindow, IpcMainInvokeEvent } from 'electron';
import { z } from 'zod';
import { IPC_CHANNELS } from '../shared/ipc';
import type { WindowRole } from '../shared/contracts';
import { isTrustedSender } from './security';
import type { DragController } from './windows/drag';

const noArguments = z.tuple([]);

export function validNoArgumentCall(args: unknown[]): boolean {
  try {
    return JSON.stringify(args).length <= 256 * 1024 && noArguments.safeParse(args).success;
  } catch {
    return false;
  }
}

export function registerIpc(
  control: BrowserWindow,
  mascot: BrowserWindow,
  drag: DragController,
): void {
  const windows = { control, mascot };
  const roles: WindowRole[] = ['control', 'mascot'];

  const validate = (event: IpcMainInvokeEvent, args: unknown[]): void => {
    if (!validNoArgumentCall(args)) {
      throw new Error('Недопустимые аргументы');
    }
    const accepted = roles.some((role) =>
      isTrustedSender(event, role, windows, process.env.ELECTRON_RENDERER_URL),
    );
    if (!accepted) throw new Error('Недоверенный отправитель');
  };

  ipcMain.handle(IPC_CHANNELS.version, (event, ...args: unknown[]) => {
    validate(event, args);
    return app.getVersion();
  });
  ipcMain.handle(IPC_CHANNELS.openControl, (event, ...args: unknown[]) => {
    validate(event, args);
    control.show();
    control.focus();
  });
  ipcMain.handle(IPC_CHANNELS.drag, (event, ...args: unknown[]) => {
    if (!isTrustedSender(event, 'mascot', windows, process.env.ELECTRON_RENDERER_URL)) {
      throw new Error('Недоверенный отправитель');
    }
    const parsed = z.tuple([z.enum(['start', 'end', 'cancel'])]).safeParse(args);
    if (!parsed.success) throw new Error('Недопустимые аргументы');
    switch (parsed.data[0]) {
      case 'start': drag.start(); return;
      case 'end': return drag.end();
      case 'cancel': drag.cancel(); return;
    }
  });
}
