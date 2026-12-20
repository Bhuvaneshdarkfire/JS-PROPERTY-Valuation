import { Injectable, Logger } from '@nestjs/common';
import { createReadStream, promises as fs } from 'fs';
import * as path from 'path';
import { Readable } from 'stream';
import { StorageProvider, StoredObjectMetadata } from './storage.provider';

const SAFE_KEY = /^[A-Za-z0-9][A-Za-z0-9/_.-]{0,511}$/;

/** Stores files on the local (persistent volume) filesystem under a single root. */
@Injectable()
export class LocalStorageProvider implements StorageProvider {
  private readonly logger = new Logger(LocalStorageProvider.name);
  private readonly root: string;

  constructor(rootDir: string) {
    this.root = path.resolve(rootDir);
  }

  /** Resolves a key to an absolute path, rejecting anything that escapes the root. */
  resolve(key: string): string {
    if (!SAFE_KEY.test(key) || key.split('/').some((p) => p === '..' || p === '.' || p === ''))
      throw new Error(`Unsafe storage key: ${key}`);
    const full = path.resolve(this.root, key);
    if (!full.startsWith(this.root + path.sep)) throw new Error(`Storage key escapes root: ${key}`);
    return full;
  }

  async upload(key: string, data: Buffer): Promise<StoredObjectMetadata> {
    const full = this.resolve(key);
    await fs.mkdir(path.dirname(full), { recursive: true, mode: 0o750 });
    // Write to a temp file and rename so readers never see partial files.
    const tmp = `${full}.part`;
    await fs.writeFile(tmp, data, { mode: 0o640, flag: 'wx' });
    await fs.rename(tmp, full);
    return { key, sizeBytes: data.length, modifiedAt: new Date() };
  }

  async read(key: string): Promise<Readable> {
    const full = this.resolve(key);
    await fs.access(full);
    return createReadStream(full);
  }

  async readBuffer(key: string): Promise<Buffer> {
    return fs.readFile(this.resolve(key));
  }

  async delete(key: string): Promise<void> {
    try {
      await fs.unlink(this.resolve(key));
    } catch (err: any) {
      if (err?.code !== 'ENOENT') throw err;
      this.logger.warn(`delete: ${key} already absent`);
    }
  }

  async getMetadata(key: string): Promise<StoredObjectMetadata | null> {
    try {
      const st = await fs.stat(this.resolve(key));
      return { key, sizeBytes: st.size, modifiedAt: st.mtime };
    } catch (err: any) {
      if (err?.code === 'ENOENT') return null;
      throw err;
    }
  }
}
