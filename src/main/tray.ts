import { app, Menu, nativeImage, Tray } from 'electron';
import { join } from 'node:path';

export interface TrayActions {
  openControl(): void;
  restoreMascot(): void;
  quit(): void;
}

export function createTray(actions: TrayActions): Tray {
  const iconPath = join(app.getAppPath(), 'resources', 'trayTemplate.png');
  const image = nativeImage.createFromPath(iconPath);
  if (image.isEmpty()) throw new Error(`Tray icon could not be loaded: ${iconPath}`);
  image.setTemplateImage(true);

  const tray = new Tray(image);
  tray.setToolTip('RebeccAI');
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: 'Открыть центр', click: actions.openControl },
    { label: 'Вернуть маскота', click: actions.restoreMascot },
    { type: 'separator' },
    { label: 'Выход', click: actions.quit },
  ]));
  return tray;
}
