import { useEffect, useRef, useState } from 'react';
import type { PointerEvent as ReactPointerEvent } from 'react';

export default function App() {
  const pointerId = useRef<number | null>(null);
  const [label, setLabel] = useState('');

  useEffect(() => {
    const cancel = (): void => {
      if (pointerId.current === null) return;
      pointerId.current = null;
      void window.assistant?.drag('cancel');
    };
    window.addEventListener('blur', cancel);
    return () => window.removeEventListener('blur', cancel);
  }, []);

  const start = (event: ReactPointerEvent<HTMLElement>): void => {
    if (event.button !== 0 || pointerId.current !== null) return;
    pointerId.current = event.pointerId;
    event.currentTarget.setPointerCapture(event.pointerId);
    void window.assistant?.drag('start');
  };

  const end = (event: ReactPointerEvent<HTMLElement>): void => {
    if (pointerId.current !== event.pointerId) return;
    pointerId.current = null;
    if (event.currentTarget.hasPointerCapture(event.pointerId)) {
      event.currentTarget.releasePointerCapture(event.pointerId);
    }
    void window.assistant?.drag('end').then((result) => {
      setLabel(result === 'click' ? 'Меню' : '');
    });
  };

  const cancel = (event: ReactPointerEvent<HTMLElement>): void => {
    if (pointerId.current !== event.pointerId) return;
    pointerId.current = null;
    void window.assistant?.drag('cancel');
  };

  return (
    <main
      className="mascot-stage"
      aria-label="Маскот помощника"
      onPointerDown={start}
      onPointerUp={end}
      onPointerCancel={cancel}
    >
      <div className="silhouette" aria-hidden="true">
        <span className="head" />
        <span className="neck" />
        <span className="body" />
        <span className="left-arm" />
        <span className="right-arm" />
        <span className="left-leg" />
        <span className="right-leg" />
        <span className="eye eye-left" />
        <span className="eye eye-right" />
      </div>
      {label && <output className="menu-hint">{label}</output>}
    </main>
  );
}
