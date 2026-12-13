// Firestore security rules tests: business settings, delivery routes,
// customer notifications and new-dairy sign-up.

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

let env;
const as = (uid) => env.authenticatedContext(uid, { email_verified: true }).firestore();
const owner = () => as('owner-uid');
const c1 = () => as('c1-uid');
const mk = () => as('mk1-uid');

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
    const link = async (uid, userId, role) => {
      await db.doc(`${B}/users/${userId}`).set({
        businessId: 'demo_business_001', isDemo: true, authUid: uid,
        authLinked: true, status: 'active', role,
      });
      await db.doc(`${B}/members/${uid}`).set({
        businessId: 'demo_business_001', userId, role, status: 'active',
      });
    };
    await db.doc(B).set({ businessName: 'Shree Milk Dairy', currency: 'INR' });
    await link('owner-uid', 'demo_owner', 'owner');
    await link('mk1-uid', 'milkman_1', 'milkman');
    await link('c1-uid', 'customer_001', 'customer');
    await link('c2-uid', 'customer_002', 'customer');
    await db.doc(`${B}/milkmen/milkman_1`).set({ name: 'M1', status: 'active' });
    await db.doc(`${B}/customers/customer_001`).set({ name: 'A', milkmanId: 'milkman_1' });
    await db.doc(`${B}/notifications/n1`).set({
      businessId: 'demo_business_001', customerId: 'customer_001',
      type: 'payment', args: { amount: 'Rs. 10.00' }, read: false, createdAt: new Date(),
    });
  });
});

describe('business settings', () => {
  const update = (over = {}) => ({
    businessName: 'New Name', phone: '9876543210', address: 'Pune',
    billNote: 'Thanks', updatedAt: ts(), ...over,
  });

  test('owner can edit the profile', async () => {
    await assertSucceeds(owner().doc(B).update(update()));
  });

  test('others cannot; bad values rejected', async () => {
    await assertFails(mk().doc(B).update(update()));
    await assertFails(c1().doc(B).update(update()));
    await assertFails(owner().doc(B).update(update({ phone: '12' })));
    await assertFails(owner().doc(B).update(update({ currency: 'USD' })));
  });
});

describe('delivery routes', () => {
  const route = (over = {}) => ({
    businessId: 'demo_business_001', milkmanId: 'milkman_1',
    customerIds: ['customer_001'], updatedAt: ts(), ...over,
  });

  test('owner saves; milkman reads own route only', async () => {
    await assertSucceeds(owner().doc(`${B}/routes/milkman_1`).set(route()));
    await assertSucceeds(mk().doc(`${B}/routes/milkman_1`).get());
    await assertFails(mk().doc(`${B}/routes/milkman_1`).set(route()));
  });

  test('route must match an existing milkman', async () => {
    await assertFails(owner().doc(`${B}/routes/milkman_9`).set(route({ milkmanId: 'milkman_9' })));
    await assertFails(owner().doc(`${B}/routes/milkman_1`).set(route({ milkmanId: 'milkman_2' })));
  });
});

describe('notifications', () => {
  const note = (over = {}) => ({
    businessId: 'demo_business_001', customerId: 'customer_001', type: 'invoice',
    args: { period: '2026-11', amount: 'Rs. 1.00' }, read: false, createdAt: ts(), ...over,
  });

  test('owner sends; customer reads and marks own as read', async () => {
    await assertSucceeds(owner().collection(`${B}/notifications`).add(note()));
    await assertSucceeds(c1().collection(`${B}/notifications`)
      .where('customerId', '==', 'customer_001').get());
    await assertSucceeds(c1().doc(`${B}/notifications/n1`).update({ read: true }));
  });

  test('others cannot send, read or edit', async () => {
    await assertFails(c1().collection(`${B}/notifications`).add(note()));
    await assertFails(mk().collection(`${B}/notifications`).add(note()));
    await assertFails(as('c2-uid').doc(`${B}/notifications/n1`).get());
    await assertFails(as('c2-uid').doc(`${B}/notifications/n1`).update({ read: true }));
    await assertFails(c1().doc(`${B}/notifications/n1`).update({ type: 'invoice' }));
    await assertFails(owner().collection(`${B}/notifications`).add(note({ type: 'spam' })));
  });
});

describe('new dairy sign-up', () => {
  function signUp(uid, bid, { businessOwner = uid } = {}) {
    const db = as(uid);
    const batch = db.batch();
    const bRef = db.doc(`businesses/${bid}`);
    batch.set(bRef, {
      businessName: 'Ganesh Dairy', phone: '9000000000', address: '', billNote: '',
      currency: 'INR', timezone: 'Asia/Kolkata', ownerUid: businessOwner, createdAt: ts(),
    });
    batch.set(db.doc(`businesses/${bid}/users/${uid}`), {
      businessId: bid, authUid: uid, name: 'Ganesh', phone: '9000000000', role: 'owner',
      status: 'active', authLinked: true, isDemo: false, createdAt: ts(),
    });
    batch.set(db.doc(`businesses/${bid}/members/${uid}`), {
      businessId: bid, userId: uid, role: 'owner', status: 'active',
    });
    batch.set(db.doc(`userBusinesses/${uid}`), { businessId: bid });
    return batch.commit();
  }

  test('a new login creates its dairy and becomes owner', async () => {
    await assertSucceeds(signUp('new-uid', 'biz_new'));
    await assertSucceeds(as('new-uid').doc('businesses/biz_new').get());
    await assertSucceeds(as('new-uid').doc('userBusinesses/new-uid').get());
    // Owner of the new dairy cannot read the other dairy.
    await assertFails(as('new-uid').doc(`${B}/customers/customer_001`).get());
  });

  test('cannot take over an existing dairy', async () => {
    await assertFails(signUp('new-uid', 'demo_business_001'));
  });

  test('only one dairy per login, and not for someone else', async () => {
    await assertSucceeds(signUp('new-uid', 'biz_a'));
    await assertFails(signUp('new-uid', 'biz_b'));
    await assertFails(signUp('x-uid', 'biz_c', { businessOwner: 'someone-else' }));
  });

  test('cannot read another login\'s dairy index', async () => {
    await assertSucceeds(signUp('new-uid', 'biz_a'));
    await assertFails(as('x-uid').doc('userBusinesses/new-uid').get());
  });
});
