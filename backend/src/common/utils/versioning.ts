import { HttpStatus } from '@nestjs/common';
import { AppError } from './errors';

/**
 * Optimistic concurrency conflict. The current server copy is returned so the
 * client can show both versions and let the engineer resolve manually.
 */
export const versionConflict = (server: unknown) =>
  new AppError(HttpStatus.CONFLICT, 'VERSION_CONFLICT', 'This record was changed on the server since you last downloaded it', { server });
