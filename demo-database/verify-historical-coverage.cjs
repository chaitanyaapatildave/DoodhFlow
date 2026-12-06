
const fs = require('node:fs');
const path = require('node:path');

const AUDIT_FILE = path.join(
  __dirname,
  'rate-history-audit.json'
);

const OUTPUT_FILE = path.join(
  __dirname,
  'historical-coverage-review.json'
);

function isValidDate(value) {
  if (
    typeof value !== 'string' ||
    !/^\d{4}-\d{2}-\d{2}$/.test(value)
  ) {
    return false;
  }

  const date = new Date(`${value}T00:00:00Z`);

  return (
    !Number.isNaN(date.getTime()) &&
    date.toISOString().slice(0, 10) === value
  );
}

function isValidId(value) {
  return (
    typeof value === 'string' &&
    /^[A-Za-z0-9_-]+$/.test(value)
  );
}

function isValidEvidence(record) {
  return (
    record &&
    isValidDate(record.date) &&
    isValidId(record.productId) &&
    isValidId(record.milkmanId) &&
    Number.isInteger(record.ratePaise) &&
    record.ratePaise > 0 &&
    record.ratePaise <= 100000 &&
    Number.isInteger(record.dailyQuantityMl) &&
    record.dailyQuantityMl > 0 &&
    record.dailyQuantityMl <= 100000
  );
}

function nextDate(value) {
  const date = new Date(`${value}T00:00:00Z`);

  date.setUTCDate(date.getUTCDate() + 1);

  return date.toISOString().slice(0, 10);
}

function settingsKey(record) {
  return JSON.stringify([
    record.productId,
    record.milkmanId,
    record.ratePaise,
    record.dailyQuantityMl
  ]);
}

function todayIST() {
  return new Date(
    Date.now() + 330 * 60 * 1000
  ).toISOString().slice(0, 10);
}

function main() {
  if (!fs.existsSync(AUDIT_FILE)) {
    throw new Error('Audit file not found.');
  }

  const audit = JSON.parse(
    fs.readFileSync(AUDIT_FILE, 'utf8')
  );

  if (!Array.isArray(audit.customers)) {
    throw new Error(
      'Invalid audit customer structure.'
    );
  }

  const today = todayIST();

  const report = {
    businessId: 'demo_business_001',
    generatedAt: new Date().toISOString(),
    mode: 'READ_ONLY_REVIEW',
    summary: {
      totalCustomers: audit.customers.length,
      customersWithEvidence: 0,
      customersWithoutEvidence: 0,
      customersRequiringReview: 0,
      observedDeliveryDates: 0,
      proposedCoverageRecords: 0,
      missingEvidenceDates: 0,
      invalidEvidenceRecords: 0,
      duplicateDates: 0,
      approvedCoverageRecords: 0,
      databaseWrites: 0
    },
    customers: []
  };

  const customerIds = new Set();

  for (const customer of audit.customers) {
    if (!isValidId(customer.customerId)) {
      throw new Error('Invalid customer ID.');
    }

    if (customerIds.has(customer.customerId)) {
      throw new Error('Duplicate customer ID.');
    }

    customerIds.add(customer.customerId);

    if (!Array.isArray(customer.evidence)) {
      throw new Error(
        `Missing evidence: ${customer.customerId}`
      );
    }

    const issues = [];
    const validRecords = [];
    const missingDates = [];
    const proposedCoverage = [];

    let invalidRecords = 0;
    let duplicateDates = 0;

    const startDate = customer.deliveryStartDate;

    if (!isValidDate(startDate)) {
      issues.push('Invalid customer start date.');
    }

    // VALIDATE HISTORICAL DELIVERY EVIDENCE

    for (const record of customer.evidence) {
      if (
        !isValidEvidence(record) ||
        !isValidId(record.deliveryId) ||
        record.deliveryId !==
          `${customer.customerId}_${record.date}` ||
        record.date >= today ||
        !isValidDate(startDate) ||
        record.date < startDate
      ) {
        invalidRecords++;
        continue;
      }

      validRecords.push(record);
    }

    validRecords.sort(
      (a, b) => a.date.localeCompare(b.date)
    );

    // GROUP RECORDS BY DELIVERY DATE

    const byDate = new Map();

    for (const record of validRecords) {
      if (!byDate.has(record.date)) {
        byDate.set(record.date, []);
      }

      byDate.get(record.date).push(record);
    }

    const uniqueRecords = [];

    for (const [date, records] of byDate) {
      if (records.length !== 1) {
        duplicateDates++;
        issues.push(`Duplicate evidence: ${date}`);
        continue;
      }

      uniqueRecords.push(records[0]);
    }

    // FIND GAPS BETWEEN OBSERVED DELIVERY DATES

    for (let i = 1; i < uniqueRecords.length; i++) {
      const previous = uniqueRecords[i - 1];
      const current = uniqueRecords[i];

      let date = nextDate(previous.date);

      while (date < current.date) {
        missingDates.push(date);

        if (missingDates.length > 36600) {
          throw new Error('Evidence range too large.');
        }

        date = nextDate(date);
      }
    }

    // BUILD CONTIGUOUS OBSERVED EVIDENCE GROUPS

    let group = null;

    for (const record of uniqueRecords) {
      const key = settingsKey(record);

      const canExtend =
        group !== null &&
        nextDate(group.endDate) === record.date &&
        group.settingsKey === key;

      if (canExtend) {
        group.endDate = record.date;

        group.evidenceDeliveryIds.push(
          record.deliveryId
        );
      } else {
        group = {
          customerId: customer.customerId,
          startDate: record.date,
          endDate: record.date,
          productId: record.productId,
          milkmanId: record.milkmanId,
          ratePaise: record.ratePaise,
          dailyQuantityMl: record.dailyQuantityMl,
          settingsKey: key,
          evidenceDeliveryIds: [
            record.deliveryId
          ],
          verificationStatus: 'review_required',
          customerStatus: 'unverified',
          approved: false,
          historyId: null,
          verificationSource: 'delivery_record_evidence'
        };

        proposedCoverage.push(group);
      }
    }

    if (invalidRecords > 0) {
      issues.push(
        `${invalidRecords} invalid evidence records.`
      );
    }

    if (missingDates.length > 0) {
      issues.push(
        `${missingDates.length} dates lack evidence.`
      );
    }

    if (uniqueRecords.length === 0) {
      issues.push('No usable historical evidence.');
    }

    if (uniqueRecords.length > 0) {
      report.summary.customersWithEvidence++;
    } else {
      report.summary.customersWithoutEvidence++;
    }

    // ALL CANDIDATES REQUIRE INDEPENDENT REVIEW

    report.summary.customersRequiringReview++;

    report.summary.observedDeliveryDates +=
      uniqueRecords.length;

    report.summary.proposedCoverageRecords +=
      proposedCoverage.length;

    report.summary.missingEvidenceDates +=
      missingDates.length;

    report.summary.invalidEvidenceRecords +=
      invalidRecords;

    report.summary.duplicateDates +=
      duplicateDates;

    report.customers.push({
      customerId: customer.customerId,
      customerName: customer.customerName,
      observedDeliveryDates: uniqueRecords.length,
      missingDates,
      invalidRecords,
      duplicateDates,
      issues,
      reviewStatus: 'review_required',
      proposedCoverage: proposedCoverage.map(
        ({ settingsKey, ...record }) => record
      )
    });
  }

  fs.writeFileSync(
    OUTPUT_FILE,
    JSON.stringify(report, null, 2),
    'utf8'
  );

  console.log('\nHISTORICAL COVERAGE REVIEW\n');

  console.table(report.summary);

  console.log('\nReview report generated:');
  console.log(OUTPUT_FILE);

  console.log('\nApproved records: 0');
  console.log('Firebase database writes: 0');
  console.log('Independent verification required.');
}

try {
  main();
} catch (error) {
  console.error('Verification failed:');
  console.error(error.message);
  process.exitCode = 1;
}
