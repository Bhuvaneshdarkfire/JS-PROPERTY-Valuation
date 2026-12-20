import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { photoCategory } from '../catalog/catalog';

export interface MissingPhotos { categoryId: string; label: string; required: number; have: number }

/**
 * Admin-configured category requirements. A rule applies to a case only when it
 * matches the case's finance company / property type and was in effect when the
 * case was created, so existing cases keep the original one-photo rule.
 */
@Injectable()
export class PhotoRulesService {
  constructor(private readonly prisma: PrismaService) {}

  async requirementsFor(organizationId: string, financeCompanyId: string | null, propertyType: string | null, caseCreatedAt: Date) {
    const rules = await this.prisma.photoRequirement.findMany({
      where: {
        organizationId,
        isActive: true,
        effectiveFrom: { lte: caseCreatedAt },
        AND: [
          { OR: [{ financeCompanyId: null }, ...(financeCompanyId ? [{ financeCompanyId }] : [])] },
          { OR: [{ propertyType: null }, ...(propertyType ? [{ propertyType }] : [])] },
        ],
      },
    });
    const need = new Map<string, number>();
    for (const r of rules) if (photoCategory(r.categoryId)) need.set(r.categoryId, Math.max(need.get(r.categoryId) ?? 0, r.minCount));
    return need;
  }

  async missing(caseId: string, organizationId: string, financeCompanyId: string | null, propertyType: string | null, caseCreatedAt: Date): Promise<MissingPhotos[]> {
    const need = await this.requirementsFor(organizationId, financeCompanyId, propertyType, caseCreatedAt);
    if (!need.size) return [];
    const have = await this.prisma.attachment.groupBy({ by: ['photoCategory'], where: { caseId, deletedAt: null, photoCategory: { in: [...need.keys()] } }, _count: { _all: true } });
    const by = new Map(have.map((h) => [h.photoCategory, h._count._all]));
    const out: MissingPhotos[] = [];
    for (const [categoryId, required] of need) {
      const n = by.get(categoryId) ?? 0;
      if (n < required) out.push({ categoryId, label: photoCategory(categoryId)!.label, required, have: n });
    }
    return out;
  }
}
