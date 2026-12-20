import { Module } from '@nestjs/common';
import { ConfigModule, ConfigService } from '@nestjs/config';
import { APP_FILTER, APP_GUARD } from '@nestjs/core';
import { ThrottlerGuard, ThrottlerModule } from '@nestjs/throttler';
import { validateEnv } from './config/env.validation';
import { PrismaModule } from './prisma/prisma.module';
import { AuditModule } from './audit/audit.module';
import { MailModule } from './mail/mail.module';
import { StorageModule } from './storage/storage.module';
import { AuthModule } from './auth/auth.module';
import { UsersModule } from './users/users.module';
import { EngineersModule } from './engineers/engineers.module';
import { CasesModule } from './cases/cases.module';
import { NotificationsModule } from './notifications/notifications.module';
import { InspectionDataModule } from './inspection-data.module';
import { ReportsModule } from './reports/reports.module';
import { OrganizationModule } from './organization/organization.module';
import { FinanceCompaniesModule } from './finance-companies/finance-companies.module';
import { CaseTypesModule } from './case-types/case-types.module';
import { LocationsModule } from './locations/locations.module';
import { HealthController } from './health/health.controller';
import { JwtAuthGuard } from './common/guards/jwt-auth.guard';
import { RolesGuard } from './common/guards/roles.guard';
import { AllExceptionsFilter } from './common/filters/all-exceptions.filter';

@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true, validate: validateEnv }),
    ThrottlerModule.forRootAsync({
      inject: [ConfigService],
      useFactory: (c: ConfigService) => ({
        throttlers: [{ name: 'default', ttl: Number(c.get('THROTTLE_TTL_SECONDS') ?? 60) * 1000, limit: Number(c.get('THROTTLE_LIMIT') ?? 120) }],
        // E2E tests log in many times from one address; rate limiting is disabled only there.
        skipIf: () => c.get('NODE_ENV') === 'test' && c.get('THROTTLE_IN_TESTS') !== 'true',
      }),
    }),
    PrismaModule,
    AuditModule,
    MailModule,
    StorageModule,
    NotificationsModule,
    AuthModule,
    UsersModule,
    EngineersModule,
    CasesModule,
    InspectionDataModule,
    ReportsModule,
    OrganizationModule,
    FinanceCompaniesModule,
    CaseTypesModule,
    LocationsModule,
  ],
  controllers: [HealthController],
  providers: [
    // Order matters: throttle → authenticate → authorize.
    { provide: APP_GUARD, useClass: ThrottlerGuard },
    { provide: APP_GUARD, useClass: JwtAuthGuard },
    { provide: APP_GUARD, useClass: RolesGuard },
    { provide: APP_FILTER, useClass: AllExceptionsFilter },
  ],
})
export class AppModule {}
