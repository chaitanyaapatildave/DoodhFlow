
const {
  initializeApp,
  applicationDefault
} = require('firebase-admin/app');

const {
  getFirestore,
  FieldValue
} = require('firebase-admin/firestore');

const fs = require('node:fs');

const PROJECT_ID = 'doodhflow';
const BUSINESS_ID = 'demo_business_001';

const APPLY = process.argv.includes('--apply');

initializeApp({
  credential: applicationDefault(),
  projectId: PROJECT_ID
});

const db = getFirestore();

function todayIST() {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Kolkata',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  }).formatToParts(new Date());

  const values = Object.fromEntries(
    parts.map(p => [p.type, p.value])
  );

  return `${values.year}-${values.month}-${values.day}`;
}

function validNumber(value) {
  return Number.isInteger(value)
    && value > 0
    && value <= 100000;
}

function validId(value) {
  return typeof value === 'string'
    && /^[A-Za-z0-9_-]+$/.test(value);
}

async function main() {

  const audit = JSON.parse(
    fs.readFileSync('rate-history-audit.json', 'utf8')
  );

  if (
    audit.projectId !== PROJECT_ID ||
    audit.businessId !== BUSINESS_ID
  ) {
    throw new Error('Invalid audit project.');
  }

  const business = db
    .collection('businesses')
    .doc(BUSINESS_ID);

  const businessSnapshot = await business.get();

  if (
    !businessSnapshot.exists ||
    businessSnapshot.data().isDemo !== true
  ) {
    throw new Error('Demo business not verified.');
  }

  const customers = await business
    .collection('customers')
    .get();

  const effectiveDate = todayIST();

  const auditMap = new Map(
    audit.customers.map(c => [c.customerId, c])
  );

  const candidates = [];
  const skipped = [];

  for (const doc of customers.docs) {

    const data = doc.data();

    const previous = auditMap.get(doc.id);

    if (
      !previous ||
      previous.issues.length !== 0 ||
      previous.currentMatchesLatestEvidence !== true ||
      data.status !== 'active' ||
      data.businessId !== BUSINESS_ID ||
      !validId(data.productId) ||
      !validId(data.milkmanId) ||
      !validNumber(data.ratePaise) ||
      !validNumber(data.dailyQuantityMl) ||
      data.productId !== previous.currentProductId ||
      data.ratePaise !== previous.currentRatePaise ||
      data.dailyQuantityMl !== previous.currentQuantityMl ||
      data.milkmanId !== previous.currentMilkmanId
    ) {
      skipped.push({
        customerId: doc.id,
        reason: 'Customer settings require review'
      });

      continue;
    }

    const history = await doc.ref
      .collection('rateHistory')
      .limit(1)
      .get();

    if (!history.empty) {
      skipped.push({
        customerId: doc.id,
        reason: 'Rate history already exists'
      });

      continue;
    }

    candidates.push({
      customerId: doc.id,
      businessId: BUSINESS_ID,
      productId: data.productId,
      milkmanId: data.milkmanId,
      ratePaise: data.ratePaise,
      dailyQuantityMl: data.dailyQuantityMl,
      effectiveDate,
      source: 'current_customer_baseline'
    });
  }

  console.log('\nCUSTOMER RATE HISTORY MIGRATION');
  console.log('MODE:', APPLY ? 'APPLY' : 'DRY RUN');

  console.table(candidates.map(c => ({
    customer: c.customerId,
    date: c.effectiveDate,
    product: c.productId,
    rate: c.ratePaise / 100
  })));

  console.table(skipped);

  let created = 0;

  if (APPLY) {

    for (const candidate of candidates) {

      const customerRef = business
        .collection('customers')
        .doc(candidate.customerId);

      const historyRef = customerRef
        .collection('rateHistory')
        .doc(effectiveDate);

      await db.runTransaction(async tx => {

        const businessDoc = await tx.get(business);

        const customerDoc = await tx.get(customerRef);

        const existing = await tx.get(
          customerRef.collection('rateHistory').limit(1)
        );

        const data = customerDoc.data();

        if (
          businessDoc.data()?.isDemo !== true ||
          !data ||
          data.businessId !== BUSINESS_ID ||
          data.status !== 'active' ||
          !existing.empty ||
          todayIST() !== effectiveDate ||
          data.productId !== candidate.productId ||
          data.milkmanId !== candidate.milkmanId ||
          data.ratePaise !== candidate.ratePaise ||
          data.dailyQuantityMl !== candidate.dailyQuantityMl
        ) {
          throw new Error(
            `Settings changed: ${candidate.customerId}`
          );
        }

        tx.create(historyRef, {
          ...candidate,
          isDemo: true,
          createdAt: FieldValue.serverTimestamp()
        });
      });

      created++;
    }
  }

  console.table({
    totalCustomers: customers.size,
    proposedBaselines: candidates.length,
    skippedCustomers: skipped.length,
    databaseWrites: created
  });

  console.log(
    APPLY
      ? 'MIGRATION FINISHED'
      : 'DRY RUN: No Firebase data modified.'
  );
}

main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
