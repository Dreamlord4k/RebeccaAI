import { afterEach, describe, expect, it } from 'vitest';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { WindowStateStore } from '../src/core/settings/window-state';

const directories: string[] = [];
async function temporaryDirectory(): Promise<string> {
  const directory = await mkdtemp(join(tmpdir(), 'rebeccai-window-'));
  directories.push(directory);
  return directory;
}

afterEach(async () => {
  await Promise.all(directories.splice(0).map((directory) => rm(directory, {
    recursive: true,
    force: true,
  })));
});

describe('window state store', () => {
  it('treats damaged JSON as an absent position', async () => {
    const directory = await temporaryDirectory();
    await writeFile(join(directory, 'window-state.json'), '{broken');
    expect(await new WindowStateStore(directory).load()).toBeNull();
  });

  it('writes and reads back the latest position atomically', async () => {
    const directory = await temporaryDirectory();
    const store = new WindowStateStore(directory);
    store.schedule({ displayId: 1, x: 10, y: 20 });
    store.schedule({ displayId: 2, x: -400, y: 320 });
    await store.flush();
    expect(await new WindowStateStore(directory).load())
      .toEqual({ displayId: 2, x: -400, y: 320 });
    expect(JSON.parse(await readFile(join(directory, 'window-state.json'), 'utf8')))
      .toEqual({ displayId: 2, x: -400, y: 320 });
  });
});
