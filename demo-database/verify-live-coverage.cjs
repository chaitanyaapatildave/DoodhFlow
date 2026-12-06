
const fs = require('node:fs');
const path = require('node:path');

const {
  initializeApp,
  applicationDefault
} = require('firebase-admin/app');

const {
  getFirestore
} = require('firebase-admin/firestore');

const BUSINESS_ID = 'demo_business_001';

const INPUT_FILE = path.join(
  __dirname,
  'historical-coverage-review.json'
);

const OUTPUT_FILE = path.join(
  __dirname,
  'live-coverage-verification.json'
);

function todayIST() {
  return new Date(
    Date.now() + 330 * 60 * 1000
  ).toISOString().slice(0, 10);
}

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

async function main() {
  if (!fs.existsSync(INPUT_FILE)) {
    throw new Error('Review report not found.');
  }

  const input = JSON.parse(
    fs.readFileSync(INPUT_FILE, 'utf8')
  );

  if (
    input.businessId !== BUSINESS_ID ||
    !Array.isArray(input.customers)
  ) {
    throw new Error('Invalid review report.');
  }

  initializeApp({
    credential: applicationDefault(),
    projectId: 'doodhflow'
  });

  const db = getFirestore();

  const business = db
    .collection('businesses')
    .doc(BUSINESS_ID);

  const businessSnapshot = await business.get();

  if (
    !businessSnapshot.exists ||
    businessSnapshot.data().isDemo !== true
  ) {
    throw new Error('Demo business verification failed.');
  }

  const today = todayIST();

  const [
    customerSnapshot,
    holidaySnapshot,
    deliverySnapshot
  ] = await Promise.all([
    business.collection('customers').get(),
    business.collection('holidays').get(),
    business.collection('deliveries').get()
  ]);

  const liveCustomers = new Map(
    customerSnapshot.docs.map(
      doc => [doc.id, doc.data()]
    )
  );

  const holidays = holidaySnapshot.docs.map(
    doc => ({
      id: doc.id,
      ...doc.data()
    })
  );

  const deliveries = new Map();

  for (const doc of deliverySnapshot.docs) {
    const data = doc.data();

    const key =
      `${data.customerId}_${data.date}`;

    if (!deliveries.has(key)) {
      deliveries.set(key, []);
    }

    deliveries.get(key).push({
      id: doc.id,
      ...data
    });
  }

  const report = {
    businessId: BUSINESS_ID,
    generatedAt: new Date().toISOString(),
    mode: 'LIVE_READ_ONLY',
    summary: {
      liveCustomers: customerSnapshot.size,
      reviewedCustomers: 0,
      totalMissingDates: 0,
      approvedHolidayDates: 0,
      existingDeliveredDates: 0,
      existingMissedDates: 0,
      pendingDeliveryDates: 0,
      unresolvedDates: 0,
      conflictingDates: 0,
      invalidDates: 0,
      customersWithRateHistory: 0,
      customersWithoutRateHistory: 0,
      approvedCoverageRecords: 0,
      databaseWrites: 0
    },
    customers: []
  };

  const processedCustomers = new Set();

  for (const customer of input.customers) {
    const customerId = customer.customerId;

    if (!isValidId(customerId)) {
      throw new Error('Invalid customer ID.');
    }

    if (processedCustomers.has(customerId)) {
      throw new Error('Duplicate customer ID.');
    }

    processedCustomers.add(customerId);

    if (!Array.isArray(customer.missingDates)) {
      throw new Error('Invalid missing dates list.');
    }

    const liveCustomer = liveCustomers.get(customerId);

    const customerReport = {
      customerId,
      customerExists: Boolean(liveCustomer),
      currentStatus: liveCustomer?.status ?? null,
      rateHistoryCount: 0,
      missingDateResults: []
    };

    report.summary.reviewedCustomers++;

    const historySnapshot = await business
      .collection('customers')
      .doc(customerId)
      .collection('rateHistory')
      .get();

    customerReport.rateHistoryCount =
      historySnapshot.size;

    if (historySnapshot.empty) {
      report.summary.customersWithoutRateHistory++;
    } else {
      report.summary.customersWithRateHistory++;
    }

    for (const date of new Set(customer.missingDates)) {
      report.summary.totalMissingDates++;

      const result = {
        date,
        classification: 'unresolved',
        holidayIds: [],
        deliveryIds: [],
        requiresReview: true
      };

      if (
        !liveCustomer ||
        liveCustomer.businessId !== BUSINESS_ID ||
        !isValidDate(date) ||
        date >= today ||
        !isValidDate(liveCustomer.deliveryStartDate) ||
        date < liveCustomer.deliveryStartDate
      ) {
        result.classification = 'invalid_date_or_customer';

        report.summary.invalidDates++;

        customerReport.missingDateResults.push(result);

        continue;
      }

      const matchingHolidays = holidays.filter(
        holiday =>
          holiday.customerId === customerId &&
          holiday.status === 'approved' &&
          isValidDate(holiday.startDate) &&
          isValidDate(holiday.endDate) &&
          holiday.startDate <= date &&
          holiday.endDate >= date
      );

      const matchingDeliveries =
        deliveries.get(`${customerId}_${date}`) ?? [];

      result.holidayIds = matchingHolidays.map(
        holiday => holiday.id
      );

      result.deliveryIds = matchingDeliveries.map(
        delivery => delivery.id
      );

      if (
        matchingDeliveries.length > 1 ||
        matchingHolidays.length > 1 ||
        (
          matchingHolidays.length > 0 &&
          matchingDeliveries.length > 0
        )
      ) {
        result.classification = 'conflicting_records';

        report.summary.conflictingDates++;
      } else if (matchingHolidays.length === 1) {
        result.classification = 'approved_holiday_found';

        report.summary.approvedHolidayDates++;
      } else if (matchingDeliveries.length === 1) {
        const delivery = matchingDeliveries[0];

        if (delivery.id !== `${customerId}_${date}`) {
          result.classification = 'conflicting_records';

          report.summary.conflictingDates++;
        } else if (
          delivery.status === 'delivered' &&
          Number.isInteger(delivery.deliveredQuantityMl) &&
          delivery.deliveredQuantityMl > 0 &&
          delivery.deliveredQuantityMl <= 100000 &&
          Number.isInteger(delivery.ratePaise) &&
          delivery.ratePaise > 0 &&
          delivery.ratePaise <= 100000
        ) {
          result.classification = 'delivered_record_found';

          report.summary.existingDeliveredDates++;
        } else if (
          delivery.status === 'missed' &&
          delivery.deliveredQuantityMl === 0
        ) {
          result.classification = 'missed_record_found';

          report.summary.existingMissedDates++;
        } else if (
          delivery.status === 'pending' &&
          delivery.deliveredQuantityMl === 0
        ) {
          result.classification = 'pending_delivery';

          report.summary.pendingDeliveryDates++;
        } else {
          result.classification = 'conflicting_records';

          report.summary.conflictingDates++;
        }
      } else {
        result.classification = 'no_live_evidence';

        report.summary.unresolvedDates++;
      }

      customerReport.missingDateResults.push(result);
    }

    report.customers.push(customerReport);
  }

  fs.writeFileSync(
    OUTPUT_FILE,
    JSON.stringify(report, null, 2),
    'utf8'
  );

  console.log('\nLIVE FIREBASE EVIDENCE VERIFICATION\n');

  console.table(report.summary);

  console.log('\nMISSING DATE CLASSIFICATION\n');

  console.table(
    report.customers.flatMap(
      customer => customer.missingDateResults.map(
        result => ({
          customerId: customer.customerId,
          date: result.date,
          result: result.classification
        })
      )
    )
  );

  console.log('\nReport generated:');
  console.log(OUTPUT_FILE);

  console.log('\nApproved coverage: 0');
  console.log('Firebase writes: 0');
}

main().catch(error => {
  console.error('\nVerification failed:');
  console.error(error.message);

  process.exitCode = 1;
});
