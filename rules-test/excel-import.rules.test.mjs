// Firestore security rules tests: Excel delivery-log import.
// Incomplete customers (missing details kept empty) and imported past
// deliveries without a confirmed rate.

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
const ts = () => firebase.firestore.FieldValue.serverTimestamp();

const pad = (n) => String(n).padStart(2, '0');
const istDay = (offsetDays) => {
  const d = new Date(Date.now() + 330 * 60 * 1000 + offsetDays * 86400000);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
};
const TODAY = istDay(0);
const PAST = istDay(-20);
const PAST2 = istDay(-19);

let env;

const owner = () => env.authenticatedContext('owner-uid').firestore();
const otherOwner = () => env.authenticatedContext('other-owner-uid').firestore();
const mk1 = () => env.authenticatedContext('mk1-uid').firestore();

const incomplete = (extra = {}) => ({
  name: 'Ramesh',
  phone: '',
  address: '',
  area: '',
  productId: '',
  milkmanId: '',
  status: 'incomplete',
  language: '',
  deliveryStartDate: PAST,
  dailyQuantityMl: 0,
  ratePaise: 0,
  businessId: BID,
  createdAt: ts(),
  ...extra,
});

const imported = (customerId, date, ml, extra = {}) => ({
  customerId,
  milkmanId: '',
  productId: '',
  date,
  scheduledQuantityMl: ml,
  deliveredQuantityMl: ml,
  ratePaise: 0,
  status: 'delivered',
  source: 'excel_import',
  createdAt: ts(),
  ...extra,
});

/** New incomplete customer and its deliveries in one batch, as the app does. */
function importCustomer(db, id, customer, days) {
  const batch = db.batch();
  batch.set(db.doc(`${B}/customers/${id}`), customer);
  for (const [date, ml] of days) {
    batch.set(db.doc(`${B}/deliveries/${id}_${date}`), imported(id, date, ml));
  }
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
    const link = async (business, userId, uid, role) => {
      await db.doc(`businesses/${business}/users/${userId}`).set({
        businessId: business, authUid: uid, authLinked: true,
        status: 'active', role,
      });
      await db.doc(`businesses/${business}/members/${uid}`).set({
        businessId: business, userId, role, status: 'active',
      });
    };
    await link(BID, 'demo_owner', 'owner-uid', 'owner');
    await link(BID, 'milkman_1', 'mk1-uid', 'milkman');
    await link('other_business', 'other_owner', 'other-owner-uid', 'owner');
    await db.doc(`${B}/products/cow`).set({ name: 'Cow Milk', unit: 'litre', ratePaise: 6000 });
    await db.doc(`${B}/milkmen/milkman_1`).set({ name: 'M1', status: 'active' });
    await db.doc(`${B}/customers/active_1`).set({
      name: 'Active One', phone: '9876543210', address: 'A', area: '',
      productId: 'cow', milkmanId: 'milkman_1', status: 'active',
      language: 'en', deliveryStartDate: PAST, dailyQuantityMl: 1000,
      ratePaise: 6000, businessId: BID,
    });
  });
});

describe('incomplete customer from import', () => {
  test('owner creates it with missing details left empty', async () => {
    await assertSucceeds(
      owner().doc(`${B}/customers/c1`).set(incomplete()),
    );
  });

  test('a phone, if given, must be a valid mobile', async () => {
    await assertSucceeds(
      owner().doc(`${B}/customers/c1`).set(incomplete({ phone: '9876500001' })),
    );
    await assertFails(
      owner().doc(`${B}/customers/c2`).set(incomplete({ phone: '12345' })),
    );
  });

  test('cannot carry an unconfirmed rate or quantity', async () => {
    await assertFails(
      owner().doc(`${B}/customers/c1`).set(incomplete({ ratePaise: 6000 })),
    );
    await assertFails(
      owner().doc(`${B}/customers/c1`).set(incomplete({ dailyQuantityMl: 1000 })),
    );
  });

  test('product or milkman, if given, must exist', async () => {
    await assertFails(
      owner().doc(`${B}/customers/c1`).set(incomplete({ productId: 'nope' })),
    );
    await assertSucceeds(
      owner().doc(`${B}/customers/c1`).set(incomplete({ productId: 'cow' })),
    );
  });

  test('milkman and other dairies cannot create it', async () => {
    await assertFails(mk1().doc(`${B}/customers/c1`).set(incomplete()));
    await assertFails(otherOwner().doc(`${B}/customers/c1`).set(incomplete()));
  });

  test('owner fills missing details later, never blanking them', async () => {
    await owner().doc(`${B}/customers/c1`).set(incomplete({ phone: '9876500001' }));
    await assertSucceeds(
      owner().doc(`${B}/customers/c1`).update({
        address: 'Lane 1', updatedAt: ts(),
      }),
    );
    await assertFails(
      owner().doc(`${B}/customers/c1`).update({
        phone: '', updatedAt: ts(),
      }),
    );
  });

  test('becomes active only with complete details and a rate history', async () => {
    await owner().doc(`${B}/customers/c1`).set(incomplete({ phone: '9876500001' }));

    const complete = {
      address: 'Lane 1', productId: 'cow', milkmanId: 'milkman_1',
      language: 'mr', dailyQuantityMl: 1000, ratePaise: 6000,
      status: 'active', updatedAt: ts(),
    };

    // Without the rate history entry: refused.
    await assertFails(owner().doc(`${B}/customers/c1`).update(complete));

    const db = owner();
    const batch = db.batch();
    batch.update(db.doc(`${B}/customers/c1`), complete);
    batch.set(db.doc(`${B}/customers/c1/rateHistory/${TODAY}`), {
      businessId: BID, customerId: 'c1', productId: 'cow',
      milkmanId: 'milkman_1', dailyQuantityMl: 1000, ratePaise: 6000,
      effectiveDate: TODAY, source: 'customer_settings_update',
      isDemo: false, createdAt: ts(),
    });
    await assertSucceeds(batch.commit());
  });

  test('an active customer cannot be turned back into incomplete', async () => {
    await assertFails(
      owner().doc(`${B}/customers/active_1`).update({
        status: 'incomplete', updatedAt: ts(),
      }),
    );
  });
});

describe('imported delivery history', () => {
  test('saved with the new customer, quantities as in the sheet', async () => {
    await assertSucceeds(
      importCustomer(owner(), 'c1', incomplete(), [[PAST, 1500], [PAST2, 500]]),
    );
  });

  test('a full sheet column (15 days) saves in one batch', async () => {
    const days = Array.from({ length: 15 }, (_, i) => [istDay(-30 + i), 1000]);
    await assertSucceeds(
      importCustomer(
        owner(),
        'c15',
        incomplete({ deliveryStartDate: days[0][0] }),
        days,
      ),
    );
  });

  test('also for an existing active customer, with its own product and milkman', async () => {
    await assertSucceeds(
      owner().doc(`${B}/deliveries/active_1_${PAST2}`).set(
        imported('active_1', PAST2, 750, { productId: 'cow', milkmanId: 'milkman_1' }),
      ),
    );
    await assertFails(
      owner().doc(`${B}/deliveries/active_1_${PAST}`).set(imported('active_1', PAST, 750)),
    );
  });

  test('never carries a rate', async () => {
    await owner().doc(`${B}/customers/c1`).set(incomplete());
    await assertFails(
      owner().doc(`${B}/deliveries/c1_${PAST}`).set(
        imported('c1', PAST, 1000, { ratePaise: 6000 }),
      ),
    );
  });

  test('cannot overwrite an existing delivery', async () => {
    await importCustomer(owner(), 'c1', incomplete(), [[PAST, 1000]]);
    await assertFails(
      owner().doc(`${B}/deliveries/c1_${PAST}`).set(imported('c1', PAST, 2000)),
    );
  });

  test('id must be customer and date; no future dates or before start', async () => {
    await owner().doc(`${B}/customers/c1`).set(incomplete());
    await assertFails(
      owner().doc(`${B}/deliveries/wrong_id`).set(imported('c1', PAST, 1000)),
    );
    await assertFails(
      owner().doc(`${B}/deliveries/c1_${istDay(1)}`).set(imported('c1', istDay(1), 1000)),
    );
    await assertFails(
      owner().doc(`${B}/deliveries/c1_${istDay(-25)}`).set(imported('c1', istDay(-25), 1000)),
    );
  });

  test('not into a month that is already invoiced', async () => {
    await owner().doc(`${B}/customers/c1`).set(incomplete());
    await env.withSecurityRulesDisabled((ctx) =>
      ctx.firestore().doc(`${B}/invoices/c1_${PAST.slice(0, 7)}`).set({ customerId: 'c1' }),
    );
    await assertFails(
      owner().doc(`${B}/deliveries/c1_${PAST}`).set(imported('c1', PAST, 1000)),
    );
  });

  test('quantity must be positive and within limits', async () => {
    await owner().doc(`${B}/customers/c1`).set(incomplete());
    await assertFails(
      owner().doc(`${B}/deliveries/c1_${PAST}`).set(imported('c1', PAST, 0)),
    );
    await assertFails(
      owner().doc(`${B}/deliveries/c1_${PAST}`).set(imported('c1', PAST, 100001)),
    );
  });

  test('milkman and other dairies cannot import', async () => {
    await owner().doc(`${B}/customers/c1`).set(incomplete());
    await assertFails(
      mk1().doc(`${B}/deliveries/c1_${PAST}`).set(imported('c1', PAST, 1000)),
    );
    await assertFails(
      otherOwner().doc(`${B}/deliveries/c1_${PAST}`).set(imported('c1', PAST, 1000)),
    );
  });

  describe('pricing imported days after the rate is confirmed', () => {
    const activate = async () =>
      env.withSecurityRulesDisabled((ctx) =>
        ctx.firestore().doc(`${B}/customers/c1`).update({
          status: 'active', productId: 'cow', milkmanId: 'milkman_1',
          phone: '9876500001', address: 'Lane 1', language: 'mr',
          dailyQuantityMl: 1000, ratePaise: 6000,
        }),
      );
    const price = (db, date, ratePaise, extra = {}) =>
      db.doc(`${B}/deliveries/c1_${date}`).update({
        ratePaise, productId: 'cow', milkmanId: 'milkman_1',
        pricedAt: ts(), ...extra,
      });

    beforeEach(async () => {
      await importCustomer(owner(), 'c1', incomplete(), [[PAST, 1500], [PAST2, 500]]);
    });

    test('owner prices them once the customer is active', async () => {
      await assertFails(price(owner(), PAST, 6500)); // still incomplete
      await activate();
      await assertSucceeds(price(owner(), PAST, 6500));
    });

    test('only once, and never the quantity', async () => {
      await activate();
      await price(owner(), PAST, 6500);
      await assertFails(price(owner(), PAST, 7000));
      await assertFails(price(owner(), PAST2, 6500, { deliveredQuantityMl: 9000 }));
    });

    test('rate must be valid and product/milkman the customer\'s', async () => {
      await activate();
      await assertFails(price(owner(), PAST, 0));
      await assertFails(price(owner(), PAST, 100001));
      await assertFails(price(owner(), PAST, 6500, { milkmanId: 'other' }));
    });

    test('not in an invoiced month; not by milkman or other dairies', async () => {
      await activate();
      await assertFails(price(mk1(), PAST, 6500));
      await assertFails(price(otherOwner(), PAST, 6500));
      await env.withSecurityRulesDisabled((ctx) =>
        ctx.firestore().doc(`${B}/invoices/c1_${PAST.slice(0, 7)}`).set({ customerId: 'c1' }),
      );
      await assertFails(price(owner(), PAST, 6500));
    });

    test('regular (non-imported) deliveries cannot be repriced this way', async () => {
      await activate();
      await env.withSecurityRulesDisabled((ctx) =>
        ctx.firestore().doc(`${B}/deliveries/active_1_${PAST}`).set({
          customerId: 'active_1', milkmanId: 'milkman_1', productId: 'cow',
          date: PAST, scheduledQuantityMl: 1000, deliveredQuantityMl: 1000,
          ratePaise: 0, status: 'delivered',
        }),
      );
      await assertFails(
        owner().doc(`${B}/deliveries/active_1_${PAST}`).update({
          ratePaise: 6000, pricedAt: ts(),
        }),
      );
    });
  });

  test('regular deliveries still cannot target an incomplete customer', async () => {
    await owner().doc(`${B}/customers/c1`).set(incomplete());
    await assertFails(
      owner().doc(`${B}/deliveries/c1_${TODAY}`).set({
        customerId: 'c1', milkmanId: '', productId: '', date: TODAY,
        scheduledQuantityMl: 1000, deliveredQuantityMl: 1000,
        ratePaise: 6000, status: 'delivered', createdAt: ts(),
      }),
    );
  });
});
