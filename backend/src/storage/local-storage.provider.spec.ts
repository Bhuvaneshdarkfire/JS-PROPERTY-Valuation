import { mkdtempSync, rmSync } from 'fs';
import { tmpdir } from 'os';
import * as path from 'path';
import { LocalStorageProvider } from './local-storage.provider';

describe('LocalStorageProvider', () => {
  let dir: string;
  let storage: LocalStorageProvider;

  beforeEach(() => {
    dir = mkdtempSync(path.join(tmpdir(), 'dpb-storage-'));
    storage = new LocalStorageProvider(dir);
  });
  afterEach(() => rmSync(dir, { recursive: true, force: true }));

  it('uploads, reads metadata, reads and deletes', async () => {
    const key = 'org/a/case/b/file.jpg';
    await storage.upload(key, Buffer.from('hello'));
    expect((await storage.getMetadata(key))?.sizeBytes).toBe(5);
    expect((await storage.readBuffer(key)).toString()).toBe('hello');
    await storage.delete(key);
    expect(await storage.getMetadata(key)).toBeNull();
  });

  it.each(['../etc/passwd', 'a/../../x', '/abs/path', 'a//b', './a', 'a/./b', 'a\\b'])('rejects unsafe key %s', (key) => {
    expect(() => storage.resolve(key)).toThrow();
  });

});
