import { HttpException, HttpStatus } from '@nestjs/common';

/** HttpException carrying a stable machine-readable error code. */
export class AppError extends HttpException {
  constructor(status: HttpStatus, code: string, message: string, details?: unknown) {
    super({ code, message, details }, status);
  }
}
