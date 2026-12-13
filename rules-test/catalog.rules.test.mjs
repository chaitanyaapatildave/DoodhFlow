// Firestore security rules tests for products, rate history and milkmen
// management by the owner.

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
const TODAY_ID = TODAY.replaceAll('-', '');

let env;

const owner = () => env.authenticatedContext('owner-uid', { email_verified: true }).firestore();
const mk1 = () => env.authenticatedContext('mk1-uid', { email_verified: true }).firestore();

const product = (overrides = {}) => ({
  businessId: 'demo_business_001',
  name: 'Paneer',
  unit: 'kg',
  ratePaise: 32000,
  status: 'active',
  createdBy: 'owner-uid',
  createdAt: ts(),
  ...overrides,
});

const rate = (productId, ratePaise, overrides = {}) => ({
  businessId: 'demo_business_001',
  productId,
  ratePaise,
  effectiveDate: TODAY,
  status: 'active',
  createdBy: 'owner-uid',
  createdAt: ts(),
  ...overrides,
});

function addProduct(db, id, p = product(), r = rate(id, p.ratePaise)) {
  const batch = db.batch();
  batch.set(db.doc(`${B}/products/${id}`), p);
  batch.set(db.doc(`${B}/rates/${id}_${TODAY_ID}`), r);
  return batch.commit();
}

function changeRate(db, id, ratePaise, { rateExists = false } = {}) {
  const batch = db.batch();
  batch.update(db.doc(`${B}/products/${id}`), { ratePaise, updatedAt: ts() });
  const rateRef = db.doc(`${B}/rates/${id}_${TODAY_ID}`);
  if (rateExists) batch.update(rateRef, { ratePaise, updatedAt: ts() });
  else batch.set(rateRef, rate(id, ratePaise));
  return batch.commit();
}

const milkman = (overrides = {}) => ({
  businessId: 'demo_business_001',
  name: 'Ravi',
  phone: '9876543210',
  status: 'active',
  createdBy: 'owner-uid',
  createdAt: ts(),
  ...overrides,
});

const staffUser = (overrides = {}) => ({
  businessId: 'demo_business_001',
  isDemo: true,
  role: 'milkman',
  name: 'Ravi',
  status: 'active',
  authLinked: false,
  createdAt: ts(),
  ...overrides,
});

function addMilkman(db, id, m = milkman(), u = staffUser()) {
  const batch = db.batch();
  batch.set(db.doc(`${B}/milkmen/${id}`), m);
  batch.set(db.doc(`${B}/users/${id}`), u);
  return batch.commit();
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

    // Existing demo data shape (extra seed fields, no phone).
    await db.doc(`${B}/products/cow`).set({
      businessId: 'demo_business_001', isDemo: true, name: 'Cow Milk',
      unit: 'litre', ratePaise: 6000, status: 'active',
    });
    await db.doc(`${B}/milkmen/milkman_1`).set({
      businessId: 'demo_business_001', isDemo: true, name: 'Demo Milkman 1',
      routeId: 'route_1', status: 'active',
    });
  });
});

describe('products and rate history', () => {
  test('owner adds a product with its first rate entry', async () => {
    await assertSucceeds(addProduct(owner(), 'paneer'));
  });

  test('a product without a matching rate entry is rejected', async () => {
    await assertFails(owner().doc(`${B}/products/paneer`).set(product()));
    await assertFails(addProduct(owner(), 'paneer', product(), rate('paneer', 1)));
  });

  test('invalid unit, id or rate is rejected', async () => {
    await assertFails(addProduct(owner(), 'paneer', product({ unit: 'box' })));
    await assertFails(addProduct(owner(), 'Paneer', product(), rate('Paneer', 32000)));
    await assertFails(addProduct(owner(), 'paneer', product({ ratePaise: 0 }), rate('paneer', 0)));
  });

  test('a rate entry dated other than today is rejected', async () => {
    await assertFails(
      addProduct(owner(), 'paneer', product(), rate('paneer', 32000, { effectiveDate: '2026-01-01' })),
    );
  });

  test('owner changes a rate, recorded in history; can correct it the same day', async () => {
    await assertSucceeds(changeRate(owner(), 'cow', 6500));
    await assertSucceeds(changeRate(owner(), 'cow', 6400, { rateExists: true }));
  });

  test('rate change without a history entry is rejected', async () => {
    await assertFails(
      owner().doc(`${B}/products/cow`).update({ ratePaise: 6500, updatedAt: ts() }),
    );
  });

  test('owner renames and deactivates a product without a rate entry', async () => {
    await assertSucceeds(
      owner().doc(`${B}/products/cow`).update({ name: 'Cow Milk A2', updatedAt: ts() }),
    );
    await assertSucceeds(
      owner().doc(`${B}/products/cow`).update({ status: 'inactive', updatedAt: ts() }),
    );
  });

  test('unit cannot be changed and products cannot be deleted', async () => {
    await assertFails(owner().doc(`${B}/products/cow`).update({ unit: 'kg', updatedAt: ts() }));
    await assertFails(owner().doc(`${B}/products/cow`).delete());
  });

  test('past rate entries cannot be edited', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      ctx.firestore().doc(`${B}/rates/cow_20261101`).set({
        businessId: 'demo_business_001', productId: 'cow', ratePaise: 6000,
        effectiveDate: '2026-11-01', status: 'active',
      }),
    );
    await assertFails(
      owner().doc(`${B}/rates/cow_20261101`).update({ ratePaise: 1, updatedAt: ts() }),
    );
  });

  test('milkman cannot manage products', async () => {
    await assertFails(addProduct(mk1(), 'paneer'));
    await assertFails(changeRate(mk1(), 'cow', 6500));
    await assertSucceeds(mk1().doc(`${B}/products/cow`).get());
  });
});

describe('milkmen', () => {
  test('owner adds a milkman with an unlinked login record', async () => {
    await assertSucceeds(addMilkman(owner(), 'milkman_2'));
  });

  test('the login record cannot be pre-linked to an account', async () => {
    await assertFails(
      addMilkman(owner(), 'milkman_2', milkman(), { ...staffUser(), authLinked: true }),
    );
    await assertFails(
      addMilkman(owner(), 'milkman_2', milkman(), { ...staffUser(), authUid: 'evil', authLinked: true }),
    );
    await assertFails(
      addMilkman(owner(), 'milkman_2', milkman(), staffUser({ role: 'owner' })),
    );
  });

  test('milkman needs its login record and a valid id and phone', async () => {
    await assertFails(owner().doc(`${B}/milkmen/milkman_2`).set(milkman()));
    await assertFails(addMilkman(owner(), 'ravi', milkman()));
    await assertFails(addMilkman(owner(), 'milkman_2', milkman({ phone: '123' })));
  });

  test('owner cannot create a stray user record', async () => {
    await assertFails(owner().doc(`${B}/users/milkman_7`).set(staffUser()));
  });

  test('owner edits and deactivates an existing (demo) milkman', async () => {
    await assertSucceeds(
      owner().doc(`${B}/milkmen/milkman_1`).update({ name: 'Ramesh', phone: '9876543210', updatedAt: ts() }),
    );
    await assertSucceeds(
      owner().doc(`${B}/milkmen/milkman_1`).update({ status: 'inactive', updatedAt: ts() }),
    );
    await assertSucceeds(
      owner().doc(`${B}/users/milkman_1`).update({ status: 'inactive', updatedAt: ts() }),
    );
  });

  test('owner cannot re-link or change roles on login records', async () => {
    await assertFails(owner().doc(`${B}/users/milkman_1`).update({ authUid: 'other', updatedAt: ts() }));
    await assertFails(owner().doc(`${B}/users/milkman_1`).update({ role: 'owner', updatedAt: ts() }));
    await assertFails(owner().doc(`${B}/users/demo_owner`).update({ status: 'inactive', updatedAt: ts() }));
  });

  test('a deactivated milkman is locked out', async () => {
    await owner().doc(`${B}/users/milkman_1`).update({ status: 'inactive', updatedAt: ts() });
    await assertFails(mk1().doc(`${B}/milkmen/milkman_1`).get());
  });

  test('milkman cannot edit staff records', async () => {
    await assertFails(mk1().doc(`${B}/milkmen/milkman_1`).update({ name: 'Boss', updatedAt: ts() }));
    await assertFails(addMilkman(mk1(), 'milkman_2'));
  });
});
