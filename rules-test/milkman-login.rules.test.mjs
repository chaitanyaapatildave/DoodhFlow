// Firestore security rules tests for the owner giving a milkman a login:
// one batch links a new Firebase Auth uid to an unlinked milkman.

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

let env;

const as = (uid) => env.authenticatedContext(uid, { email_verified: true }).firestore();
const owner = () => as('owner-uid');

/** The batch the app sends to link [uid] to [milkmanId]. */
function linkLogin(db, uid, milkmanId, {
  member = {},
  user = {},
  index = {},
  skip = [],
} = {}) {
  const batch = db.batch();
  if (!skip.includes('member')) {
    batch.set(db.doc(`${B}/members/${uid}`), {
      businessId: BID, userId: milkmanId, role: 'milkman', status: 'active',
      ...member,
    });
  }
  if (!skip.includes('user')) {
    batch.update(db.doc(`${B}/users/${milkmanId}`), {
      authUid: uid, authLinked: true, email: 'ravi@dairy.in', updatedAt: ts(),
      ...user,
    });
  }
  if (!skip.includes('index')) {
    batch.set(db.doc(`userBusinesses/${uid}`), { businessId: BID, ...index });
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
    const link = async (base, bid, uid, userId, role) => {
      await db.doc(`${base}/users/${userId}`).set({
        businessId: bid, isDemo: true, authUid: uid,
        authLinked: true, status: 'active', role,
      });
      await db.doc(`${base}/members/${uid}`).set({
        businessId: bid, userId, role, status: 'active',
      });
    };
    await db.doc(B).set({ businessName: 'Demo Dairy', ownerUid: 'owner-uid' });
    await link(B, BID, 'owner-uid', 'demo_owner', 'owner');
    await link(B, BID, 'mk1-uid', 'milkman_1', 'milkman');
    await db.doc(`${B}/milkmen/milkman_1`).set({ businessId: BID, name: 'One', status: 'active' });

    // milkman_2 was added from the app: no login yet.
    await db.doc(`${B}/milkmen/milkman_2`).set({
      businessId: BID, name: 'Ravi', phone: '', status: 'active',
    });
    await db.doc(`${B}/users/milkman_2`).set({
      businessId: BID, isDemo: true, role: 'milkman', name: 'Ravi',
      status: 'active', authLinked: false,
    });

    // Another dairy with its own owner.
    await db.doc(OTHER).set({ businessName: 'Other', ownerUid: 'owner2-uid' });
    await link(OTHER, 'other_dairy', 'owner2-uid', 'owner2', 'owner');
  });
});

describe('owner gives a milkman a login', () => {
  test('links a new login to an unlinked milkman in one batch', async () => {
    await assertSucceeds(linkLogin(owner(), 'new-uid', 'milkman_2'));

    // The new login is now that milkman, and only that milkman.
    const mk = as('new-uid');
    await assertSucceeds(mk.doc(`${B}/milkmen/milkman_2`).get());
    await assertSucceeds(mk.doc(`userBusinesses/new-uid`).get());
    await assertFails(mk.doc(`${B}/milkmen/milkman_1`).get());
    await assertFails(mk.doc(`${B}/users/demo_owner`).get());
  });

  test('every part of the batch is required', async () => {
    for (const part of ['member', 'user', 'index']) {
      await assertFails(linkLogin(owner(), 'new-uid', 'milkman_2', { skip: [part] }));
    }
  });

  test('cannot grant any role but milkman', async () => {
    await assertFails(linkLogin(owner(), 'new-uid', 'milkman_2', { member: { role: 'owner' } }));
    await assertFails(linkLogin(owner(), 'new-uid', 'milkman_2', { member: { role: 'customer' } }));
  });

  test('the login must match the milkman on both sides', async () => {
    await assertFails(linkLogin(owner(), 'new-uid', 'milkman_2', { user: { authUid: 'other-uid' } }));
    await assertFails(linkLogin(owner(), 'new-uid', 'milkman_2', { member: { userId: 'milkman_1' } }));
    await assertFails(linkLogin(owner(), 'new-uid', 'milkman_2', { user: { email: 'not-an-email' } }));
  });

  test('an already linked milkman cannot be re-linked', async () => {
    await assertFails(linkLogin(owner(), 'new-uid', 'milkman_1'));

    await assertSucceeds(linkLogin(owner(), 'new-uid', 'milkman_2'));
    await assertFails(linkLogin(owner(), 'third-uid', 'milkman_2'));
  });

  test('a login that already belongs to a dairy cannot be taken over', async () => {
    // owner2-uid already has members/userBusinesses elsewhere.
    await env.withSecurityRulesDisabled((ctx) =>
      ctx.firestore().doc('userBusinesses/owner2-uid').set({ businessId: 'other_dairy' }));
    await assertFails(linkLogin(owner(), 'owner2-uid', 'milkman_2'));
  });

  test('the owner cannot link their own login as a milkman', async () => {
    await assertFails(linkLogin(owner(), 'owner-uid', 'milkman_2'));
  });

  test('the dairy index must point to this dairy', async () => {
    await assertFails(linkLogin(owner(), 'new-uid', 'milkman_2', { index: { businessId: 'other_dairy' } }));
  });

  test('another dairy\'s owner, a milkman or a stranger cannot link', async () => {
    await assertFails(linkLogin(as('owner2-uid'), 'new-uid', 'milkman_2'));
    await assertFails(linkLogin(as('mk1-uid'), 'new-uid', 'milkman_2'));
    await assertFails(linkLogin(as('new-uid'), 'new-uid', 'milkman_2'));
  });

  test('a link cannot be edited or removed afterwards', async () => {
    await assertSucceeds(linkLogin(owner(), 'new-uid', 'milkman_2'));
    await assertFails(owner().doc(`${B}/members/new-uid`).update({ role: 'owner' }));
    await assertFails(owner().doc(`${B}/members/new-uid`).delete());
    await assertFails(owner().doc(`${B}/users/milkman_2`).update({ authUid: 'x', updatedAt: ts() }));
  });

  test('deactivating the milkman blocks the login', async () => {
    await assertSucceeds(linkLogin(owner(), 'new-uid', 'milkman_2'));
    await assertSucceeds(owner().doc(`${B}/users/milkman_2`).update({ status: 'inactive', updatedAt: ts() }));
    await assertFails(as('new-uid').doc(`${B}/milkmen/milkman_2`).get());
  });
});
