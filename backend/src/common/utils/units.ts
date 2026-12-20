/** Length / area unit conversions. All physical values come from manual entry. */
export type LengthUnit = 'FT' | 'M';
export type AreaUnit = 'SQFT' | 'SQM';

export const FT_PER_M = 3.280839895;
export const SQFT_PER_SQM = FT_PER_M * FT_PER_M;

export const areaUnitFor = (u: LengthUnit): AreaUnit => (u === 'FT' ? 'SQFT' : 'SQM');

export function convertArea(value: number, from: AreaUnit, to: AreaUnit): number {
  if (from === to) return value;
  return from === 'SQM' ? value * SQFT_PER_SQM : value / SQFT_PER_SQM;
}

export const round = (v: number, dp = 3) => Math.round(v * 10 ** dp) / 10 ** dp;

/** Rectangular area from manually measured length × width, in the requested area unit. */
export function rectArea(length: number, width: number, lengthUnit: LengthUnit, areaUnit: AreaUnit): number {
  return round(convertArea(length * width, areaUnitFor(lengthUnit), areaUnit));
}

/** Display-only conversions for drawings. Values always originate from measured inputs. */
export type LengthDisplayUnit = 'FT' | 'FT_IN' | 'IN' | 'M';
export type AreaDisplayUnit = 'SQFT' | 'SQM' | 'CENT' | 'ACRE';
const SQFT_PER = { SQFT: 1, SQM: SQFT_PER_SQM, CENT: 435.6, ACRE: 43560 } as const;
const AREA_LABEL = { SQFT: 'sq ft', SQM: 'sq m', CENT: 'cents', ACRE: 'acres' } as const;

const trim = (v: number, dp: number) => {
  const s = v.toFixed(dp);
  return s.includes('.') ? s.replace(/0+$/, '').replace(/\.$/, '') : s;
};

export function formatLength(value: number, unit: LengthUnit, display?: LengthDisplayUnit | null): string {
  const d = display ?? unit;
  const ft = unit === 'FT' ? value : value * FT_PER_M;
  if (d === 'M') return `${trim(unit === 'M' ? value : value / FT_PER_M, 2)} m`;
  if (d === 'IN') return `${trim(ft * 12, 1)} in`;
  if (d === 'FT_IN') {
    let whole = Math.floor(ft + 1e-9);
    let inches = Math.round((ft - whole) * 12 * 2) / 2; // nearest half inch
    if (inches >= 12) { whole += 1; inches -= 12; }
    return `${whole}' ${trim(inches, 1)}"`;
  }
  return `${trim(ft, 2)} ft`;
}

export function convertAreaDisplay(value: number, from: AreaUnit, to: AreaDisplayUnit): number {
  return (value * SQFT_PER[from]) / SQFT_PER[to];
}

export function formatArea(value: number, from: AreaUnit, display?: AreaDisplayUnit | null): string {
  const to = display ?? from;
  const v = convertAreaDisplay(value, from, to);
  return `${trim(v, to === 'ACRE' ? 4 : to === 'CENT' ? 3 : 2)} ${AREA_LABEL[to]}`;
}
