import { createControlWindow } from './windows/control';
import { createMascotWindow } from './windows/mascot';

export function bootstrap(): void {
  createControlWindow();
  createMascotWindow();
}
