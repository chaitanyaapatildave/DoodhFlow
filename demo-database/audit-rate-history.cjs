
const {
  initializeApp,
  applicationDefault
} = require('firebase-admin/app');

const {
  getFirestore
} = require('firebase-admin/firestore');

const fs = require('node:fs');

const PROJECT_ID = 'doodhflow';
const BUSINESS_ID = 'demo_business_001';

initializeApp({
  credential: applicationDefault(),
  projectId: PROJECT_ID
});

const db = getFirestore();

function validDate(value) {
  if (
    typeof value !== 'string' ||
    !/^\d{4}-\d{2}-\d{2}$/.test(value)
  ) {
    return false;
  }

  const date = new Date(value + 'T00:00:00Z');

  return !Number.isNaN(date.getTime()) &&
    date.toISOString().slice(0, 10) === value;
}

function validPositive(value) {
  return Number.isInteger(value) &&
    value > 0 &&
    value <= 100000;
}

async function main() {
  const business = db
    .collection('businesses')
    .doc(BUSINESS_ID);

  const businessDoc = await business.get();

  if (
    !businessDoc.exists ||
    businessDoc.data().isDemo !== true
  ) {
    throw new Error('Demo business not verified.');
  }

  const customers = await business
    .collection('customers')
    .get();

  const deliveries = await business
    .collection('deliveries')
    .get();

  const grouped = new Map();

  for (const doc of deliveries.docs) {
    const data = doc.data();

    if (!grouped.has(data.customerId)) {
      grouped.set(data.customerId, []);
    }

    grouped.get(data.customerId).push({
      ...data,
      id: doc.id
    });
  }

  const report = [];

  for (const doc of customers.docs) {
    const customer = doc.data();

    const records = grouped.get(doc.id) || [];

    const issues = [];
    const evidence = [];

    const seenDates = new Set();

    if (!validDate(customer.deliveryStartDate)) {
      issues.push('Invalid customer start date');
    }

    if (!validPositive(customer.ratePaise)) {
      issues.push('Invalid current customer rate');
    }

    for (const record of records) {
      if (
        !validDate(record.date) ||
        record.date < customer.deliveryStartDate
      ) {
        issues.push(`Invalid delivery date: ${record.id}`);
        continue;
      }

      if (seenDates.has(record.date)) {
        issues.push(`Duplicate date: ${record.date}`);
      }

      seenDates.add(record.date);

      if (record.status !== 'delivered') {
        continue;
      }

      if (
        !validPositive(record.ratePaise) ||
        !validPositive(record.scheduledQuantityMl) ||
        !validPositive(record.deliveredQuantityMl) ||
        typeof record.productId !== 'string' ||
        typeof record.milkmanId !== 'string'
      ) {
        issues.push(`Invalid record: ${record.id}`);
        continue;
      }

      evidence.push({
        deliveryId: record.id,
        date: record.date,
        productId: record.productId,
        ratePaise: record.ratePaise,
        dailyQuantityMl: record.scheduledQuantityMl,
        milkmanId: record.milkmanId
      });
    }

    evidence.sort(
      (a, b) => a.date.localeCompare(b.date)
    );

    const signatures = new Set(
      evidence.map(record => JSON.stringify([
        record.productId,
        record.ratePaise,
        record.dailyQuantityMl,
        record.milkmanId
      ]))
    );

    let reviewStatus;

    if (issues.length > 0) {
      reviewStatus = 'INVALID_RECORDS';
    } else if (evidence.length === 0) {
      reviewStatus = 'NO_HISTORICAL_EVIDENCE';
    } else if (signatures.size > 1) {
      reviewStatus = 'MULTIPLE_HISTORICAL_SETTINGS';
    } else {
      reviewStatus = 'CONSISTENT_EVIDENCE_REVIEW_REQUIRED';
    }

    const currentMatchesLatestEvidence =
      evidence.length > 0 &&
      evidence.at(-1).productId === customer.productId &&
      evidence.at(-1).ratePaise === customer.ratePaise &&
      evidence.at(-1).dailyQuantityMl === customer.dailyQuantityMl &&
      evidence.at(-1).milkmanId === customer.milkmanId;

    report.push({
      customerId: doc.id,
      customerName: customer.name,
      deliveryStartDate: customer.deliveryStartDate,
      currentProductId: customer.productId,
      currentRatePaise: customer.ratePaise,
      currentQuantityMl: customer.dailyQuantityMl,
      currentMilkmanId: customer.milkmanId,
      totalDeliveryRecords: records.length,
      validHistoricalRecords: evidence.length,
      distinctHistoricalSettings: signatures.size,
      currentMatchesLatestEvidence,
      reviewStatus,
      issues,
      evidence
    });
  }

  const summary = {
    customers: customers.size,
    deliveryRecords: deliveries.size,
    consistentEvidence: report.filter(
      r => r.reviewStatus ===
        'CONSISTENT_EVIDENCE_REVIEW_REQUIRED'
    ).length,
    multipleHistoricalSettings: report.filter(
      r => r.reviewStatus ===
        'MULTIPLE_HISTORICAL_SETTINGS'
    ).length,
    noHistoricalEvidence: report.filter(
      r => r.reviewStatus ===
        'NO_HISTORICAL_EVIDENCE'
    ).length,
    invalidRecords: report.filter(
      r => r.reviewStatus === 'INVALID_RECORDS'
    ).length
  };

  fs.writeFileSync(
    'rate-history-audit.json',
    JSON.stringify({
      projectId: PROJECT_ID,
      businessId: BUSINESS_ID,
      generatedAt: new Date().toISOString(),
      summary,
      customers: report
    }, null, 2)
  );

  console.log('\nRATE HISTORY MIGRATION AUDIT\n');
  console.table(summary);

  console.table(report.map(r => ({
    customer: r.customerId,
    records: r.validHistoricalRecords,
    settings: r.distinctHistoricalSettings,
    status: r.reviewStatus
  })));

  console.log('\nReport: rate-history-audit.json');
  console.log('READ ONLY: No Firebase data modified.');
}

main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
