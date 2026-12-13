// Firestore security rules tests for milkman-submitted customer
// registrations, owner approval, and milkman address / removal.

import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';

const BID = 'demo_business_001';
const B = `businesses/${BID}`;
const OTHER = 'businesses/other_dairy';
const ts = () => firebase.firestore.FieldValue.serverTimestamp();

const ist = new Date(Date.now() + 330 * 60 * 1000);
const pad = (n) => String(n).padStart(2, '0');
const TODAY = `${ist.getUTCFullYear()}-${pad(ist.getUTCMonth() + 1)}-${pad(ist.getUTCDate())}`;

let env;
const as = (uid) => env.authenticatedContext(uid, { email_verified: true }).firestore();
const owner = () => as('owner-uid');
const mk1 = () => as('mk1-uid');
const mk2 = () => as('mk2-uid');

const registration = (overrides = {}) => ({
  businessId: BID,
  name: 'Amit Test',
  phone: '9000000001',
  address: 'Flat 2, Shivaji Nagar',
  area: 'Shivaji Nagar',
  productId: 'cow',
  dailyQuantityMl: 1000,
  schedule: 'morning',
  deliveryStartDate: TODAY,
  notes: '',
  email: 'amit@example.com',
  milkmanId: 'milkman_1',
  milkmanName: 'Rahul Demo',
  submittedBy: 'mk1-uid',
  status: 'pending',
  reviewNote: '',
  customerId: '',
  createdAt: ts(),
  ...overrides,
});

const customer = (overrides = {}) => ({
  name: 'Amit Test',
  phone: '9000000001',
  address: 'Flat 2, Shivaji Nagar',
  area: 'Shivaji Nagar',
  productId: 'cow',
  milkmanId: 'milkman_1',
  status: 'active',
  language: 'mr',
  deliveryStartDate: TODAY,
  dailyQuantityMl: 1000,
  ratePaise: 6000,
  businessId: BID,
  createdAt: ts(),
  ...overrides,
});

const history = (customerId, c) => ({
  businessId: BID,
  customerId,
  productId: c.productId,
  milkmanId: c.milkmanId,
  dailyQuantityMl: c.dailyQuantityMl,
  ratePaise: c.ratePaise,
  effectiveDate: TODAY,
  source: 'customer_registration',
  isDemo: true,
  createdAt: ts(),
});

/** The owner's one-batch approval: customer + rate history + status. */
function approve(db, regId, { cust = customer(), reg = {}, customerId = `reg_${regId}` } = {}) {
  const batch = db.batch();
  batch.set(db.doc(`${B}/customers/${customerId}`), cust);
  batch.set(db.doc(`${B}/customers/${customerId}/rateHistory/${TODAY}`), history(customerId, cust));
  batch.update(db.doc(`${B}/customerRegistrations/${regId}`), {
    status: 'approved', customerId, reviewedAt: ts(), ...reg,
  });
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
    const link = async (base, bid, uid, userId, role) => {
      await db.doc(`${base}/users/${userId}`).set({
        businessId: bid, isDemo: true, authUid: uid,
        authLinked: true, status: 'active', role,
      });
      await db.doc(`${base}/members/${uid}`).set({
        businessId: bid, userId, role, status: 'active',
      });
    };
    await link(B, BID, 'owner-uid', 'demo_owner', 'owner');
    await link(B, BID, 'mk1-uid', 'milkman_1', 'milkman');
    await link(B, BID, 'mk2-uid', 'milkman_2', 'milkman');
    await link(B, BID, 'cust-uid', 'customer_001', 'customer');
    await db.doc(`${B}/milkmen/milkman_1`).set({ businessId: BID, name: 'Rahul Demo', phone: '', status: 'active' });
    await db.doc(`${B}/milkmen/milkman_2`).set({ businessId: BID, name: 'Second', phone: '', status: 'active' });
    await db.doc(`${B}/products/cow`).set({ businessId: BID, name: 'Cow Milk', unit: 'litre', ratePaise: 6000, status: 'active' });
    await db.doc(`${B}/customers/customer_001`).set({ businessId: BID, name: 'Old', milkmanId: 'milkman_1', status: 'active' });
    await link(OTHER, 'other_dairy', 'owner2-uid', 'owner2', 'owner');
  });
});

const submit = (db, id = 'R1', data = registration()) =>
  db.doc(`${B}/customerRegistrations/${id}`).set(data);

describe('milkman submits a new customer', () => {
  test('a milkman submits for their own route, as pending', async () => {
    await assertSucceeds(submit(mk1()));
    await assertSucceeds(mk1().doc(`${B}/customerRegistrations/R1`).get());
    await assertSucceeds(
      mk1().collection(`${B}/customerRegistrations`).where('milkmanId', '==', 'milkman_1').get());
  });

  test('the referring milkman comes from the login, not the form', async () => {
    await assertFails(submit(mk1(), 'R1', registration({ milkmanId: 'milkman_2' })));
    await assertFails(submit(mk1(), 'R1', registration({ milkmanName: 'Someone else' })));
    await assertFails(submit(mk1(), 'R1', registration({ submittedBy: 'mk2-uid' })));
  });

  test('the customer email is required and must be valid', async () => {
    await assertSucceeds(submit(mk1(), 'R1', registration({ email: 'amit@example.com' })));
    await assertFails(submit(mk1(), 'R2', registration({ email: '' })));
    const { email, ...noEmail } = registration();
    await assertFails(submit(mk1(), 'R5', noEmail));
    await assertFails(submit(mk1(), 'R3', registration({ email: 'not-an-email' })));
    await assertFails(submit(mk1(), 'R4', registration({ email: 42 })));
  });

  test('cannot submit as approved or with a customer id', async () => {
    await assertFails(submit(mk1(), 'R1', registration({ status: 'approved' })));
    await assertFails(submit(mk1(), 'R1', registration({ customerId: 'reg_R1' })));
  });

  test('details are validated', async () => {
    await assertFails(submit(mk1(), 'R1', registration({ phone: '12345' })));
    await assertFails(submit(mk1(), 'R1', registration({ name: 'A' })));
    await assertFails(submit(mk1(), 'R1', registration({ address: '' })));
    await assertFails(submit(mk1(), 'R1', registration({ dailyQuantityMl: 0 })));
    await assertFails(submit(mk1(), 'R1', registration({ schedule: 'night' })));
    await assertFails(submit(mk1(), 'R1', registration({ productId: 'no_such' })));
    await assertFails(submit(mk1(), 'R1', registration({ ratePaise: 6000 })));
  });

  test('owner, customer, other dairy and strangers cannot submit', async () => {
    await assertFails(submit(owner()));
    await assertFails(submit(as('cust-uid')));
    await assertFails(submit(as('owner2-uid')));
    await assertFails(submit(as('stranger')));
  });

  test('a milkman sees only their own submissions', async () => {
    await assertSucceeds(submit(mk1()));
    await assertFails(mk2().doc(`${B}/customerRegistrations/R1`).get());
    await assertFails(mk2().collection(`${B}/customerRegistrations`).get());
    await assertFails(as('cust-uid').doc(`${B}/customerRegistrations/R1`).get());
    await assertFails(as('owner2-uid').doc(`${B}/customerRegistrations/R1`).get());
  });

  test('a milkman cannot approve, reject or delete', async () => {
    await assertSucceeds(submit(mk1()));
    await assertFails(approve(mk1(), 'R1'));
    await assertFails(mk1().doc(`${B}/customerRegistrations/R1`).update({
      status: 'rejected', reviewNote: 'x', reviewedAt: ts(),
    }));
    await assertFails(mk1().doc(`${B}/customerRegistrations/R1`).delete());
  });
});

describe('owner reviews the request', () => {
  beforeEach(async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      ctx.firestore().doc(`${B}/customerRegistrations/R1`).set({
        ...registration(), createdAt: new Date(),
      }));
  });

  test('approval creates the customer and marks the request in one write', async () => {
    await assertSucceeds(approve(owner(), 'R1'));
    const c = await owner().doc(`${B}/customers/reg_R1`).get();
    if (c.data().milkmanId !== 'milkman_1') throw new Error('referral lost');
  });

  test('approval is idempotent: a second approval is refused', async () => {
    await assertSucceeds(approve(owner(), 'R1'));
    await assertFails(approve(owner(), 'R1'));
  });

  test('the owner may correct details and set the rate on approval', async () => {
    await assertSucceeds(approve(owner(), 'R1', {
      cust: customer({ name: 'Amit Kumar', dailyQuantityMl: 1500, ratePaise: 6500 }),
    }));
  });

  test('approval must keep the referring milkman and use the request id', async () => {
    await assertFails(approve(owner(), 'R1', { cust: customer({ milkmanId: 'milkman_2' }) }));
    await assertFails(approve(owner(), 'R1', { customerId: 'some_other_id' }));
  });

  test('approval without creating the customer is refused', async () => {
    await assertFails(owner().doc(`${B}/customerRegistrations/R1`).update({
      status: 'approved', customerId: 'reg_R1', reviewedAt: ts(),
    }));
  });

  test('reject and request correction need a reason', async () => {
    await assertFails(owner().doc(`${B}/customerRegistrations/R1`).update({
      status: 'rejected', reviewNote: '', reviewedAt: ts(),
    }));
    await assertSucceeds(owner().doc(`${B}/customerRegistrations/R1`).update({
      status: 'correction', reviewNote: 'Check the mobile number', reviewedAt: ts(),
    }));
  });

  test('a rejected request cannot be approved later', async () => {
    await assertSucceeds(owner().doc(`${B}/customerRegistrations/R1`).update({
      status: 'rejected', reviewNote: 'Outside our area', reviewedAt: ts(),
    }));
    await assertFails(approve(owner(), 'R1'));
  });

  test('the milkman fixes a correction and sends it back as pending', async () => {
    await assertSucceeds(owner().doc(`${B}/customerRegistrations/R1`).update({
      status: 'correction', reviewNote: 'Wrong number', reviewedAt: ts(),
    }));
    await assertSucceeds(mk1().doc(`${B}/customerRegistrations/R1`).update({
      phone: '9000000002', status: 'pending', updatedAt: ts(),
    }));
    // Not while pending, and never another milkman.
    await assertFails(mk1().doc(`${B}/customerRegistrations/R1`).update({
      phone: '9000000003', status: 'pending', updatedAt: ts(),
    }));
  });

  test('another milkman cannot resubmit it', async () => {
    await assertSucceeds(owner().doc(`${B}/customerRegistrations/R1`).update({
      status: 'correction', reviewNote: 'Wrong number', reviewedAt: ts(),
    }));
    await assertFails(mk2().doc(`${B}/customerRegistrations/R1`).update({
      phone: '9000000002', status: 'pending', updatedAt: ts(),
    }));
  });

  test('another dairy\'s owner cannot review it', async () => {
    await assertFails(approve(as('owner2-uid'), 'R1'));
  });
});

describe('milkman address and removal', () => {
  test('a new milkman may have an address', async () => {
    const db = owner();
    const batch = db.batch();
    batch.set(db.doc(`${B}/milkmen/milkman_3`), {
      businessId: BID, name: 'Ravi', phone: '9876543210', address: 'Kothrud, Pune',
      status: 'active', createdBy: 'owner-uid', createdAt: ts(),
    });
    batch.set(db.doc(`${B}/users/milkman_3`), {
      businessId: BID, isDemo: true, role: 'milkman', name: 'Ravi',
      status: 'active', authLinked: false, createdAt: ts(),
    });
    await assertSucceeds(batch.commit());
  });

  test('the owner edits the address and removes (archives) a milkman', async () => {
    await assertSucceeds(owner().doc(`${B}/milkmen/milkman_2`).update({
      address: 'Baner, Pune', updatedAt: ts(),
    }));
    await assertSucceeds(owner().doc(`${B}/milkmen/milkman_2`).update({
      status: 'archived', updatedAt: ts(),
    }));
    await assertSucceeds(owner().doc(`${B}/users/milkman_2`).update({
      status: 'archived', updatedAt: ts(),
    }));
    // The removed milkman's login no longer works.
    await assertFails(mk2().doc(`${B}/milkmen/milkman_2`).get());
  });

  test('an address that is too long is refused; nothing is deleted', async () => {
    await assertFails(owner().doc(`${B}/milkmen/milkman_2`).update({
      address: 'x'.repeat(301), updatedAt: ts(),
    }));
    await assertFails(owner().doc(`${B}/milkmen/milkman_2`).delete());
  });
});
