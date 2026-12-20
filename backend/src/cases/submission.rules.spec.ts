import { submissionProblems } from './submission.rules';

describe('submissionProblems', () => {
  const complete = {
    property: { propertyType: 'Residential', addressLine1: '12 Main Rd', ownerName: 'R. Kumar' },
    inspection: { inspectedAt: new Date(), constructionType: 'RCC', buildingCondition: 'Good' },
    measurementCount: 2,
    photoCount: 3,
  };
  it('passes a complete case', () => expect(submissionProblems(complete)).toEqual([]));
  it('lists every missing item', () => {
    const p = submissionProblems({ property: null, inspection: null, measurementCount: 0, photoCount: 0 });
    expect(p).toHaveLength(6);
  });
  it('requires a construction stage only when the case type asks for it', () => {
    expect(submissionProblems({ ...complete, caseType: { name: 'Normal Case', requireStage: false } })).toEqual([]);
    expect(submissionProblems({ ...complete, caseType: { name: 'Stage Case', requireStage: true } })).toEqual(['Construction stage is required for Stage Case']);
    expect(submissionProblems({ ...complete, caseType: { name: 'Stage Case', requireStage: true }, inspection: { ...complete.inspection, constructionStage: 'Roof slab' } })).toEqual([]);
  });
});
