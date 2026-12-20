-- CreateEnum
CREATE TYPE "LocationType" AS ENUM ('ASSIGNED', 'ENGINEER_CONFIRMED', 'PHOTO_CAPTURE', 'MANUAL_CORRECTION', 'IMPORTED_EXIF', 'IMPORTED_OCR');

-- CreateEnum
CREATE TYPE "AddressState" AS ENUM ('DETECTED', 'CONFIRMED', 'CORRECTED', 'PENDING', 'UNAVAILABLE');

-- CreateEnum
CREATE TYPE "LocationVerification" AS ENUM ('NEARBY', 'REVIEW', 'MISMATCH', 'NO_REFERENCE');

-- CreateEnum
CREATE TYPE "LocationReview" AS ENUM ('PENDING', 'ACCEPTED', 'REJECTED');

-- AlterTable
ALTER TABLE "attachments" ALTER COLUMN "latitude" SET DATA TYPE DECIMAL(11,8),
ALTER COLUMN "longitude" SET DATA TYPE DECIMAL(11,8);

-- CreateTable
CREATE TABLE "location_records" (
    "id" UUID NOT NULL,
    "organization_id" UUID NOT NULL,
    "case_id" UUID NOT NULL,
    "attachment_id" UUID,
    "client_id" UUID,
    "type" "LocationType" NOT NULL,
    "latitude" DECIMAL(11,8) NOT NULL,
    "longitude" DECIMAL(11,8) NOT NULL,
    "accuracy_m" DECIMAL(8,2),
    "altitude_m" DECIMAL(9,2),
    "heading_deg" DECIMAL(5,1),
    "location_at" TIMESTAMP(3),
    "captured_at" TIMESTAMP(3),
    "received_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "source" TEXT NOT NULL,
    "is_mock" BOOLEAN,
    "detected_address" JSONB,
    "confirmed_address" JSONB,
    "address_state" "AddressState" NOT NULL DEFAULT 'PENDING',
    "geocoder" TEXT,
    "geocoded_at" TIMESTAMP(3),
    "distance_m" DECIMAL(12,2),
    "verification" "LocationVerification",
    "engineer_remarks" TEXT,
    "review_status" "LocationReview",
    "review_note" TEXT,
    "reviewed_by_id" UUID,
    "reviewed_at" TIMESTAMP(3),
    "corrects_id" UUID,
    "created_by_id" UUID NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "location_records_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "location_records_client_id_key" ON "location_records"("client_id");

-- CreateIndex
CREATE INDEX "location_records_case_id_type_idx" ON "location_records"("case_id", "type");

-- CreateIndex
CREATE INDEX "location_records_attachment_id_idx" ON "location_records"("attachment_id");

-- CreateIndex
CREATE INDEX "location_records_organization_id_verification_idx" ON "location_records"("organization_id", "verification");

-- AddForeignKey
ALTER TABLE "location_records" ADD CONSTRAINT "location_records_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "organizations"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "location_records" ADD CONSTRAINT "location_records_case_id_fkey" FOREIGN KEY ("case_id") REFERENCES "cases"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "location_records" ADD CONSTRAINT "location_records_attachment_id_fkey" FOREIGN KEY ("attachment_id") REFERENCES "attachments"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "location_records" ADD CONSTRAINT "location_records_created_by_id_fkey" FOREIGN KEY ("created_by_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "location_records" ADD CONSTRAINT "location_records_reviewed_by_id_fkey" FOREIGN KEY ("reviewed_by_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "location_records" ADD CONSTRAINT "location_records_corrects_id_fkey" FOREIGN KEY ("corrects_id") REFERENCES "location_records"("id") ON DELETE SET NULL ON UPDATE CASCADE;

