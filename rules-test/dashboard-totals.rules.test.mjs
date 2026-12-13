// The owner dashboard asks Firestore for counts and sums instead of
// downloading every document. These tests check the rules allow exactly
// the queries the app sends, for the owner only.

import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import assert from 'node:assert/strict';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import 'firebase/compat/firestore';
import {
  collection,
  count,
  getAggregateFromServer,
  getCountFromServer,
  query,
  sum,
  where,
} from 'firebase/firestore';

const BID = 'demo_business_001';
const B = `businesses/${BID}`;
let env;

const ctx = (uid) =>
  env.authenticatedContext(uid, { email_verified: true }).firestore()._delegate;
const col = (db, name) => collection(db, `${B}/${name}`);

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
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    const user = (authUid, role) => ({
      businessId: BID, isDemo: true, authUid, authLinked: true,
      status: 'active', role,
    });
    const member = (userId, role) => ({
      businessId: BID, userId, role, status: 'active',
    });
    await db.doc(B).set({ businessName: 'Demo', ownerUid: 'owner-uid' });
    await db.doc(`${B}/users/demo_owner`).set(user('owner-uid', 'owner'));
    await db.doc(`${B}/members/owner-uid`).set(member('demo_owner', 'owner'));
    await db.doc(`${B}/users/milkman_1`).set(user('milkman-uid', 'milkman'));
    await db.doc(`${B}/members/milkman-uid`).set(member('milkman_1', 'milkman'));
    await db.doc(`${B}/customers/c1`).set({ status: 'active', milkmanId: 'milkman_1' });
    await db.doc(`${B}/customers/c2`).set({ status: 'archived', milkmanId: 'milkman_1' });
    const del = (id, customerId, ml) => db.doc(`${B}/deliveries/${id}`).set({
      customerId, milkmanId: 'milkman_1', status: 'delivered',
      deliveredQuantityMl: ml, date: '2026-03-01',
    });
    await del('d1', 'c1', 1000);
    await del('d2', 'c1', 500);
    await del('d3', 'c2', 250);
    await db.doc(`${B}/invoices/c1_2026-03`).set({
      customerId: 'c1', totalPaise: 9000, paidPaise: 4000, outstandingPaise: 5000,
    });
  });
});

test('the owner gets the dashboard totals from the server', async () => {
  const db = ctx('owner-uid');
  const deliveries = col(db, 'deliveries');
  const delivered = query(deliveries, where('status', '==', 'delivered'));

  const customers = await assertSucceeds(getCountFromServer(col(db, 'customers')));
  assert.equal(customers.data().count, 2);
  await assertSucceeds(getCountFromServer(
    query(col(db, 'customers'), where('status', '==', 'active'))));
  await assertSucceeds(getCountFromServer(col(db, 'milkmen')));

  const all = await assertSucceeds(getCountFromServer(deliveries));
  assert.equal(all.data().count, 3);
  const ml = await assertSucceeds(getAggregateFromServer(delivered,
    { ml: sum('deliveredQuantityMl') }));
  assert.equal(ml.data().ml, 1750);

  // Archived customers' deliveries, subtracted by the app.
  const arch = await assertSucceeds(getCountFromServer(
    query(deliveries, where('customerId', 'in', ['c2']))));
  assert.equal(arch.data().count, 1);
  await assertSucceeds(getAggregateFromServer(
    query(delivered, where('customerId', 'in', ['c2'])),
    { ml: sum('deliveredQuantityMl') }));

  const inv = await assertSucceeds(getAggregateFromServer(col(db, 'invoices'), {
    n: count(), billed: sum('totalPaise'), paid: sum('paidPaise'),
    due: sum('outstandingPaise'),
  }));
  assert.deepEqual(inv.data(), { n: 1, billed: 9000, paid: 4000, due: 5000 });
});

test('a milkman cannot total the whole dairy', async () => {
  const db = ctx('milkman-uid');
  await assertFails(getCountFromServer(col(db, 'customers')));
  await assertFails(getAggregateFromServer(col(db, 'invoices'),
    { billed: sum('totalPaise') }));
});

test('a stranger cannot total anything', async () => {
  const db = ctx('stranger-uid');
  await assertFails(getCountFromServer(col(db, 'deliveries')));
});
