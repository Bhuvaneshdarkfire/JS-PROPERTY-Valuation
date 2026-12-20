-- Admin-configurable case types. Additive only: existing cases keep case_type_id = NULL.

-- CreateTable
CREATE TABLE "case_types" (
    "id" UUID NOT NULL,
    "organization_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "code" TEXT NOT NULL,
    "description" TEXT,
    "color" TEXT NOT NULL DEFAULT '#2563EB',
    "sort_order" INTEGER NOT NULL DEFAULT 0,
    "is_default" BOOLEAN NOT NULL DEFAULT false,
    "is_active" BOOLEAN NOT NULL DEFAULT true,
    "stages" TEXT[] DEFAULT ARRAY[]::TEXT[],
    "require_stage" BOOLEAN NOT NULL DEFAULT false,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "case_types_pkey" PRIMARY KEY ("id")
);

-- AlterTable
ALTER TABLE "cases" ADD COLUMN "case_type_id" UUID;

-- AlterTable
ALTER TABLE "inspections" ADD COLUMN "construction_stage" TEXT,
ADD COLUMN "stage_progress" INTEGER;

-- CreateIndex
CREATE INDEX "case_types_organization_id_is_active_idx" ON "case_types"("organization_id", "is_active");

-- CreateIndex
CREATE UNIQUE INDEX "case_types_organization_id_code_key" ON "case_types"("organization_id", "code");

-- CreateIndex
CREATE UNIQUE INDEX "case_types_organization_id_name_key" ON "case_types"("organization_id", "name");

-- CreateIndex
CREATE INDEX "cases_case_type_id_idx" ON "cases"("case_type_id");

-- AddForeignKey
ALTER TABLE "cases" ADD CONSTRAINT "cases_case_type_id_fkey" FOREIGN KEY ("case_type_id") REFERENCES "case_types"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "case_types" ADD CONSTRAINT "case_types_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "organizations"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- Starting types requested by the client, for every existing organization (editable afterwards).
INSERT INTO "case_types" ("id", "organization_id", "name", "code", "description", "color", "sort_order", "is_default", "stages", "require_stage", "updated_at")
SELECT gen_random_uuid(), o."id", 'Normal Case', 'NORMAL', 'Standard property valuation of a completed property.', '#2563EB', 1, true, ARRAY[]::TEXT[], false, CURRENT_TIMESTAMP
FROM "organizations" o
ON CONFLICT DO NOTHING;

INSERT INTO "case_types" ("id", "organization_id", "name", "code", "description", "color", "sort_order", "is_default", "stages", "require_stage", "updated_at")
SELECT gen_random_uuid(), o."id", 'Stage Case', 'STAGE', 'Valuation of a property under construction; the engineer records the construction stage reached.', '#D97706', 2, false,
       ARRAY['Site clearance / excavation', 'Foundation', 'Plinth level', 'Lintel level', 'Roof slab', 'Brickwork & plastering', 'Flooring & finishing', 'Completed'], true, CURRENT_TIMESTAMP
FROM "organizations" o
ON CONFLICT DO NOTHING;
