import { Global, Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { LocalStorageProvider } from './local-storage.provider';
import { STORAGE_PROVIDER } from './storage.provider';

@Global()
@Module({
  providers: [
    {
      provide: STORAGE_PROVIDER,
      inject: [ConfigService],
      useFactory: (config: ConfigService) => {
        const driver = config.get<string>('STORAGE_DRIVER') ?? 'local';
        if (driver !== 'local') throw new Error(`Unsupported STORAGE_DRIVER "${driver}" (only "local" in Phase 1)`);
        return new LocalStorageProvider(config.get<string>('UPLOAD_DIR') ?? './data/uploads');
      },
    },
  ],
  exports: [STORAGE_PROVIDER],
})
export class StorageModule {}
