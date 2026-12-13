// Firestore security rules tests for invoices and manual payments.
// Run with: npm test   (starts the Firestore emulator, no real data touched)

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

// A month that is always complete, and the current IST month.
const PAST = '2026-03';
const ist = new Date(Date.now() + 330 * 60 * 1000);
const CURRENT = `${ist.getUTCFullYear()}-${String(ist.getUTCMonth() + 1).padStart(2, '0')}`;
const TODAY = `${CURRENT}-${String(ist.getUTCDate()).padStart(2, '0')}`;

let env;

const owner = () => env.authenticatedContext('owner-uid', { email_verified: true }).firestore();
const milkman = () => env.authenticatedContext('milkman-uid', { email_verified: true }).firestore();

function invoiceData(period = PAST, overrides = {}) {
  return {
    businessId: 'demo_business_001',
    customerId: 'customer_001',
    invoiceNumber: `INV-${period.replace('-', '')}-customer_001`,
    period,
    status: 'finalized',
    paymentStatus: 'unpaid',
    deliveredQuantityMl: 30000,
    regularPaise: 180000,
    extraPaise: 16000,
    totalPaise: 196000,
    paidPaise: 0,
    outstandingPaise: 196000,
    createdBy: 'owner-uid',
    createdAt: ts(),
    ...overrides,
  };
}

function paymentData(amountPaise, overrides = {}) {
  return {
    businessId: 'demo_business_001',
    customerId: 'customer_001',
    invoiceId: `customer_001_${PAST}`,
    amountPaise,
    method: 'cash',
    paidOn: TODAY,
    note: '',
    status: 'recorded',
    recordedBy: 'owner-uid',
    createdAt: ts(),
    ...overrides,
  };
}

/** Payment doc + invoice update in one batch, as the app does. */
function payBatch(db, paymentId, amountPaise, { paid, outstanding, status }, paymentOverrides = {}) {
  const batch = db.batch();
  batch.set(db.doc(`${B}/payments/${paymentId}`), paymentData(amountPaise, paymentOverrides));
  batch.update(db.doc(`${B}/invoices/customer_001_${PAST}`), {
    paidPaise: paid,
    outstandingPaise: outstanding,
    paymentStatus: status,
    lastPaymentId: paymentId,
    updatedAt: ts(),
  });
  return batch.commit();
}

async function seedInvoice() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const { createdAt, ...rest } = invoiceData();
    await ctx.firestore().doc(`${B}/invoices/customer_001_${PAST}`).set(rest);
  });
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
    const user = (authUid, role) => ({
      businessId: 'demo_business_001',
      isDemo: true,
      authUid,
      authLinked: true,
      status: 'active',
      role,
    });
    const member = (userId, role) => ({
      businessId: 'demo_business_001',
      userId,
      role,
      status: 'active',
    });
    await db.doc(`${B}/users/demo_owner`).set(user('owner-uid', 'owner'));
    await db.doc(`${B}/users/milkman_1`).set(user('milkman-uid', 'milkman'));
    await db.doc(`${B}/members/owner-uid`).set(member('demo_owner', 'owner'));
    await db.doc(`${B}/members/milkman-uid`).set(member('milkman_1', 'milkman'));
    await db.doc(`${B}/customers/customer_001`).set({ name: 'Rahul', status: 'active' });
  });
});

describe('invoice creation', () => {
  test('owner can create a valid invoice for a completed month', async () => {
    await assertSucceeds(owner().doc(`${B}/invoices/customer_001_${PAST}`).set(invoiceData()));
  });

  test('a second invoice for the same month is rejected', async () => {
    await seedInvoice();
    await assertFails(owner().doc(`${B}/invoices/customer_001_${PAST}`).set(invoiceData()));
  });

  test('invoice for the current (incomplete) month is rejected', async () => {
    await assertFails(
      owner().doc(`${B}/invoices/customer_001_${CURRENT}`).set(invoiceData(CURRENT)),
    );
  });

  test('total must equal regular + extra', async () => {
    await assertFails(
      owner()
        .doc(`${B}/invoices/customer_001_${PAST}`)
        .set(invoiceData(PAST, { totalPaise: 1, outstandingPaise: 1 })),
    );
  });

  test('invoice cannot start with money already paid', async () => {
    await assertFails(
      owner()
        .doc(`${B}/invoices/customer_001_${PAST}`)
        .set(invoiceData(PAST, { paidPaise: 196000, outstandingPaise: 0, paymentStatus: 'paid' })),
    );
  });

  test('document id must match customer and period', async () => {
    await assertFails(owner().doc(`${B}/invoices/customer_001_2026-04`).set(invoiceData()));
  });

  test('invoice for an unknown customer is rejected', async () => {
    await assertFails(
      owner()
        .doc(`${B}/invoices/ghost_${PAST}`)
        .set(invoiceData(PAST, { customerId: 'ghost', invoiceNumber: `INV-${PAST.replace('-', '')}-ghost` })),
    );
  });

  test('milkman and signed-out users cannot create invoices', async () => {
    await assertFails(milkman().doc(`${B}/invoices/customer_001_${PAST}`).set(invoiceData()));
    await assertFails(
      env.unauthenticatedContext().firestore().doc(`${B}/invoices/customer_001_${PAST}`).set(invoiceData()),
    );
  });

  test('invoices cannot be deleted', async () => {
    await seedInvoice();
    await assertFails(owner().doc(`${B}/invoices/customer_001_${PAST}`).delete());
  });
});

describe('manual payments', () => {
  beforeEach(seedInvoice);

  test('partial cash payment updates the invoice', async () => {
    await assertSucceeds(
      payBatch(owner(), 'pay1', 96000, { paid: 96000, outstanding: 100000, status: 'partial' }),
    );
  });

  test('full payment marks the invoice paid', async () => {
    await assertSucceeds(
      payBatch(owner(), 'pay1', 196000, { paid: 196000, outstanding: 0, status: 'paid' }),
    );
  });

  test('two payments in a row settle the invoice', async () => {
    await assertSucceeds(
      payBatch(owner(), 'pay1', 96000, { paid: 96000, outstanding: 100000, status: 'partial' }),
    );
    await assertSucceeds(
      payBatch(owner(), 'pay2', 100000, { paid: 196000, outstanding: 0, status: 'paid' }, { method: 'bank_transfer' }),
    );
  });

  test('payment larger than outstanding is rejected', async () => {
    await assertFails(
      payBatch(owner(), 'pay1', 200000, { paid: 200000, outstanding: -4000, status: 'paid' }),
    );
  });

  test('invoice totals must match the payment amount', async () => {
    await assertFails(
      payBatch(owner(), 'pay1', 1000, { paid: 96000, outstanding: 100000, status: 'partial' }),
    );
  });

  test('wrong payment status is rejected', async () => {
    await assertFails(
      payBatch(owner(), 'pay1', 96000, { paid: 96000, outstanding: 100000, status: 'paid' }),
    );
  });

  test('UPI and unknown methods are rejected', async () => {
    await assertFails(
      payBatch(owner(), 'pay1', 96000, { paid: 96000, outstanding: 100000, status: 'partial' }, { method: 'upi' }),
    );
  });

  test('future payment date is rejected', async () => {
    await assertFails(
      payBatch(owner(), 'pay1', 96000, { paid: 96000, outstanding: 100000, status: 'partial' }, { paidOn: '2999-01-01' }),
    );
  });

  test('payment without updating the invoice is rejected', async () => {
    await assertFails(owner().doc(`${B}/payments/pay1`).set(paymentData(96000)));
  });

  test('invoice update without a payment record is rejected', async () => {
    await assertFails(
      owner().doc(`${B}/invoices/customer_001_${PAST}`).update({
        paidPaise: 196000,
        outstandingPaise: 0,
        paymentStatus: 'paid',
        lastPaymentId: 'nope',
        updatedAt: ts(),
      }),
    );
  });

  test('invoice amounts cannot be edited', async () => {
    await assertFails(
      owner().doc(`${B}/invoices/customer_001_${PAST}`).update({ totalPaise: 1 }),
    );
  });

  test('milkman cannot record payments', async () => {
    await assertFails(
      payBatch(milkman(), 'pay1', 96000, { paid: 96000, outstanding: 100000, status: 'partial' }),
    );
  });

  test('recorded payments cannot be edited or deleted', async () => {
    await payBatch(owner(), 'pay1', 96000, { paid: 96000, outstanding: 100000, status: 'partial' });
    await assertFails(owner().doc(`${B}/payments/pay1`).update({ amountPaise: 1 }));
    await assertFails(owner().doc(`${B}/payments/pay1`).delete());
  });

  test('owner can read invoices and payments', async () => {
    await payBatch(owner(), 'pay1', 96000, { paid: 96000, outstanding: 100000, status: 'partial' });
    await assertSucceeds(owner().doc(`${B}/payments/pay1`).get());
    await assertSucceeds(owner().doc(`${B}/invoices/customer_001_${PAST}`).get());
  });
});

describe('archived customers', () => {
  test('an archived customer cannot be invoiced', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(`${B}/customers/customer_001`).update({ status: 'archived' });
    });
    await assertFails(owner().doc(`${B}/invoices/customer_001_${PAST}`).set(invoiceData()));
  });
});
