import { Global, Module } from '@nestjs/common';
import { FinanceCompaniesController, PhotoRequirementsController } from './finance-companies.controller';
import { FinanceCompaniesService } from './finance-companies.service';
import { PhotoRulesService } from '../attachments/photo-rules.service';

@Global()
@Module({ controllers: [FinanceCompaniesController, PhotoRequirementsController], providers: [FinanceCompaniesService, PhotoRulesService], exports: [FinanceCompaniesService, PhotoRulesService] })
export class FinanceCompaniesModule {}
