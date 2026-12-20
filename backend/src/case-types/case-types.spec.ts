import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { CreateCaseTypeDto } from './case-types.dto';
import { codeFromName } from './case-types.service';

describe('case types', () => {
  it('derives a code from the name', () => {
    expect(codeFromName('Stage Case')).toBe('STAGE_CASE');
    expect(codeFromName('  Re-valuation (bank) ')).toBe('RE_VALUATION_BANK');
    expect(codeFromName('2nd visit')).toBe('T_2ND_VISIT');
  });
  it('cleans stages and validates colour', () => {
    const dto = plainToInstance(CreateCaseTypeDto, { name: ' Stage Case ', stages: [' Foundation', 'foundation', '', 'Roof slab'], color: '#D97706' });
    expect(validateSync(dto)).toEqual([]);
    expect(dto.name).toBe('Stage Case');
    expect(dto.stages).toEqual(['Foundation', 'Roof slab']);
    expect(validateSync(plainToInstance(CreateCaseTypeDto, { name: 'X1', color: 'red' })).map((e) => e.property)).toEqual(['color']);
  });
});
