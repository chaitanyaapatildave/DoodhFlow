// Firestore security rules tests for role lookup (members index),
// milkman delivery marking and read-only customer access.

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

const ist = new Date(Date.now() + 330 * 60 * 1000);
const pad = (n) => String(n).padStart(2, '0');
const TODAY = `${ist.getUTCFullYear()}-${pad(ist.getUTCMonth() + 1)}-${pad(ist.getUTCDate())}`;
const yest = new Date(ist.getTime() - 24 * 3600 * 1000);
const YESTERDAY = `${yest.getUTCFullYear()}-${pad(yest.getUTCMonth() + 1)}-${pad(yest.getUTCDate())}`;

let env;

const as = (uid) => env.authenticatedContext(uid, { email_verified: true }).firestore();
const owner = () => as('owner-uid');
const mk1 = () => as('mk1-uid');
const c1 = () => as('c1-uid');

function deliveryFor(customerId, milkmanId, date = TODAY) {
  return {
    customerId,
    milkmanId,
    productId: 'cow',
    date,
    scheduledQuantityMl: 1000,
    deliveredQuantityMl: 1000,
    ratePaise: 6000,
    status: 'delivered',
    createdAt: ts(),
  };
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

    const link = async (uid, userId, role, memberStatus = 'active') => {
      await db.doc(`${B}/users/${userId}`).set({
        businessId: 'demo_business_001',
        isDemo: true,
        authUid: uid,
        authLinked: true,
        status: 'active',
        role,
      });
      await db.doc(`${B}/members/${uid}`).set({
        businessId: 'demo_business_001',
        userId,
        role,
        status: memberStatus,
      });
    };

    await db.doc(B).set({ businessName: 'Demo', isDemo: true });
    await link('owner-uid', 'demo_owner', 'owner');
    await link('mk1-uid', 'milkman_1', 'milkman');
    await link('mk2-uid', 'milkman_2', 'milkman');
    await link('c1-uid', 'customer_001', 'customer');
    await link('c2-uid', 'customer_002', 'customer');
    await link('off-uid', 'milkman_3', 'milkman', 'inactive');

    const customer = (milkmanId) => ({
      name: 'Test',
      status: 'active',
      productId: 'cow',
      milkmanId,
      dailyQuantityMl: 1000,
      ratePaise: 6000,
      deliveryStartDate: '2026-01-01',
    });
    await db.doc(`${B}/customers/customer_001`).set(customer('milkman_1'));
    await db.doc(`${B}/customers/customer_002`).set(customer('milkman_2'));

    await db.doc(`${B}/holidays/h1`).set({ customerId: 'customer_001', status: 'approved', startDate: TODAY, endDate: TODAY });
    await db.doc(`${B}/holidays/h2`).set({ customerId: 'customer_002', status: 'approved', startDate: TODAY, endDate: TODAY });

    await db.doc(`${B}/invoices/customer_001_2026-03`).set({ customerId: 'customer_001', status: 'finalized' });
    await db.doc(`${B}/invoices/customer_002_2026-03`).set({ customerId: 'customer_002', status: 'finalized' });
    await db.doc(`${B}/payments/p1`).set({ customerId: 'customer_001', invoiceId: 'customer_001_2026-03' });
  });
});

describe('member lookup', () => {
  test('a login can read only its own member entry', async () => {
    await assertSucceeds(mk1().doc(`${B}/members/mk1-uid`).get());
    await assertFails(mk1().doc(`${B}/members/c1-uid`).get());
  });

  test('a login without a member entry gets nothing', async () => {
    await assertFails(as('stranger').doc(`${B}/customers/customer_001`).get());
    await assertFails(as('stranger').doc(B).get());
  });

  test('an inactive member is locked out', async () => {
    await assertFails(as('off-uid').doc(B).get());
  });

  test('owner keeps full read access', async () => {
    await assertSucceeds(owner().collection(`${B}/customers`).get());
    await assertSucceeds(owner().collection(`${B}/invoices`).get());
  });
});

describe('customer (read-only)', () => {
  test('reads own profile and user record, not someone else\'s', async () => {
    await assertSucceeds(c1().doc(`${B}/customers/customer_001`).get());
    await assertSucceeds(c1().doc(`${B}/users/customer_001`).get());
    await assertFails(c1().doc(`${B}/customers/customer_002`).get());
    await assertFails(c1().doc(`${B}/users/customer_002`).get());
  });

  test('can list own invoices, payments and holidays only', async () => {
    await assertSucceeds(c1().collection(`${B}/invoices`).where('customerId', '==', 'customer_001').get());
    await assertSucceeds(c1().collection(`${B}/payments`).where('customerId', '==', 'customer_001').get());
    await assertSucceeds(c1().collection(`${B}/holidays`).where('customerId', '==', 'customer_001').get());
    await assertSucceeds(c1().collection(`${B}/deliveries`).where('customerId', '==', 'customer_001').get());

    await assertFails(c1().collection(`${B}/invoices`).where('customerId', '==', 'customer_002').get());
    await assertFails(c1().collection(`${B}/invoices`).get());
  });

  test('cannot write deliveries or payments', async () => {
    await assertFails(c1().doc(`${B}/deliveries/customer_001_${TODAY}`).set(deliveryFor('customer_001', 'milkman_1')));
    await assertFails(c1().doc(`${B}/payments/p9`).set({ customerId: 'customer_001' }));
  });
});

describe('milkman', () => {
  test('lists only assigned customers', async () => {
    await assertSucceeds(mk1().collection(`${B}/customers`).where('milkmanId', '==', 'milkman_1').get());
    await assertFails(mk1().collection(`${B}/customers`).where('milkmanId', '==', 'milkman_2').get());
    await assertFails(mk1().collection(`${B}/customers`).get());
  });

  test('reads holidays of assigned customers only', async () => {
    await assertSucceeds(mk1().collection(`${B}/holidays`).where('customerId', '==', 'customer_001').get());
    await assertFails(mk1().collection(`${B}/holidays`).where('customerId', '==', 'customer_002').get());
  });

  test('cannot read invoices or payments', async () => {
    await assertFails(mk1().doc(`${B}/invoices/customer_001_2026-03`).get());
    await assertFails(mk1().doc(`${B}/payments/p1`).get());
  });

  test('can check a delivery that does not exist yet', async () => {
    await assertSucceeds(mk1().doc(`${B}/deliveries/customer_001_${TODAY}`).get());
  });

  test('marks today\'s delivery for an assigned customer', async () => {
    await assertSucceeds(
      mk1().doc(`${B}/deliveries/customer_001_${TODAY}`).set(deliveryFor('customer_001', 'milkman_1')),
    );
    await assertSucceeds(
      mk1().collection(`${B}/deliveries`).where('milkmanId', '==', 'milkman_1').where('date', '==', TODAY).get(),
    );
  });

  test('cannot mark another milkman\'s customer', async () => {
    await assertFails(
      mk1().doc(`${B}/deliveries/customer_002_${TODAY}`).set(deliveryFor('customer_002', 'milkman_2')),
    );
    await assertFails(
      mk1().doc(`${B}/deliveries/customer_002_${TODAY}`).set(deliveryFor('customer_002', 'milkman_1')),
    );
  });

  test('cannot mark a past day', async () => {
    await assertFails(
      mk1().doc(`${B}/deliveries/customer_001_${YESTERDAY}`).set(deliveryFor('customer_001', 'milkman_1', YESTERDAY)),
    );
  });

  test('can undo and redo today\'s delivery', async () => {
    const ref = () => mk1().doc(`${B}/deliveries/customer_001_${TODAY}`);
    await ref().set(deliveryFor('customer_001', 'milkman_1'));

    await assertSucceeds(ref().update({ deliveredQuantityMl: 0, status: 'pending', updatedAt: ts() }));
    await assertSucceeds(ref().update({ deliveredQuantityMl: 1500, status: 'delivered', updatedAt: ts() }));
  });

  test('cannot change another milkman\'s delivery', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`${B}/deliveries/customer_002_${TODAY}`)
        .set({ ...deliveryFor('customer_002', 'milkman_2'), createdAt: new Date() });
    });

    await assertFails(mk1().doc(`${B}/deliveries/customer_002_${TODAY}`).get());
    await assertFails(
      mk1().doc(`${B}/deliveries/customer_002_${TODAY}`).update({ deliveredQuantityMl: 0, status: 'pending', updatedAt: ts() }),
    );
  });

  test('inactive milkman cannot mark deliveries', async () => {
    await assertFails(
      as('off-uid').doc(`${B}/deliveries/customer_001_${TODAY}`).set(deliveryFor('customer_001', 'milkman_1')),
    );
  });
});
