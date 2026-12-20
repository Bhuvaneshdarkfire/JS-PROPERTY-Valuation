import { Global, Module } from '@nestjs/common';
import { CasesController } from './cases.controller';
import { CasesService } from './cases.service';
import { CaseAccessService } from './case-access.service';

@Global()
@Module({ controllers: [CasesController], providers: [CasesService, CaseAccessService], exports: [CasesService, CaseAccessService] })
export class CasesModule {}
