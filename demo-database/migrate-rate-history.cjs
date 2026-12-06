
const fs = require('node:fs');

const report = JSON.parse(
  fs.readFileSync('rate-history-audit.json', 'utf8')
);

const PROJECT_ID = 'doodhflow';
const BUSINESS_ID = 'demo_business_001';

if (
  report.projectId !== PROJECT_ID ||
  report.businessId !== BUSINESS_ID
) {
  throw new Error('Invalid audit report project.');
}

const candidates = [];
const requiresReview = [];

function signature(record) {
  return JSON.stringify([
    record.productId,
    record.ratePaise,
    record.dailyQuantityMl,
    record.milkmanId
  ]);
}

for (const customer of report.customers) {

  if (
    customer.issues.length > 0 ||
    customer.evidence.length === 0 ||
    customer.currentMatchesLatestEvidence !== true
  ) {
    requiresReview.push({
      customerId: customer.customerId,
      reason: 'Invalid or unmatched evidence'
    });

    continue;
  }

  const evidence = [...customer.evidence].sort(
    (a, b) => a.date.localeCompare(b.date)
  );

  let previousSignature = null;
  let previousDate = null;

  for (const record of evidence) {

    const currentSignature = signature(record);

    if (currentSignature !== previousSignature) {

      candidates.push({
        customerId: customer.customerId,
        customerName: customer.customerName,

        proposedEffectiveDate: record.date,

        productId: record.productId,
        ratePaise: record.ratePaise,
        dailyQuantityMl: record.dailyQuantityMl,
        milkmanId: record.milkmanId,

        source: 'delivery_record_evidence',
        evidenceDeliveryId: record.deliveryId,

        previousEvidenceDate: previousDate,

        approved: false,
        reviewRequired: true
      });
    }

    previousSignature = currentSignature;
    previousDate = record.date;
  }
}

const result = {
  projectId: PROJECT_ID,
  businessId: BUSINESS_ID,

  generatedAt: new Date().toISOString(),

  mode: 'DRY_RUN',

  summary: {
    totalCustomers: report.customers.length,
    proposedHistoryRecords: candidates.length,
    approvedRecords: 0,
    customersWithIssues: requiresReview.length,
    databaseWrites: 0
  },

  candidates,
  requiresReview
};

fs.writeFileSync(
  'rate-history-migration-preview.json',
  JSON.stringify(result, null, 2)
);

console.log('\nCUSTOMER RATE HISTORY MIGRATION');
console.log('MODE: DRY RUN\n');

console.table(result.summary);

console.table(candidates.map(record => ({
  customer: record.customerId,
  effectiveDate: record.proposedEffectiveDate,
  product: record.productId,
  rate: record.ratePaise / 100,
  quantityMl: record.dailyQuantityMl,
  approved: record.approved
})));

console.log(
  '\nReport: rate-history-migration-preview.json'
);

console.log(
  'SUCCESS: No Firebase data modified.'
);
