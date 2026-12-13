// Firestore security rules tests: changing a customer's rate today,
// or from tomorrow once today's delivery is recorded.

import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';

const B = 'businesses/demo_business_001';
const ts = () => firebase.firestore.FieldValue.serverTimestamp();

const pad = (n) => String(n).padStart(2, '0');
const istDay = (offsetDays) => {
  const d = new Date(Date.now() + 330 * 60 * 1000 + offsetDays * 86400000);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
};
const TODAY = istDay(0);
const TOMORROW = istDay(1);

let env;

const owner = () => env.authenticatedContext('owner-uid', { email_verified: true }).firestore();

const CUSTOMER = {
  name: 'Rahul Patil',
  phone: '9876543210',
  address: 'Addr 1',
  area: 'Area 1',
  productId: 'cow',
  milkmanId: 'milkman_1',
  status: 'active',
  language: 'en',
  deliveryStartDate: '2026-01-01',
  dailyQuantityMl: 1000,
  ratePaise: 6000,
  businessId: 'demo_business_001',
};

/** Customer update + rate history entry, as CustomerService does. */
function changeRate(ratePaise, effectiveDate) {
  const db = owner();
  const batch = db.batch();
  batch.update(db.doc(`${B}/customers/customer_001`), { ratePaise, updatedAt: ts() });
  batch.set(db.doc(`${B}/customers/customer_001/rateHistory/${effectiveDate}`), {
    businessId: 'demo_business_001',
    customerId: 'customer_001',
    productId: 'cow',
    milkmanId: 'milkman_1',
    dailyQuantityMl: 1000,
    ratePaise,
    effectiveDate,
    source: 'customer_settings_update',
    isDemo: true,
    createdAt: ts(),
  });
  return batch.commit();
}

async function recordTodayDelivery() {
  await env.withSecurityRulesDisabled((ctx) =>
    ctx.firestore().doc(`${B}/deliveries/customer_001_${TODAY}`).set({
      customerId: 'customer_001', milkmanId: 'milkman_1', productId: 'cow',
      date: TODAY, status: 'delivered', deliveredQuantityMl: 1000,
      scheduledQuantityMl: 1000, ratePaise: 6000,
    }),
  );
}

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-doodhflow',
    firestore: {
      host: '127.0.0.1',
      port: 8085,
      rules: readFileSync('../doodhflow_secure_firestore.rules', 'utf8'),
    },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc(`${B}/users/demo_owner`).set({
      businessId: 'demo_business_001', isDemo: true, authUid: 'owner-uid',
      authLinked: true, status: 'active', role: 'owner',
    });
    await db.doc(`${B}/members/owner-uid`).set({
      businessId: 'demo_business_001', userId: 'demo_owner', role: 'owner', status: 'active',
    });
    await db.doc(`${B}/products/cow`).set({ name: 'Cow Milk', unit: 'litre', ratePaise: 6000 });
    await db.doc(`${B}/milkmen/milkman_1`).set({ name: 'M1', status: 'active' });
    await db.doc(`${B}/customers/customer_001`).set(CUSTOMER);
  });
});

describe('customer rate change', () => {
  test('before today\'s delivery: applies from today', async () => {
    await assertSucceeds(changeRate(6500, TODAY));
  });

  test('before today\'s delivery: cannot be pushed to tomorrow', async () => {
    await assertFails(changeRate(6500, TOMORROW));
  });

  test('after today\'s delivery: cannot apply today', async () => {
    await recordTodayDelivery();
    await assertFails(changeRate(6500, TODAY));
  });

  test('after today\'s delivery: applies from tomorrow', async () => {
    await recordTodayDelivery();
    await assertSucceeds(changeRate(6500, TOMORROW));
  });

  test('only one change per effective date', async () => {
    await recordTodayDelivery();
    await changeRate(6500, TOMORROW);
    await assertFails(changeRate(7000, TOMORROW));
  });

  test('any other date is rejected', async () => {
    await recordTodayDelivery();
    await assertFails(changeRate(6500, istDay(2)));
  });
});
