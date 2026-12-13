// Firestore security rules tests for the unified email/password login:
// verified email for every role, owner-created customer logins, and one
// login holding several roles through owner invites it accepts itself.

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
const OTHER = 'other_dairy';
const ts = () => firebase.firestore.FieldValue.serverTimestamp();

let env;
const as = (uid, email = `${uid}@example.com`, verified = true) =>
  env.authenticatedContext(uid, { email, email_verified: verified }).firestore();
const anon = (uid) =>
  env.authenticatedContext(uid, { firebase: { sign_in_provider: 'anonymous' } }).firestore();
const owner = () => as('owner-uid');

const INVITE = `${BID}_milkman_milkman_2`;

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
    const link = async (bid, uid, userId, role) => {
      await db.doc(`businesses/${bid}/users/${userId}`).set({
        businessId: bid, isDemo: true, authUid: uid,
        authLinked: true, status: 'active', role,
      });
      await db.doc(`businesses/${bid}/members/${uid}`).set({
        businessId: bid, userId, role, status: 'active',
      });
      await db.doc(`userBusinesses/${uid}`).set({ businessId: bid });
    };
    await link(BID, 'owner-uid', 'demo_owner', 'owner');
    await link(BID, 'mk1-uid', 'milkman_1', 'milkman');
    await link(BID, 'cust-uid', 'customer_001', 'customer');
    await link(OTHER, 'owner2-uid', 'owner2', 'owner');

    await db.doc(`${B}/milkmen/milkman_1`).set({ businessId: BID, name: 'Rahul', status: 'active' });
    await db.doc(`${B}/milkmen/milkman_2`).set({ businessId: BID, name: 'Amit', status: 'active' });
    // Unlinked login record for milkman_2 (no login yet).
    await db.doc(`${B}/users/milkman_2`).set({
      businessId: BID, isDemo: true, role: 'milkman', name: 'Amit',
      status: 'active', authLinked: false,
    });
    const cust = (id, name, milkmanId, status = 'active') =>
      db.doc(`${B}/customers/${id}`).set({ businessId: BID, name, phone: '', milkmanId, status });
    await cust('customer_001', 'Amit Demo', 'milkman_1');
    await cust('customer_002', 'Second', 'milkman_2');
    await cust('customer_003', 'Waiting', 'milkman_1', 'incomplete');
    // Unlinked login record for customer_002.
    await db.doc(`${B}/users/customer_002`).set({
      businessId: BID, isDemo: false, role: 'customer', name: 'Second',
      status: 'active', authLinked: false, createdAt: new Date(),
    });
  });
});

describe('every role needs a verified email', () => {
  test('verified logins read their own data', async () => {
    await assertSucceeds(owner().doc(`${B}/customers/customer_002`).get());
    await assertSucceeds(as('mk1-uid').doc(`${B}/customers/customer_001`).get());
    await assertSucceeds(as('cust-uid').doc(`${B}/customers/customer_001`).get());
  });

  test('the same logins are refused until the email is verified', async () => {
    await assertFails(as('owner-uid', 'owner-uid@example.com', false).doc(`${B}/customers/customer_002`).get());
    await assertFails(as('mk1-uid', 'mk1-uid@example.com', false).doc(`${B}/customers/customer_001`).get());
    await assertFails(as('cust-uid', 'cust-uid@example.com', false).doc(`${B}/customers/customer_001`).get());
  });

  test('an anonymous (old code) login reads nothing', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await db.doc(`${B}/users/customer_001`).update({ authUid: 'anon-1' });
      await db.doc(`${B}/members/anon-1`).set({ businessId: BID, userId: 'customer_001', role: 'customer', status: 'active' });
    });
    await assertFails(anon('anon-1').doc(`${B}/customers/customer_001`).get());
    // Its own member entry stays readable, so the app can move it on.
    await assertSucceeds(anon('anon-1').doc(`${B}/members/anon-1`).get());
  });

  test('an anonymous login cannot create a dairy', async () => {
    const db = anon('anon-9');
    const batch = db.batch();
    batch.set(db.doc('businesses/anon_dairy'), {
      businessName: 'Anon Dairy', phone: '9876543210', address: '', billNote: '',
      currency: 'INR', timezone: 'Asia/Kolkata', ownerUid: 'anon-9', createdAt: ts(),
    });
    batch.set(db.doc('userBusinesses/anon-9'), { businessId: 'anon_dairy' });
    await assertFails(batch.commit());
  });
});

/** Owner links a new email login [uid] to the customer/milkman record. */
function linkLogin(db, uid, userId, role) {
  const batch = db.batch();
  batch.set(db.doc(`${B}/members/${uid}`), { businessId: BID, userId, role, status: 'active' });
  batch.update(db.doc(`${B}/users/${userId}`), {
    authUid: uid, authLinked: true, email: `${uid}@example.com`, updatedAt: ts(),
  });
  batch.set(db.doc(`userBusinesses/${uid}`), { businessId: BID });
  return batch.commit();
}

describe('owner creates a customer email login', () => {
  test('links an active customer, who can then read only their own records', async () => {
    await assertSucceeds(linkLogin(owner(), 'new-cust', 'customer_002', 'customer'));
    await assertSucceeds(as('new-cust').doc(`${B}/customers/customer_002`).get());
    await assertFails(as('new-cust').doc(`${B}/customers/customer_001`).get());
  });

  test('cannot give the owner role, or another role than the record', async () => {
    await assertFails(linkLogin(owner(), 'x1', 'customer_002', 'owner'));
    await assertFails(linkLogin(owner(), 'x2', 'customer_002', 'milkman'));
  });

  test('only for an active customer, and never twice', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      ctx.firestore().doc(`${B}/users/customer_003`).set({
        businessId: BID, isDemo: false, role: 'customer', name: 'Waiting',
        status: 'active', authLinked: false,
      }));
    await assertFails(linkLogin(owner(), 'x3', 'customer_003', 'customer'));
    await assertSucceeds(linkLogin(owner(), 'x4', 'customer_002', 'customer'));
    await assertFails(linkLogin(owner(), 'x5', 'customer_002', 'customer'));
  });

  test('milkmen, customers and other dairies cannot link logins', async () => {
    await assertFails(linkLogin(as('mk1-uid'), 'x6', 'customer_002', 'customer'));
    await assertFails(linkLogin(as('cust-uid'), 'x7', 'customer_002', 'customer'));
    await assertFails(linkLogin(as('owner2-uid'), 'x8', 'customer_002', 'customer'));
  });
});

const invite = (overrides = {}) => ({
  businessId: BID, role: 'milkman', userId: 'milkman_2', name: 'Amit',
  email: 'cust-uid@example.com', status: 'pending', createdBy: 'owner-uid',
  createdAt: ts(), ...overrides,
});

const seedInvite = (data = {}) => env.withSecurityRulesDisabled((ctx) =>
  ctx.firestore().doc(`roleInvites/${INVITE}`).set({ ...invite(data), createdAt: new Date() }));

/** The invitee accepts: invite, own member entry and the profile record. */
function accept(db, uid, { role = 'milkman', userId = 'milkman_2', inviteId = INVITE, email = `${uid}@example.com` } = {}) {
  const batch = db.batch();
  batch.update(db.doc(`roleInvites/${inviteId}`), { status: 'accepted', acceptedBy: uid, acceptedAt: ts() });
  batch.update(db.doc(`${B}/members/${uid}`), { [`roles.${role}`]: userId, lastInvite: inviteId });
  batch.update(db.doc(`${B}/users/${userId}`), { authUid: uid, authLinked: true, email, updatedAt: ts() });
  return batch.commit();
}

describe('one login, several roles (role invites)', () => {
  test('owner invites an existing login by email for an unlinked profile', async () => {
    await assertSucceeds(owner().doc(`roleInvites/${INVITE}`).set(invite()));
  });

  test('invites are owner-only, never for the owner role, one id per profile', async () => {
    await assertFails(as('mk1-uid').doc(`roleInvites/${INVITE}`).set(invite()));
    await assertFails(as('owner2-uid').doc(`roleInvites/${INVITE}`).set(invite()));
    await assertFails(owner().doc(`roleInvites/${BID}_owner_milkman_2`).set(invite({ role: 'owner' })));
    await assertFails(owner().doc('roleInvites/any-id').set(invite()));
    // Profile already has a login.
    await assertFails(owner().doc(`roleInvites/${BID}_milkman_milkman_1`).set(invite({ userId: 'milkman_1' })));
  });

  test('the invitee sees only their own invites', async () => {
    await seedInvite();
    await assertSucceeds(as('cust-uid').collection('roleInvites')
      .where('email', '==', 'cust-uid@example.com').get());
    await assertFails(as('mk1-uid').collection('roleInvites')
      .where('email', '==', 'cust-uid@example.com').get());
  });

  test('accepting adds the role to the same login; both roles then work', async () => {
    await seedInvite();
    await assertSucceeds(accept(as('cust-uid'), 'cust-uid'));
    // Still the customer...
    await assertSucceeds(as('cust-uid').doc(`${B}/customers/customer_001`).get());
    // ...and now milkman_2, seeing milkman_2's customer.
    await assertSucceeds(as('cust-uid').doc(`${B}/customers/customer_002`).get());
  });

  test('another login, an unverified email or a second accept is refused', async () => {
    await seedInvite();
    await assertFails(accept(as('mk1-uid'), 'mk1-uid'));
    await assertFails(accept(as('cust-uid', 'cust-uid@example.com', false), 'cust-uid'));
    await assertSucceeds(accept(as('cust-uid'), 'cust-uid'));
    await assertFails(accept(as('cust-uid'), 'cust-uid'));
  });

  test('the accept cannot pick another role or profile than invited', async () => {
    await seedInvite();
    await assertFails(accept(as('cust-uid'), 'cust-uid', { role: 'owner' }));
    await assertFails(accept(as('cust-uid'), 'cust-uid', { userId: 'milkman_1' }));
  });

  // Phone bug: an invite for a role the login already holds (a milkman
  // invited as milkman) can never be accepted; it must be declinable so
  // it stops showing up.
  test('an invite for a role the login already has is refused', async () => {
    await seedInvite({ email: 'mk1-uid@example.com' });
    await assertFails(accept(as('mk1-uid'), 'mk1-uid'));
  });

  test('the invitee can decline, and nobody else can', async () => {
    await seedInvite({ email: 'mk1-uid@example.com' });
    const decline = (db) => db.doc(`roleInvites/${INVITE}`)
      .update({ status: 'declined', declinedAt: ts() });
    await assertFails(decline(as('cust-uid')));
    await assertFails(decline(as('mk1-uid', 'mk1-uid@example.com', false)));
    await assertSucceeds(decline(as('mk1-uid')));
    // A declined invite is no longer pending and cannot be accepted.
    await assertFails(accept(as('mk1-uid'), 'mk1-uid'));
  });

  test('declining changes nothing else', async () => {
    await seedInvite({ email: 'mk1-uid@example.com' });
    await assertFails(as('mk1-uid').doc(`roleInvites/${INVITE}`)
      .update({ status: 'declined', declinedAt: ts(), role: 'customer' }));
    await assertFails(as('mk1-uid').doc(`roleInvites/${INVITE}`)
      .update({ status: 'accepted', declinedAt: ts() }));
  });

  test('a cancelled invite cannot be accepted', async () => {
    await seedInvite({ status: 'cancelled' });
    await assertFails(accept(as('cust-uid'), 'cust-uid'));
  });

  test('nobody can add a role to their login without an invite', async () => {
    await assertFails(as('cust-uid').doc(`${B}/members/cust-uid`)
      .update({ 'roles.milkman': 'milkman_2' }));
    await assertFails(as('cust-uid').doc(`${B}/members/cust-uid`)
      .update({ role: 'owner' }));
  });

  // The phone flow: the owner makes the customer's login record and the
  // invite (as the app does), then the milkman's own login accepts.
  test('a milkman accepts a customer invite made by the app', async () => {
    const id = `${BID}_customer_customer_001b`;
    await env.withSecurityRulesDisabled((ctx) =>
      ctx.firestore().doc(`${B}/customers/customer_001b`).set({
        businessId: BID, name: 'Rahul Home', phone: '', milkmanId: 'milkman_1', status: 'active',
      }));
    await assertSucceeds(owner().doc(`${B}/users/customer_001b`).set({
      businessId: BID, isDemo: false, role: 'customer', name: 'Rahul Home',
      status: 'active', authLinked: false, createdAt: ts(),
    }));
    await assertSucceeds(owner().doc(`roleInvites/${id}`).set(invite({
      role: 'customer', userId: 'customer_001b', name: 'Rahul Home',
      email: 'mk1-uid@example.com',
    })));
    const pending = await as('mk1-uid').collection('roleInvites')
      .where('email', '==', 'mk1-uid@example.com')
      .where('status', '==', 'pending').get();
    if (pending.size !== 1) throw new Error(`expected 1 invite, got ${pending.size}`);
    await assertSucceeds(accept(as('mk1-uid'), 'mk1-uid',
      { role: 'customer', userId: 'customer_001b', inviteId: id }));
    // Both roles now load for the same login.
    await assertSucceeds(as('mk1-uid').doc(`${B}/members/mk1-uid`).get());
    await assertSucceeds(as('mk1-uid').doc(`${B}/users/milkman_1`).get());
    await assertSucceeds(as('mk1-uid').doc(`${B}/users/customer_001b`).get());
    await assertSucceeds(as('mk1-uid').doc(`${B}/customers/customer_001b`).get());
  });

  test('a login from another dairy cannot accept', async () => {
    await seedInvite({ email: 'owner2-uid@example.com' });
    await assertFails(accept(as('owner2-uid'), 'owner2-uid'));
  });
});
