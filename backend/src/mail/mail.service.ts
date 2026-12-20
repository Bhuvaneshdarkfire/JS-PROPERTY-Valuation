import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import nodemailer, { Transporter } from 'nodemailer';

/** Sends transactional mail over SMTP. Without SMTP_HOST it only logs (development). */
@Injectable()
export class MailService {
  private readonly logger = new Logger(MailService.name);
  private readonly transporter?: Transporter;

  constructor(private readonly config: ConfigService) {
    const host = config.get<string>('SMTP_HOST');
    if (host) {
      this.transporter = nodemailer.createTransport({
        host,
        port: Number(config.get('SMTP_PORT') ?? 587),
        secure: Number(config.get('SMTP_PORT')) === 465,
        auth: config.get('SMTP_USER') ? { user: config.get('SMTP_USER'), pass: config.get('SMTP_PASS') } : undefined,
      });
    }
  }

  async send(to: string, subject: string, text: string): Promise<void> {
    if (!this.transporter) {
      if (this.config.get('NODE_ENV') !== 'production') this.logger.warn(`[mail disabled] to=${to} subject="${subject}"\n${text}`);
      else this.logger.error('SMTP is not configured; email not sent');
      return;
    }
    await this.transporter.sendMail({ from: this.config.get('MAIL_FROM'), to, subject, text });
  }
}
