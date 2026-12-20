-- CreateEnum
CREATE TYPE "TicketFormat" AS ENUM ('NAME_SEQ', 'SEQ_ONLY');

-- AlterTable
ALTER TABLE "cases" ADD COLUMN     "applicant_name" TEXT,
ADD COLUMN     "finance_company_id" UUID,
ADD COLUMN     "finance_reference" TEXT,
ADD COLUMN     "loan_reference" TEXT,
ADD COLUMN     "ticket_seq" INTEGER;

-- AlterTable
ALTER TABLE "attachments" ADD COLUMN     "capture_source" TEXT,
ADD COLUMN     "compression" TEXT,
ADD COLUMN     "floor" TEXT,
ADD COLUMN     "gps_accuracy" DECIMAL(8,2),
ADD COLUMN     "original_size_bytes" INTEGER,
ADD COLUMN     "photo_category" TEXT,
ADD COLUMN     "photo_subcategory" TEXT,
ADD COLUMN     "room" TEXT,
ADD COLUMN     "sort_order" INTEGER NOT NULL DEFAULT 0;

-- CreateTable
CREATE TABLE "finance_companies" (
    "id" UUID NOT NULL,
    "organization_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "display_name" TEXT,
    "code" TEXT,
    "ticket_prefix" TEXT NOT NULL,
    "ticket_format" "TicketFormat" NOT NULL DEFAULT 'NAME_SEQ',
    "last_ticket_no" INTEGER NOT NULL DEFAULT 0,
    "branch_name" TEXT,
    "contact_person" TEXT,
    "email" TEXT,
    "phone" TEXT,
    "address" TEXT,
    "notes" TEXT,
    "is_active" BOOLEAN NOT NULL DEFAULT true,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "finance_companies_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "finance_company_engineers" (
    "finance_company_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "finance_company_engineers_pkey" PRIMARY KEY ("finance_company_id","user_id")
);

-- CreateTable
CREATE TABLE "photo_requirements" (
    "id" UUID NOT NULL,
    "organization_id" UUID NOT NULL,
    "finance_company_id" UUID,
    "property_type" TEXT,
    "category_id" TEXT NOT NULL,
    "min_count" INTEGER NOT NULL DEFAULT 1,
    "is_active" BOOLEAN NOT NULL DEFAULT true,
    "effective_from" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "photo_requirements_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "finance_companies_organization_id_is_active_idx" ON "finance_companies"("organization_id", "is_active");

-- CreateIndex
CREATE UNIQUE INDEX "finance_companies_organization_id_ticket_prefix_key" ON "finance_companies"("organization_id", "ticket_prefix");

-- CreateIndex
CREATE UNIQUE INDEX "finance_companies_organization_id_code_key" ON "finance_companies"("organization_id", "code");

-- CreateIndex
CREATE INDEX "finance_company_engineers_user_id_idx" ON "finance_company_engineers"("user_id");

-- CreateIndex
CREATE INDEX "photo_requirements_organization_id_is_active_idx" ON "photo_requirements"("organization_id", "is_active");

-- CreateIndex
CREATE INDEX "cases_finance_company_id_status_idx" ON "cases"("finance_company_id", "status");

-- CreateIndex
CREATE UNIQUE INDEX "cases_finance_company_id_ticket_seq_key" ON "cases"("finance_company_id", "ticket_seq");

-- CreateIndex
CREATE INDEX "attachments_case_id_photo_category_idx" ON "attachments"("case_id", "photo_category");

-- AddForeignKey
ALTER TABLE "cases" ADD CONSTRAINT "cases_finance_company_id_fkey" FOREIGN KEY ("finance_company_id") REFERENCES "finance_companies"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_companies" ADD CONSTRAINT "finance_companies_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "organizations"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_company_engineers" ADD CONSTRAINT "finance_company_engineers_finance_company_id_fkey" FOREIGN KEY ("finance_company_id") REFERENCES "finance_companies"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_company_engineers" ADD CONSTRAINT "finance_company_engineers_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "photo_requirements" ADD CONSTRAINT "photo_requirements_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "organizations"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "photo_requirements" ADD CONSTRAINT "photo_requirements_finance_company_id_fkey" FOREIGN KEY ("finance_company_id") REFERENCES "finance_companies"("id") ON DELETE CASCADE ON UPDATE CASCADE;

