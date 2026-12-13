// Firestore security rules tests: customer requests.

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
const as = (uid) => env.authenticatedContext(uid, { email_verified: true }).firestore();
const owner = () => as('owner-uid');
const c1 = () => as('c1-uid');
const c2 = () => as('c2-uid');
const mk = () => as('mk1-uid');

function req(overrides = {}) {
  return {
    businessId: 'demo_business_001',
    customerId: 'customer_001',
    type: 'holiday',
    startDate: TOMORROW,
    endDate: istDay(3),
    quantityMl: 0,
    message: '',
    status: 'pending',
    ownerNote: '',
    createdAt: ts(),
    ...overrides,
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
    const link = async (uid, userId, role) => {
      await db.doc(`${B}/users/${userId}`).set({
        businessId: 'demo_business_001', isDemo: true, authUid: uid,
        authLinked: true, status: 'active', role,
      });
      await db.doc(`${B}/members/${uid}`).set({
        businessId: 'demo_business_001', userId, role, status: 'active',
      });
    };
    await link('owner-uid', 'demo_owner', 'owner');
    await link('mk1-uid', 'milkman_1', 'milkman');
    await link('c1-uid', 'customer_001', 'customer');
    await link('c2-uid', 'customer_002', 'customer');
    await db.doc(`${B}/requests/r1`).set({
      ...req(), createdAt: new Date(),
    });
  });
});

describe('creating requests', () => {
  test('customer can ask for a pause, extra milk or send a message', async () => {
    await assertSucceeds(c1().collection(`${B}/requests`).add(req()));
    await assertSucceeds(c1().collection(`${B}/requests`).add(req({
      type: 'extra_milk', endDate: TOMORROW, quantityMl: 1500,
    })));
    await assertSucceeds(c1().collection(`${B}/requests`).add(req({
      type: 'other', startDate: '', endDate: '', message: 'Ring the bell',
    })));
  });

  test('not for someone else, not by milkman', async () => {
    await assertFails(c2().collection(`${B}/requests`).add(req()));
    await assertFails(mk().collection(`${B}/requests`).add(req()));
  });

  test('must start tomorrow or later', async () => {
    await assertFails(c1().collection(`${B}/requests`).add(req({ startDate: TODAY })));
  });

  test('cannot be pre-approved or carry bad values', async () => {
    await assertFails(c1().collection(`${B}/requests`).add(req({ status: 'approved' })));
    await assertFails(c1().collection(`${B}/requests`).add(req({
      type: 'extra_milk', endDate: TOMORROW, quantityMl: 0,
    })));
    await assertFails(c1().collection(`${B}/requests`).add(req({
      type: 'other', startDate: '', endDate: '', message: '',
    })));
    await assertFails(c1().collection(`${B}/requests`).add(req({ extra: 1 })));
  });
});

describe('reading and answering', () => {
  test('customer sees only own requests; owner sees all', async () => {
    await assertSucceeds(c1().collection(`${B}/requests`)
      .where('customerId', '==', 'customer_001').get());
    await assertFails(c2().doc(`${B}/requests/r1`).get());
    await assertSucceeds(owner().collection(`${B}/requests`)
      .where('status', '==', 'pending').get());
  });

  test('customer can cancel own pending request only', async () => {
    await assertFails(c2().doc(`${B}/requests/r1`).update({ status: 'cancelled', updatedAt: ts() }));
    await assertFails(c1().doc(`${B}/requests/r1`).update({ status: 'approved', updatedAt: ts() }));
    await assertSucceeds(c1().doc(`${B}/requests/r1`).update({ status: 'cancelled', updatedAt: ts() }));
    await assertFails(owner().doc(`${B}/requests/r1`).update({
      status: 'approved', ownerNote: '', updatedAt: ts(),
    }));
  });

  test('owner approves or declines once', async () => {
    await assertSucceeds(owner().doc(`${B}/requests/r1`).update({
      status: 'rejected', ownerNote: 'Not possible that day', updatedAt: ts(),
    }));
    await assertFails(owner().doc(`${B}/requests/r1`).update({
      status: 'approved', ownerNote: '', updatedAt: ts(),
    }));
  });
});
