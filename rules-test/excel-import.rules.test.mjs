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

const owner = () => env.authenticatedContext('owner-uid', { email_verified: true }).firestore();
const otherOwner = () => env.authenticatedContext('other-owner-uid', { email_verified: true }).firestore();
const mk1 = () => env.authenticatedContext('mk1-uid', { email_verified: true }).firestore();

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
      isDemo: true, createdAt: ts(),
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

// Regression: customers whose mobile was missing or shared with another
// customer are imported incomplete, without a mobile, with their history.
describe('import without a usable mobile (regression)', () => {
  test('two customers saved without a mobile, with all their history', async () => {
    const db = owner();
    await assertSucceeds(
      importCustomer(db, 'n1', incomplete({ name: 'Ramesh' }), [[PAST, 1000], [PAST2, 1500]]),
    );
    await assertSucceeds(
      importCustomer(db, 'n2', incomplete({ name: 'Suresh' }), [[PAST, 500]]),
    );

    // Names, dates and quantities are stored exactly.
    await env.withSecurityRulesDisabled(async (ctx) => {
      const raw = ctx.firestore();
      const c1 = (await raw.doc(`${B}/customers/n1`).get()).data();
      const c2 = (await raw.doc(`${B}/customers/n2`).get()).data();
      if (c1.name !== 'Ramesh' || c1.phone !== '' || c1.status !== 'incomplete') {
        throw new Error('customer n1 not stored as imported');
      }
      if (c2.name !== 'Suresh' || c2.phone !== '') {
        throw new Error('customer n2 not stored as imported');
      }
      const d1 = (await raw.doc(`${B}/deliveries/n1_${PAST2}`).get()).data();
      if (d1.deliveredQuantityMl !== 1500 || d1.ratePaise !== 0 || d1.date !== PAST2) {
        throw new Error('delivery not stored as imported');
      }
    });
  });

  test('importing the same customer and days again is refused, nothing duplicated', async () => {
    const db = owner();
    await assertSucceeds(
      importCustomer(db, 'n1', incomplete(), [[PAST, 1000]]),
    );
    // Same batch again (same ids): the customer and the day exist already.
    await assertFails(importCustomer(db, 'n1', incomplete(), [[PAST, 1000]]));
    // Only the day again, for the saved customer.
    await assertFails(
      db.doc(`${B}/deliveries/n1_${PAST}`).set(imported('n1', PAST, 1000)),
    );
    await env.withSecurityRulesDisabled(async (ctx) => {
      const all = await ctx.firestore().collection(`${B}/deliveries`).get();
      const mine = all.docs.filter((d) => d.data().customerId === 'n1');
      if (mine.length !== 1) throw new Error(`expected 1 delivery, got ${mine.length}`);
    });
  });

  test('a mobile is never invented: only empty or a valid number', async () => {
    await assertFails(
      importCustomer(owner(), 'n3', incomplete({ phone: '0000000000' }), [[PAST, 1000]]),
    );
    await assertSucceeds(
      importCustomer(owner(), 'n3', incomplete({ phone: '' }), [[PAST, 1000]]),
    );
  });

  test('without a mobile it becomes active only with complete details and a rate history', async () => {
    await assertSucceeds(importCustomer(owner(), 'n4', incomplete(), [[PAST, 1000]]));
    const db = owner();
    const activate = (extra = {}, history = true) => {
      const batch = db.batch();
      batch.update(db.doc(`${B}/customers/n4`), {
        address: 'Lane 1', productId: 'cow', milkmanId: 'milkman_1',
        language: 'mr', dailyQuantityMl: 1000, ratePaise: 6000,
        status: 'active', updatedAt: ts(), ...extra,
      });
      if (history) {
        batch.set(db.doc(`${B}/customers/n4/rateHistory/${TODAY}`), {
          businessId: BID, customerId: 'n4', productId: 'cow',
          milkmanId: 'milkman_1', dailyQuantityMl: 1000, ratePaise: 6000,
          effectiveDate: TODAY, source: 'customer_settings_update',
          isDemo: true, createdAt: ts(),
        });
      }
      return batch.commit();
    };
    await assertFails(activate({}, false));           // no rate history
    await assertFails(activate({ address: '' }));      // no address
    await assertFails(activate({ language: '' }));     // no language
    await assertFails(activate({ phone: '12345' }));   // invalid mobile
    await assertSucceeds(activate());                  // mobile not needed
    await env.withSecurityRulesDisabled(async (ctx) => {
      const c = (await ctx.firestore().doc(`${B}/customers/n4`).get()).data();
      if (c.status !== 'active' || c.phone !== '') throw new Error('not active without mobile');
    });
  });
});

// Bulk billing settings on import: milk type, delivery person and an
// owner-confirmed rate, for customers that may have no mobile number.
describe('import with a confirmed bulk rate', () => {
  const billed = (extra = {}) =>
    incomplete({ productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, ...extra });
  const pricedDay = (id, date, ml, extra = {}) =>
    imported(id, date, ml, {
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, pricedAt: ts(), ...extra,
    });
  // As the app writes it: the customer's milk type and delivery person.
  const noMilkDay = (id, date, extra = {}) =>
    imported(id, date, 0, {
      status: 'missed', scheduledQuantityMl: 0,
      productId: 'cow', milkmanId: 'milkman_1', ...extra,
    });

  function batchOf(db, customerId, customer, docs) {
    const batch = db.batch();
    if (customer) batch.set(db.doc(`${B}/customers/${customerId}`), customer);
    for (const [date, data] of docs) {
      batch.set(db.doc(`${B}/deliveries/${customerId}_${date}`), data);
    }
    return batch.commit();
  }

  test('a customer without a mobile is saved with billing details and priced days', async () => {
    await assertSucceeds(batchOf(owner(), 'b1', billed(), [
      [PAST, pricedDay('b1', PAST, 1000)],
      [PAST2, noMilkDay('b1', PAST2)],
    ]));
    await env.withSecurityRulesDisabled(async (ctx) => {
      const c = (await ctx.firestore().doc(`${B}/customers/b1`).get()).data();
      if (c.phone !== '' || c.status !== 'incomplete' || c.ratePaise !== 6000) {
        throw new Error('customer not stored as billing-ready incomplete');
      }
    });
  });

  test('a rate needs a milk type and delivery person; never a daily quantity', async () => {
    await assertFails(batchOf(owner(), 'b2', billed({ productId: '' }), []));
    await assertFails(batchOf(owner(), 'b2', billed({ milkmanId: '' }), []));
    await assertFails(batchOf(owner(), 'b2', billed({ dailyQuantityMl: 1000 }), []));
    await assertFails(batchOf(owner(), 'b2', billed({ ratePaise: 100001 }), []));
    await assertFails(batchOf(owner(), 'b2', billed({ productId: 'missing' }), []));
  });

  test('a priced day must carry exactly the customer\'s confirmed rate', async () => {
    await assertFails(batchOf(owner(), 'b3', billed(), [
      [PAST, pricedDay('b3', PAST, 1000, { ratePaise: 5000 })],
    ]));
    await assertFails(batchOf(owner(), 'b3', billed(), [
      [PAST, pricedDay('b3', PAST, 1000, { productId: '' })],
    ]));
    // A rate without the confirmation time is refused.
    const noStamp = pricedDay('b3', PAST, 1000);
    delete noStamp.pricedAt;
    await assertFails(batchOf(owner(), 'b3', billed(), [[PAST, noStamp]]));
    // A customer without a rate cannot get priced days.
    await assertFails(batchOf(owner(), 'b3', incomplete(), [
      [PAST, pricedDay('b3', PAST, 1000, { productId: '', milkmanId: '' })],
    ]));
  });

  test('a no-milk day has no quantity and no rate', async () => {
    await assertFails(batchOf(owner(), 'b4', billed(), [
      [PAST, noMilkDay('b4', PAST, { deliveredQuantityMl: 500 })],
    ]));
    await assertFails(batchOf(owner(), 'b4', billed(), [
      [PAST, noMilkDay('b4', PAST, { ratePaise: 6000 })],
    ]));
    await assertFails(batchOf(owner(), 'b4', billed(), [
      [PAST, noMilkDay('b4', PAST, { pricedAt: ts() })],
    ]));
  });

  test('already imported unpriced days are priced with the customer in one batch', async () => {
    await assertSucceeds(importCustomer(owner(), 'u1', incomplete(), [[PAST, 1000], [PAST2, 500]]));
    const db = owner();
    const batch = db.batch();
    batch.update(db.doc(`${B}/customers/u1`), {
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, updatedAt: ts(),
    });
    for (const date of [PAST, PAST2]) {
      batch.update(db.doc(`${B}/deliveries/u1_${date}`), {
        productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, pricedAt: ts(),
      });
    }
    await assertSucceeds(batch.commit());

    // Priced once: never repriced, quantity never changed.
    await assertFails(db.doc(`${B}/deliveries/u1_${PAST}`).update({
      ratePaise: 7000, pricedAt: ts(),
    }));
    await assertFails(db.doc(`${B}/deliveries/u1_${PAST}`).update({
      deliveredQuantityMl: 2000,
    }));
  });

  test('unpriced days of a customer without billing details stay unpriced', async () => {
    await assertSucceeds(importCustomer(owner(), 'u2', incomplete(), [[PAST, 1000]]));
    await assertFails(owner().doc(`${B}/deliveries/u2_${PAST}`).update({
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, pricedAt: ts(),
    }));
  });

  test('a no-milk day can never be priced', async () => {
    await assertSucceeds(batchOf(owner(), 'u3', billed(), [[PAST, noMilkDay('u3', PAST)]]));
    await assertFails(owner().doc(`${B}/deliveries/u3_${PAST}`).update({
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, pricedAt: ts(),
    }));
  });

  test('billing details can be corrected but not blanked', async () => {
    await assertSucceeds(batchOf(owner(), 'u4', billed(), []));
    const ref = owner().doc(`${B}/customers/u4`);
    await assertSucceeds(ref.update({ ratePaise: 6500, updatedAt: ts() }));
    await assertFails(ref.update({ ratePaise: 0, updatedAt: ts() }));
    await assertFails(ref.update({ productId: '', updatedAt: ts() }));
    await assertFails(ref.update({ milkmanId: '', updatedAt: ts() }));
    await assertFails(ref.update({ dailyQuantityMl: 1000, updatedAt: ts() }));
  });

  test('billing-ready without a mobile still cannot become active', async () => {
    await assertSucceeds(batchOf(owner(), 'u5', billed(), []));
    await assertFails(owner().doc(`${B}/customers/u5`).update({
      address: 'Lane 1', language: 'mr', dailyQuantityMl: 1000,
      status: 'active', updatedAt: ts(),
    }));
  });

  test('not in an invoiced month; not by the milkman or other dairies', async () => {
    await assertSucceeds(importCustomer(owner(), 'u6', incomplete(), [[PAST, 1000]]));
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`${B}/invoices/u6_${PAST.slice(0, 7)}`).set({ customerId: 'u6' });
    });
    const db = owner();
    const batch = db.batch();
    batch.update(db.doc(`${B}/customers/u6`), {
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, updatedAt: ts(),
    });
    batch.update(db.doc(`${B}/deliveries/u6_${PAST}`), {
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, pricedAt: ts(),
    });
    await assertFails(batch.commit());

    await assertFails(batchOf(mk1(), 'u7', billed(), [[PAST, pricedDay('u7', PAST, 1000)]]));
    await assertFails(batchOf(otherOwner(), 'u7', billed(), [[PAST, pricedDay('u7', PAST, 1000)]]));
  });
});

// Customers completed by the owner (like a.bhone: buffalo milk at
// 110/L) and other dairies are never touched by an import.
describe('import safety for existing data', () => {
  test('an active customer\'s milk type and rate cannot be changed by an import', async () => {
    const db = owner();
    // Bulk-style update (no rate history, no mobile rule path) is refused.
    await assertFails(db.doc(`${B}/customers/active_1`).update({
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 5000, updatedAt: ts(),
    }));
    // An imported day must carry the customer's own rate, not a bulk one.
    await assertFails(db.doc(`${B}/deliveries/active_1_${PAST}`).set(
      imported('active_1', PAST, 1000, {
        productId: 'cow', milkmanId: 'milkman_1', ratePaise: 5000, pricedAt: ts(),
      }),
    ));
    // Unpriced history for it is still allowed, as before.
    await assertSucceeds(db.doc(`${B}/deliveries/active_1_${PAST}`).set(
      imported('active_1', PAST, 1000, { productId: 'cow', milkmanId: 'milkman_1' }),
    ));
  });

  test('another dairy cannot read or change imported customers or days', async () => {
    await assertSucceeds(importCustomer(owner(), 'x1', incomplete(), [[PAST, 1000]]));
    const other = otherOwner();
    await assertFails(other.doc(`${B}/customers/x1`).get());
    await assertFails(other.doc(`${B}/deliveries/x1_${PAST}`).get());
    await assertFails(other.doc(`${B}/customers/x1`).update({
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, updatedAt: ts(),
    }));
    await assertFails(other.doc(`${B}/deliveries/x1_${PAST}`).update({
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, pricedAt: ts(),
    }));
  });

  test('the milkman cannot set billing details or price imported days', async () => {
    await assertSucceeds(importCustomer(owner(), 'x2', incomplete(), [[PAST, 1000]]));
    await assertFails(mk1().doc(`${B}/customers/x2`).update({
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, updatedAt: ts(),
    }));
    await assertFails(mk1().doc(`${B}/deliveries/x2_${PAST}`).update({
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, pricedAt: ts(),
    }));
  });
});

// Active for business management without a mobile; login stays separate.
describe('active customer without a mobile', () => {
  const activeNew = (extra = {}) => ({
    name: 'Suresh', phone: '', address: 'Kolhapur', area: '',
    productId: 'cow', milkmanId: 'milkman_1', status: 'active',
    language: 'en', deliveryStartDate: PAST, dailyQuantityMl: 1000,
    ratePaise: 6000, businessId: BID, createdAt: ts(), ...extra,
  });
  const registration = (id, extra = {}) => ({
    businessId: BID, customerId: id, productId: 'cow', milkmanId: 'milkman_1',
    dailyQuantityMl: 1000, ratePaise: 6000, effectiveDate: TODAY,
    source: 'customer_registration', isDemo: true, createdAt: ts(), ...extra,
  });
  function createActive(db, id, customer, days = [], history = registration(id)) {
    const batch = db.batch();
    batch.set(db.doc(`${B}/customers/${id}`), customer);
    if (history) batch.set(db.doc(`${B}/customers/${id}/rateHistory/${TODAY}`), history);
    for (const [date, data] of days) batch.set(db.doc(`${B}/deliveries/${id}_${date}`), data);
    return batch.commit();
  }

  test('imported straight as active, with priced history, no mobile', async () => {
    await assertSucceeds(createActive(owner(), 'a1', activeNew(), [
      [PAST, imported('a1', PAST, 1000, {
        productId: 'cow', milkmanId: 'milkman_1', ratePaise: 6000, pricedAt: ts(),
      })],
      [PAST2, imported('a1', PAST2, 0, {
        status: 'missed', scheduledQuantityMl: 0, productId: 'cow', milkmanId: 'milkman_1',
      })],
    ]));
  });

  test('needs complete operational details and its rate history', async () => {
    await assertFails(createActive(owner(), 'a2', activeNew(), [], null));
    await assertFails(createActive(owner(), 'a2', activeNew({ address: '' })));
    await assertFails(createActive(owner(), 'a2', activeNew({ dailyQuantityMl: 0 }),
      [], registration('a2', { dailyQuantityMl: 0 })));
    await assertFails(createActive(owner(), 'a2', activeNew({ phone: '4' })));
    await assertFails(createActive(owner(), 'a2', activeNew({ productId: 'missing' }),
      [], registration('a2', { productId: 'missing' })));
  });

  test('a mobile once set cannot be blanked or made invalid', async () => {
    const ref = owner().doc(`${B}/customers/active_1`);
    await assertFails(ref.update({ phone: '', updatedAt: ts() }));
    await assertFails(ref.update({ phone: '12345', updatedAt: ts() }));
  });

  test('no client can create a customer login or membership', async () => {
    await assertSucceeds(createActive(owner(), 'a3', activeNew()));
    await assertFails(owner().doc(`${B}/users/a3`).set({
      businessId: BID, authUid: 'cust-uid', name: 'Suresh', phone: '',
      role: 'customer', status: 'active', authLinked: true, isDemo: false,
      createdAt: ts(),
    }));
    await assertFails(owner().doc(`${B}/members/cust-uid`).set({
      businessId: BID, userId: 'a3', role: 'customer', status: 'active',
    }));
    const cust = env.authenticatedContext('cust-uid', { email_verified: true }).firestore();
    await assertFails(cust.doc(`${B}/members/cust-uid`).set({
      businessId: BID, userId: 'a3', role: 'customer', status: 'active',
    }));
    // Without a linked login it cannot read the customer either.
    await assertFails(cust.doc(`${B}/customers/a3`).get());
  });

  test('another dairy cannot create or read it', async () => {
    await assertFails(createActive(otherOwner(), 'a4', activeNew()));
    await assertSucceeds(createActive(owner(), 'a5', activeNew()));
    await assertFails(otherOwner().doc(`${B}/customers/a5`).get());
  });
});

// Stable import identity, owner-resolved duplicates, own-settings activation.
describe('import links and duplicates', () => {
  const KEY = 'n_612e62686f6e65'; // "a.bhone"
  const link = (customerId, extra = {}) => ({
    customerId, sheetName: 'a.bhone', createdAt: ts(), ...extra,
  });

  test('link is created with its customer and is then immutable', async () => {
    const db = owner();
    const batch = db.batch();
    batch.set(db.doc(`${B}/customers/l1`), incomplete());
    batch.set(db.doc(`${B}/importLinks/${KEY}`), link('l1'));
    await assertSucceeds(batch.commit());
    await assertFails(db.doc(`${B}/importLinks/${KEY}`).set(link('l1')));
    await assertFails(db.doc(`${B}/importLinks/${KEY}`).update({ customerId: 'other' }));
    await assertFails(db.doc(`${B}/importLinks/${KEY}`).delete());
  });

  test('link must point to an existing customer and use a safe key', async () => {
    await assertFails(owner().doc(`${B}/importLinks/n_6161`).set(link('nobody')));
    await assertSucceeds(importCustomer(owner(), 'l2', incomplete(), []));
    await assertFails(owner().doc(`${B}/importLinks/Bad-Key`).set(link('l2')));
    await assertFails(owner().doc(`${B}/importLinks/n_6162`).set(link('l2', { extra: 1 })));
    await assertSucceeds(owner().doc(`${B}/importLinks/n_6162`).set(link('l2')));
  });

  test('links are owner-only and isolated per dairy', async () => {
    await assertSucceeds(importCustomer(owner(), 'l3', incomplete(), []));
    await assertFails(otherOwner().doc(`${B}/importLinks/n_6163`).set(link('l3')));
    await assertFails(mk1().doc(`${B}/importLinks/n_6163`).set(link('l3')));
    await assertSucceeds(owner().doc(`${B}/importLinks/n_6163`).set(link('l3')));
    await assertFails(otherOwner().doc(`${B}/importLinks/n_6163`).get());
    await assertFails(mk1().doc(`${B}/importLinks/n_6163`).get());
  });

  test('owner archives an incomplete duplicate: status only, nothing deleted', async () => {
    await assertSucceeds(importCustomer(owner(), 'dup', incomplete(), [[PAST, 1000]]));
    const ref = owner().doc(`${B}/customers/dup`);
    await assertFails(ref.update({ status: 'archived', name: 'x', updatedAt: ts() }));
    await assertFails(otherOwner().doc(`${B}/customers/dup`).update({ status: 'archived', updatedAt: ts() }));
    await assertSucceeds(ref.update({ status: 'archived', updatedAt: ts() }));
    await assertFails(ref.delete());
    await assertFails(owner().doc(`${B}/deliveries/dup_${PAST}`).delete());
    // No new deliveries for an archived customer.
    await assertFails(owner().doc(`${B}/deliveries/dup_${PAST2}`).set(imported('dup', PAST2, 500)));
  });

  test('a link cannot point to a customer of another dairy', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc('businesses/other_business/customers/x_other').set({ name: 'X' });
    });
    await assertFails(owner().doc(`${B}/importLinks/n_6164`).set(link('x_other')));
    // Nor can another dairy create one in this dairy.
    await assertSucceeds(importCustomer(owner(), 'l4', incomplete(), []));
    await assertFails(otherOwner().doc(`${B}/importLinks/n_6164`).set(link('l4')));
  });

  test('an invoiced customer cannot be archived', async () => {
    await assertSucceeds(importCustomer(owner(), 'inv1', incomplete(), []));
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`${B}/invoices/inv1_${PAST.slice(0, 7)}`).set({ customerId: 'inv1' });
    });
    await assertFails(owner().doc(`${B}/customers/inv1`).update({ status: 'archived', updatedAt: ts() }));
  });

  test('an invoice in a later month also blocks archiving', async () => {
    await assertSucceeds(importCustomer(owner(), 'inv2', incomplete(), []));
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`${B}/invoices/inv2_${TODAY.slice(0, 7)}`).set({ customerId: 'inv2' });
    });
    await assertFails(owner().doc(`${B}/customers/inv2`).update({ status: 'archived', updatedAt: ts() }));
  });

  test('a customer older than the checked window cannot be archived from the app', async () => {
    await assertSucceeds(importCustomer(owner(), 'old1',
      incomplete({ deliveryStartDate: istDay(-300) }), []));
    await assertFails(owner().doc(`${B}/customers/old1`).update({ status: 'archived', updatedAt: ts() }));
  });

  test('an active customer cannot be archived', async () => {
    await assertFails(owner().doc(`${B}/customers/active_1`).update({ status: 'archived', updatedAt: ts() }));
  });

  test('incomplete customer with its own settings is activated keeping them', async () => {
    const own = incomplete({ address: 'Kolhapur', productId: 'cow', milkmanId: 'milkman_1', ratePaise: 11000 });
    {
      const db0 = owner();
      const b0 = db0.batch();
      b0.set(db0.doc(`${B}/customers/own1`), own);
      b0.set(db0.doc(`${B}/deliveries/own1_${PAST}`), imported('own1', PAST, 1000, {
        productId: 'cow', milkmanId: 'milkman_1', ratePaise: 11000, pricedAt: ts(),
      }));
      await assertSucceeds(b0.commit());
    }
    const db = owner();
    const activate = (extra = {}, hist = {}) => {
      const batch = db.batch();
      batch.update(db.doc(`${B}/customers/own1`), {
        status: 'active', dailyQuantityMl: 1000, language: 'en', updatedAt: ts(), ...extra,
      });
      batch.set(db.doc(`${B}/customers/own1/rateHistory/${TODAY}`), {
        businessId: BID, customerId: 'own1', productId: 'cow', milkmanId: 'milkman_1',
        dailyQuantityMl: 1000, ratePaise: 11000, effectiveDate: TODAY,
        source: 'customer_settings_update', isDemo: true, createdAt: ts(), ...hist,
      });
      return batch.commit();
    };
    await assertFails(activate({}, { ratePaise: 9000 }));     // history must match
    await assertFails(activate({ dailyQuantityMl: 0 }, { dailyQuantityMl: 0 }));
    await assertSucceeds(activate());
    const c = (await db.doc(`${B}/customers/own1`).get()).data();
    if (c.status !== 'active' || c.ratePaise !== 11000 || c.productId !== 'cow')
      throw new Error('own settings not kept');
    const d = (await db.doc(`${B}/deliveries/own1_${PAST}`).get()).data();
    if (d.deliveredQuantityMl !== 1000 || d.ratePaise !== 11000)
      throw new Error('history changed');
  });
});

// End-to-end: the exact batch the import writes to activate, on data
// shaped like the live dairies (Ritesh Dairy: no settings, unpriced days;
// Ravan: own buffalo ₹110 settings, priced days).
describe('import activation end-to-end (live data shapes)', () => {
  const history = (id, extra = {}) => ({
    businessId: BID, customerId: id, productId: 'cow', milkmanId: 'milkman_1',
    dailyQuantityMl: 1000, ratePaise: 11000, effectiveDate: TODAY,
    source: 'customer_settings_update', isDemo: true, createdAt: ts(), ...extra,
  });
  const linkDoc = (id) => ({ customerId: id, sheetName: id, createdAt: ts() });

  test('no-settings customer: activation needs a real milk type and staff', async () => {
    // Ritesh Dairy shape: incomplete, no product/staff/rate, unpriced days.
    await assertSucceeds(importCustomer(owner(), 'r1',
      incomplete({ address: 'Kolhapur' }), [[PAST, 1000], [PAST2, 1000]]));
    const db = owner();
    const activate = (productId, milkmanId) => {
      const b = db.batch();
      b.update(db.doc(`${B}/customers/r1`), {
        productId, milkmanId, ratePaise: 11000, status: 'active',
        dailyQuantityMl: 1000, language: 'en', updatedAt: ts(),
      });
      b.set(db.doc(`${B}/importLinks/n_7231`), linkDoc('r1'));
      b.set(db.doc(`${B}/customers/r1/rateHistory/${TODAY}`), history('r1', { productId, milkmanId }));
      for (const d of [PAST, PAST2]) {
        b.update(db.doc(`${B}/deliveries/r1_${d}`), {
          ratePaise: 11000, productId, milkmanId, pricedAt: ts(),
        });
      }
      return b.commit();
    };
    // A dairy without that milk type / staff: rejected (nothing written).
    await assertFails(activate('buffalo_missing', 'milkman_1'));
    await assertFails(activate('cow', 'staff_missing'));
    // With a real milk type and staff: active, days priced, link saved.
    await assertSucceeds(activate('cow', 'milkman_1'));
    const c = (await db.doc(`${B}/customers/r1`).get()).data();
    if (c.status !== 'active' || c.phone !== '' || c.ratePaise !== 11000)
      throw new Error('not activated');
    const d = (await db.doc(`${B}/deliveries/r1_${PAST}`).get()).data();
    if (d.ratePaise !== 11000 || d.deliveredQuantityMl !== 1000)
      throw new Error('history not priced');
  });

  test('own-settings customer (Ravan shape): activation keeps rate and days', async () => {
    const db = owner();
    const b0 = db.batch();
    b0.set(db.doc(`${B}/customers/v1`), incomplete({
      address: 'Kolhapur', productId: 'cow', milkmanId: 'milkman_1', ratePaise: 11000,
    }));
    b0.set(db.doc(`${B}/deliveries/v1_${PAST}`), imported('v1', PAST, 500, {
      productId: 'cow', milkmanId: 'milkman_1', ratePaise: 11000, pricedAt: ts(),
    }));
    await assertSucceeds(b0.commit());

    const b = db.batch();
    b.update(db.doc(`${B}/customers/v1`), {
      status: 'active', dailyQuantityMl: 500, language: 'en', updatedAt: ts(),
    });
    b.set(db.doc(`${B}/importLinks/n_7631`), linkDoc('v1'));
    b.set(db.doc(`${B}/customers/v1/rateHistory/${TODAY}`), history('v1', { dailyQuantityMl: 500 }));
    await assertSucceeds(b.commit());
    const c = (await db.doc(`${B}/customers/v1`).get()).data();
    if (c.status !== 'active' || c.ratePaise !== 11000 || c.productId !== 'cow')
      throw new Error('own settings changed');
  });
});

// Onboarding from the import screen: the owner creates the milk type and
// delivery person exactly as CatalogService.addProduct/addMilkman write
// them, then the import activates customers with them.
describe('import onboarding: create milk type and delivery person', () => {
  const product = (uid) => ({
    businessId: BID, name: 'Buffalo Milk', unit: 'litre', ratePaise: 11000,
    status: 'active', createdBy: uid, createdAt: ts(),
  });
  const rate = (uid) => ({
    businessId: BID, productId: 'buffalo_milk', ratePaise: 11000,
    effectiveDate: TODAY, status: 'active', createdBy: uid, createdAt: ts(),
  });
  const createCatalog = (db, uid) => {
    const b = db.batch();
    b.set(db.doc(`${B}/products/buffalo_milk`), product(uid));
    b.set(db.doc(`${B}/rates/buffalo_milk_${TODAY.replaceAll('-', '')}`), rate(uid));
    b.set(db.doc(`${B}/milkmen/milkman_7`), {
      businessId: BID, name: 'Ramesh', phone: '', status: 'active',
      createdBy: uid, createdAt: ts(),
    });
    b.set(db.doc(`${B}/users/milkman_7`), {
      businessId: BID, isDemo: true, role: 'milkman', name: 'Ramesh',
      status: 'active', authLinked: false, createdAt: ts(),
    });
    return b.commit();
  };
  const activate = (db) => {
    const b = db.batch();
    b.update(db.doc(`${B}/customers/n1`), {
      productId: 'buffalo_milk', milkmanId: 'milkman_7', ratePaise: 11000,
      status: 'active', dailyQuantityMl: 1000, language: 'en', updatedAt: ts(),
    });
    b.set(db.doc(`${B}/importLinks/n_6e31`), { customerId: 'n1', sheetName: 'n1', createdAt: ts() });
    b.set(db.doc(`${B}/customers/n1/rateHistory/${TODAY}`), {
      businessId: BID, customerId: 'n1', productId: 'buffalo_milk', milkmanId: 'milkman_7',
      dailyQuantityMl: 1000, ratePaise: 11000, effectiveDate: TODAY,
      source: 'customer_settings_update', isDemo: true, createdAt: ts(),
    });
    b.update(db.doc(`${B}/deliveries/n1_${PAST}`), {
      ratePaise: 11000, productId: 'buffalo_milk', milkmanId: 'milkman_7', pricedAt: ts(),
    });
    return b.commit();
  };

  test('before creation activation fails; after it the customer is active', async () => {
    await assertSucceeds(importCustomer(owner(), 'n1', incomplete({ address: 'Kolhapur' }), [[PAST, 1000]]));
    await assertFails(activate(owner()));            // milk type/staff do not exist yet
    await assertFails(createCatalog(otherOwner(), 'other-owner-uid')); // business isolation
    await assertSucceeds(createCatalog(owner(), 'owner-uid'));
    await assertSucceeds(activate(owner()));
    const c = (await owner().doc(`${B}/customers/n1`).get()).data();
    if (c.status !== 'active' || c.phone !== '' || c.productId !== 'buffalo_milk')
      throw new Error('not activated');
    // Re-import cannot create a second link for the same column.
    await assertFails(owner().doc(`${B}/importLinks/n_6e31`).set({ customerId: 'x', sheetName: 'n1', createdAt: ts() }));
  });
});
