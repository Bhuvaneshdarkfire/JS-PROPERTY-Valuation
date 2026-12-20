import { Readable } from 'stream';

export const STORAGE_PROVIDER = Symbol('STORAGE_PROVIDER');

export interface StoredObjectMetadata {
  key: string;
  sizeBytes: number;
  modifiedAt: Date;
}

/**
 * Storage abstraction. Keys are opaque, server-generated relative paths
 * (e.g. "org/<uuid>/case/<uuid>/<random>.jpg"). Implementations: LocalStorageProvider
 * now; an S3-compatible provider can be added later without touching callers.
 */
export interface StorageProvider {
  upload(key: string, data: Buffer, contentType: string): Promise<StoredObjectMetadata>;
  read(key: string): Promise<Readable>;
  readBuffer(key: string): Promise<Buffer>;
  delete(key: string): Promise<void>;
  getMetadata(key: string): Promise<StoredObjectMetadata | null>;
}
